package com.camlink.camlink

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.content.res.Configuration
import android.database.ContentObserver
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Looper
import android.provider.MediaStore
import android.util.DisplayMetrics
import android.view.WindowManager
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Foreground Service (`mediaProjection`) that captures the Android phone screen
 * at low latency, enforces the App Whitelist Privacy Shield, manages the
 * click-through floating composition overlay, and watches MediaStore for newly
 * snapped OEM Camera photos so they sync straight to the Remote Viewer.
 */
class ScreenCastService : Service() {

    companion object {
        const val ACTION_START = "com.camlink.ACTION_START_CAST"
        const val ACTION_STOP = "com.camlink.ACTION_STOP_CAST"
        const val EXTRA_RESULT_CODE = "result_code"
        const val EXTRA_RESULT_DATA = "result_data"

        private const val CHANNEL_ID = "camlink_screencast_channel"
        private const val NOTIF_ID = 8765

        @Volatile
        var isRunning: Boolean = false

        @Volatile
        var isPrivacyPaused: Boolean = false

        @Volatile
        var whitelistEnabled: Boolean = true

        @Volatile
        var whitelistedPackages: Set<String> = emptySet()

        /** User knowingly started casting without the whitelist being able to work. */
        @Volatile
        var allowUnprotected: Boolean = false

        /** Only the notification shade covers the shared app, so it is safe to close. */
        fun isPausedByNotificationShade(): Boolean {
            val own = activeService?.packageName
            val blockers = CamLinkAccessibilityService.visiblePackages
                .filter { it != own && it !in whitelistedPackages }
            return isPrivacyPaused && blockers == listOf(CamLinkAccessibilityService.SYSTEM_UI)
        }

        /** Capture size of the SHORT screen edge, so "1080P" really is 1080 px wide. */
        @Volatile
        var targetShortSide: Int = 720

        @Volatile
        var jpegQuality: Int = 72

        @Volatile
        var minFrameIntervalMs: Long = 42L

        @Volatile
        var viewerCount: Int = 0

        @Volatile
        var cleanWebcamMode: Boolean = false

        @Volatile
        var currentCaptureWidth: Int = 1080

        @Volatile
        var currentCaptureHeight: Int = 2400

        @Volatile
        var onFrameEncoded: ((ByteArray) -> Unit)? = null

        @Volatile
        var onEventEmitted: ((Map<String, Any>) -> Unit)? = null

        @Volatile
        var activeService: ScreenCastService? = null

        fun updateWhitelistConfig(enabled: Boolean, packages: Set<String>) {
            whitelistEnabled = enabled
            whitelistedPackages = packages
            activeService?.evaluateWhitelistState(CamLinkAccessibilityService.currentForegroundPackage)
        }

        fun updateStreamQuality(shortSide: Int, quality: Int, targetFps: Int) {
            val newShortSide = shortSide.coerceIn(360, 1440)
            val sizeChanged = targetShortSide != newShortSide
            targetShortSide = newShortSide
            jpegQuality = quality.coerceIn(40, 92)
            minFrameIntervalMs = (1000L / targetFps.coerceIn(10, 30)).coerceAtLeast(33L)
            if (sizeChanged) {
                activeService?.recreateVirtualDisplay()
            }
        }

        fun updateViewerCount(count: Int) {
            val firstViewerJoined = viewerCount <= 0 && count > 0
            viewerCount = count
            activeService?.overlayManager?.updateStatus(isPrivacyPaused, count)
            if (firstViewerJoined) {
                // A static screen produces no new frames; give the stream socket a
                // moment to attach, then force one so the Viewer is never left blank.
                activeService?.requestFreshFrame(400L)
            }
        }

        fun updateCleanWebcamMode(clean: Boolean) {
            cleanWebcamMode = clean
            activeService?.overlayManager?.setCleanWebcamMode(clean)
        }
    }

    private var mediaProjection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var imageReader: ImageReader? = null
    private var captureThread: HandlerThread? = null
    private var captureHandler: Handler? = null
    private val isProcessingFrame = AtomicBoolean(false)
    private var lastFrameTimestampMs = 0L

    var overlayManager: OverlayManager? = null
    private var galleryObserver: ContentObserver? = null
    private val seenPhotoIds = LinkedHashSet<Long>()
    private var sessionStartSec: Long = 0L

    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        activeService = this
        overlayManager = OverlayManager(this)
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopCasting()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_START -> {
                val resultCode = intent.getIntExtra(EXTRA_RESULT_CODE, Activity.RESULT_CANCELED)
                val resultData: Intent? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(EXTRA_RESULT_DATA, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(EXTRA_RESULT_DATA)
                }

                if (resultCode != Activity.RESULT_OK || resultData == null) {
                    stopSelf()
                    return START_NOT_STICKY
                }

                try {
                    startForegroundServiceProperly()
                    startCasting(resultCode, resultData)
                } catch (e: Exception) {
                    failCasting(e.message ?: e.javaClass.simpleName)
                }
            }
        }
        // A projection token cannot be reused, so a sticky restart could never resume casting.
        return START_NOT_STICKY
    }

    private fun startForegroundServiceProperly() {
        val launchIntent = Intent(this, MainActivity::class.java)
        val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val pendingIntent = PendingIntent.getActivity(this, 0, launchIntent, pendingFlags)

        val notificationBuilder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        val notification = notificationBuilder
            .setContentTitle("CamLink 原相机投屏运行中")
            .setContentText("正在向副机低延迟共享白名单画面，切出白名单将自动隐藏隐私")
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIF_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            )
        } else {
            startForeground(NOTIF_ID, notification)
        }
    }

    private fun startCasting(resultCode: Int, resultData: Intent) {
        stopProjectionOnly()

        val pm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        val projection = pm.getMediaProjection(resultCode, resultData)
        if (projection == null) {
            failCasting("系统未返回投屏授权")
            return
        }
        mediaProjection = projection

        val thread = HandlerThread("CamLinkScreenCapture").also { it.start() }
        captureThread = thread
        captureHandler = Handler(thread.looper)

        // Android 14+ requires registering a MediaProjection.Callback BEFORE createVirtualDisplay.
        projection.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() {
                super.onStop()
                mainHandler.post {
                    stopCasting()
                    stopSelf()
                }
            }
        }, captureHandler)

        isRunning = true
        sessionStartSec = System.currentTimeMillis() / 1000L

        CamLinkAccessibilityService.onForegroundAppChanged = { pkg ->
            evaluateWhitelistState(pkg)
        }
        CamLinkAccessibilityService.onEnabledChanged = { enabled ->
            // The whitelist works from now on; losing it later must hide the picture.
            if (enabled) allowUnprotected = false
            evaluateWhitelistState(CamLinkAccessibilityService.currentForegroundPackage)
            emitEvent(mapOf("event" to "accessibility_changed", "enabled" to enabled))
        }
        evaluateWhitelistState(CamLinkAccessibilityService.currentForegroundPackage)

        setupVirtualDisplay()
        overlayManager?.show()
        overlayManager?.setCleanWebcamMode(cleanWebcamMode)
        overlayManager?.updateStatus(isPrivacyPaused, viewerCount)
        startGalleryObserver()

        emitEvent(
            mapOf(
                "event" to "cast_started",
                "screenWidth" to currentCaptureWidth,
                "screenHeight" to currentCaptureHeight
            )
        )
    }

    fun recreateVirtualDisplay() {
        requestFreshFrame(0L)
    }

    /** Re-attaches the capture surface, which also makes the system emit a new frame. */
    fun requestFreshFrame(delayMs: Long) {
        captureHandler?.postDelayed({
            if (mediaProjection != null && isRunning) {
                try {
                    setupVirtualDisplay()
                } catch (_: Exception) {
                    // Keep streaming with the previous capture surface.
                }
            }
        }, delayMs)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        if (!isRunning) return
        val (w, h, _) = getRealDisplayMetrics()
        if (w == currentCaptureWidth && h == currentCaptureHeight) return
        recreateVirtualDisplay()
        emitEvent(mapOf("event" to "cast_resized", "screenWidth" to w, "screenHeight" to h))
    }

    /**
     * Creates the VirtualDisplay once and afterwards only resizes it. Android 14+
     * throws SecurityException if createVirtualDisplay() is called twice on the
     * same MediaProjection.
     */
    private fun setupVirtualDisplay() {
        val (rawW, rawH, densityDpi) = getRealDisplayMetrics()
        currentCaptureWidth = rawW
        currentCaptureHeight = rawH

        val minSide = minOf(rawW, rawH).coerceAtLeast(1)
        val scale = if (minSide > targetShortSide) {
            targetShortSide.toFloat() / minSide.toFloat()
        } else {
            1.0f
        }
        val capW = ((rawW * scale).toInt() and 1.inv()).coerceAtLeast(160)
        val capH = ((rawH * scale).toInt() and 1.inv()).coerceAtLeast(160)

        val reader = ImageReader.newInstance(capW, capH, PixelFormat.RGBA_8888, 2)

        reader.setOnImageAvailableListener({ r ->
            val image = try {
                r.acquireLatestImage()
            } catch (_: Exception) {
                null
            } ?: return@setOnImageAvailableListener

            try {
                // Zero-leak privacy shield & backpressure gate
                val now = System.currentTimeMillis()
                if (!isRunning ||
                    isPrivacyPaused ||
                    viewerCount <= 0 ||
                    now - lastFrameTimestampMs < minFrameIntervalMs ||
                    !isProcessingFrame.compareAndSet(false, true)
                ) {
                    return@setOnImageAvailableListener
                }

                try {
                    lastFrameTimestampMs = now
                    val plane = image.planes[0]
                    val buffer = plane.buffer
                    val pixelStride = plane.pixelStride
                    val rowStride = plane.rowStride
                    val rowPadding = rowStride - pixelStride * capW
                    val paddedWidth = capW + rowPadding / pixelStride

                    val rawBmp = Bitmap.createBitmap(
                        paddedWidth,
                        capH,
                        Bitmap.Config.ARGB_8888
                    )
                    rawBmp.copyPixelsFromBuffer(buffer)

                    val finalBmp = if (paddedWidth != capW) {
                        val cropped = Bitmap.createBitmap(rawBmp, 0, 0, capW, capH)
                        rawBmp.recycle()
                        cropped
                    } else {
                        rawBmp
                    }

                    val baos = ByteArrayOutputStream(40 * 1024)
                    finalBmp.compress(Bitmap.CompressFormat.JPEG, jpegQuality, baos)
                    finalBmp.recycle()

                    val jpegBytes = baos.toByteArray()
                    onFrameEncoded?.invoke(jpegBytes)
                } finally {
                    isProcessingFrame.set(false)
                }
            } catch (_: Exception) {
                isProcessingFrame.set(false)
            } finally {
                image.close()
            }
        }, captureHandler)

        val previousReader = imageReader
        val existingDisplay = virtualDisplay
        try {
            if (existingDisplay == null) {
                virtualDisplay = mediaProjection?.createVirtualDisplay(
                    "CamLinkVirtualDisplay",
                    capW,
                    capH,
                    densityDpi,
                    DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                    reader.surface,
                    null,
                    captureHandler
                )
            } else {
                existingDisplay.resize(capW, capH, densityDpi)
                existingDisplay.surface = reader.surface
            }
        } catch (e: Exception) {
            reader.close()
            throw e
        }
        imageReader = reader
        previousReader?.close()
    }

    private fun failCasting(reason: String) {
        stopCasting()
        emitEvent(mapOf("event" to "cast_failed", "reason" to reason))
        stopSelf()
    }

    fun evaluateWhitelistState(foregroundPkg: String) {
        val paused: Boolean
        val reason: String

        if (!whitelistEnabled) {
            paused = false
            reason = ""
        } else if (!CamLinkAccessibilityService.isEnabled()) {
            // Without accessibility we cannot see which app is open: hide by default.
            paused = !allowUnprotected
            reason = if (paused) "主机的无障碍服务已关闭，白名单无法判断当前应用，画面已隐藏" else ""
        } else if (CamLinkAccessibilityService.visiblePackages.all {
                it == packageName || it in whitelistedPackages
            }
        ) {
            // CamLink itself is always safe (shows pairing / camera launch screen)
            paused = false
            reason = ""
        } else {
            paused = true
            reason = "主机已切出白名单应用，画面与远程触控已自动隐私锁定"
        }

        if (paused != isPrivacyPaused) {
            isPrivacyPaused = paused
            if (paused) {
                CamLinkAccessibilityService.instance?.touchInjector?.releaseAll()
            }
            overlayManager?.updateStatus(paused, viewerCount)
            emitEvent(
                mapOf(
                    "event" to "privacy_changed",
                    "isPrivacyPaused" to paused,
                    "privacyReason" to reason,
                    "foregroundPackage" to foregroundPkg
                )
            )
            if (!paused) {
                requestFreshFrame(0L)
            }
        }
    }

    private fun startGalleryObserver() {
        stopGalleryObserver()
        val observer = object : ContentObserver(Handler(Looper.getMainLooper())) {
            override fun onChange(selfChange: Boolean, uri: Uri?) {
                super.onChange(selfChange, uri)
                captureHandler?.postDelayed({ checkLatestMediaStorePhoto() }, 450L)
            }
        }
        galleryObserver = observer
        try {
            contentResolver.registerContentObserver(
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                true,
                observer
            )
        } catch (_: Exception) {
        }
    }

    private fun stopGalleryObserver() {
        galleryObserver?.let {
            try {
                contentResolver.unregisterContentObserver(it)
            } catch (_: Exception) {
            }
        }
        galleryObserver = null
    }

    private fun checkLatestMediaStorePhoto() {
        if (!isRunning) return

        val projection = mutableListOf(
            MediaStore.Images.Media._ID,
            MediaStore.Images.Media.DISPLAY_NAME,
            MediaStore.Images.Media.SIZE,
            MediaStore.Images.Media.WIDTH,
            MediaStore.Images.Media.HEIGHT,
            MediaStore.Images.Media.DATE_ADDED
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            projection.add(MediaStore.Images.Media.IS_PENDING)
        }

        val sortOrder = "${MediaStore.Images.Media.DATE_ADDED} DESC"
        try {
            contentResolver.query(
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                projection.toTypedArray(),
                "${MediaStore.Images.Media.DATE_ADDED} >= ?",
                arrayOf((sessionStartSec - 2L).toString()),
                sortOrder
            )?.use { cursor ->
                if (!cursor.moveToFirst()) return
                val id = cursor.getLong(cursor.getColumnIndexOrThrow(MediaStore.Images.Media._ID))
                val size = cursor.getLong(cursor.getColumnIndexOrThrow(MediaStore.Images.Media.SIZE))
                if (size <= 0L || seenPhotoIds.contains(id)) return

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val pendingIdx = cursor.getColumnIndex(MediaStore.Images.Media.IS_PENDING)
                    if (pendingIdx >= 0 && cursor.getInt(pendingIdx) != 0) {
                        // Camera app is still flushing HDR/AI processing; wait for next onChange.
                        return
                    }
                }

                val name = cursor.getString(cursor.getColumnIndexOrThrow(MediaStore.Images.Media.DISPLAY_NAME))
                    ?: "photo_$id.jpg"
                val width = cursor.getInt(cursor.getColumnIndexOrThrow(MediaStore.Images.Media.WIDTH))
                val height = cursor.getInt(cursor.getColumnIndexOrThrow(MediaStore.Images.Media.HEIGHT))

                seenPhotoIds.add(id)
                if (seenPhotoIds.size > 60) {
                    seenPhotoIds.iterator().let { it.next(); it.remove() }
                }

                val contentUri = Uri.withAppendedPath(
                    MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                    id.toString()
                )
                val cachedFile = File(cacheDir, "oem_sync_${id}_$name")
                contentResolver.openInputStream(contentUri)?.use { input ->
                    FileOutputStream(cachedFile).use { output ->
                        input.copyTo(output)
                    }
                } ?: return

                emitEvent(
                    mapOf(
                        "event" to "new_photo",
                        "filePath" to cachedFile.absolutePath,
                        "width" to width,
                        "height" to height,
                        "fileSizeBytes" to cachedFile.length()
                    )
                )
            }
        } catch (_: Exception) {
        }
    }

    private fun getRealDisplayMetrics(): Triple<Int, Int, Int> {
        val wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        val densityDpi = resources.displayMetrics.densityDpi
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bounds = wm.maximumWindowMetrics.bounds
            Triple(bounds.width(), bounds.height(), densityDpi)
        } else {
            val dm = DisplayMetrics()
            @Suppress("DEPRECATION")
            wm.defaultDisplay.getRealMetrics(dm)
            Triple(dm.widthPixels, dm.heightPixels, dm.densityDpi)
        }
    }

    private fun emitEvent(map: Map<String, Any>) {
        mainHandler.post {
            onEventEmitted?.invoke(map)
        }
    }

    private fun stopProjectionOnly() {
        virtualDisplay?.release()
        virtualDisplay = null
        // Close on the capture thread so a frame that is still being encoded finishes first.
        val reader = imageReader
        imageReader = null
        if (reader != null && captureHandler?.post { reader.close() } != true) {
            reader.close()
        }
        try {
            mediaProjection?.stop()
        } catch (_: Exception) {
        }
        mediaProjection = null
        captureThread?.quitSafely()
        captureThread = null
        captureHandler = null
    }

    private fun stopCasting() {
        val wasRunning = isRunning
        isRunning = false
        isPrivacyPaused = false
        CamLinkAccessibilityService.onForegroundAppChanged = null
        CamLinkAccessibilityService.onEnabledChanged = null
        CamLinkAccessibilityService.instance?.touchInjector?.releaseAll()
        stopGalleryObserver()
        overlayManager?.hide()
        stopProjectionOnly()
        if (wasRunning) {
            emitEvent(mapOf("event" to "cast_stopped"))
        }
    }

    override fun onDestroy() {
        stopCasting()
        activeService = null
        super.onDestroy()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "CamLink 屏幕投屏服务",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "保持系统原相机双机低延迟投屏与白名单隐私保护运行"
            }
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.createNotificationChannel(channel)
        }
    }
}
