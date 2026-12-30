package com.camlink.camlink

import android.accessibilityservice.AccessibilityService
import android.annotation.SuppressLint
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionConfig
import android.media.projection.MediaProjectionManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.Uri
import android.net.wifi.WifiManager
import android.net.wifi.WifiNetworkSpecifier
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val hotspotChannelName = "com.camlink/hotspot"
    private val screenCastChannelName = "com.camlink/screencast"
    private val frameEventChannelName = "com.camlink/screencast_frames"
    private val stateEventChannelName = "com.camlink/screencast_events"

    private val requestCodeMediaProjection = 9042
    private val openCameraNotificationId = 8766
    private val mainHandler = Handler(Looper.getMainLooper())

    private var hotspotReservation: WifiManager.LocalOnlyHotspotReservation? = null
    private var activeNetworkCallback: ConnectivityManager.NetworkCallback? = null

    private var pendingScreenCastResult: MethodChannel.Result? = null
    private var autoOpenCameraAfterCast: Boolean = false
    private var isActivityResumed: Boolean = false
    private var frameEventSink: EventChannel.EventSink? = null
    private var stateEventSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 1. Outdoor Zero-Data Hotspot & WifiNetworkSpecifier Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, hotspotChannelName)
            .setMethodCallHandler { call: MethodCall, result: MethodChannel.Result ->
                when (call.method) {
                    "startLocalOnlyHotspot" -> startLocalOnlyHotspot(result)
                    "stopLocalOnlyHotspot" -> {
                        stopLocalOnlyHotspotInternal()
                        result.success(null)
                    }
                    "joinHotspot" -> {
                        val ssid = call.argument<String>("ssid") ?: ""
                        val password = call.argument<String>("password") ?: ""
                        joinHotspot(ssid, password, result)
                    }
                    "unbindHotspotNetwork" -> {
                        unbindNetworkInternal()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // 2. Native Screen Cast, Whitelist Privacy Shield, Accessibility Remote Touch & Overlay Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, screenCastChannelName)
            .setMethodCallHandler { call: MethodCall, result: MethodChannel.Result ->
                handleScreenCastMethod(call, result)
            }

        // 3. Binary JPEG Live Screen Frame EventChannel
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, frameEventChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    frameEventSink = events
                    ScreenCastService.onFrameEncoded = { bytes ->
                        mainHandler.post {
                            frameEventSink?.success(bytes)
                        }
                    }
                }

                override fun onCancel(arguments: Any?) {
                    frameEventSink = null
                    ScreenCastService.onFrameEncoded = null
                }
            })

        // 4. Cast Lifecycle, Whitelist Privacy State & Auto OEM Gallery Photo Events
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, stateEventChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    stateEventSink = events
                    ScreenCastService.onEventEmitted = { map ->
                        mainHandler.post {
                            stateEventSink?.success(map)
                        }
                    }
                }

                override fun onCancel(arguments: Any?) {
                    stateEventSink = null
                    ScreenCastService.onEventEmitted = null
                }
            })
    }

    private fun handleScreenCastMethod(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getPermissionsStatus" -> {
                result.success(
                    mapOf(
                        "accessibilityEnabled" to CamLinkAccessibilityService.isEnabled(),
                        "overlayEnabled" to Settings.canDrawOverlays(this),
                        "isCasting" to ScreenCastService.isRunning,
                        "isPrivacyPaused" to ScreenCastService.isPrivacyPaused,
                        "deviceModel" to "${Build.MANUFACTURER} ${Build.MODEL}".trim()
                    )
                )
            }

            "openAccessibilitySettings" -> {
                try {
                    startActivity(
                        Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                    )
                } catch (_: Exception) {
                }
                result.success(null)
            }

            "openOverlaySettings" -> {
                try {
                    val intent = Intent(
                        Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                        Uri.parse("package:$packageName")
                    ).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(intent)
                } catch (_: Exception) {
                }
                result.success(null)
            }

            "listInstalledApps" -> {
                result.success(queryInstalledAppsForWhitelist())
            }

            "updateWhitelist" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                val pkgs = call.argument<List<String>>("packages") ?: emptyList()
                ScreenCastService.updateWhitelistConfig(enabled, pkgs.toSet())
                result.success(null)
            }

            "startScreenCast" -> {
                autoOpenCameraAfterCast = call.argument<Boolean>("openCamera") ?: true
                ScreenCastService.allowUnprotected =
                    call.argument<Boolean>("allowUnprotected") ?: false
                if (ScreenCastService.isRunning) {
                    if (autoOpenCameraAfterCast) {
                        openSystemCamera(null)
                    }
                    result.success(true)
                    return
                }
                if (pendingScreenCastResult != null) {
                    // The system consent dialog is already showing.
                    result.success(false)
                    return
                }
                pendingScreenCastResult = result
                val pm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                val consentIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    // Skip Android 14's "single app" option: it would keep sharing the
                    // picked app instead of the camera we open next.
                    pm.createScreenCaptureIntent(MediaProjectionConfig.createConfigForDefaultDisplay())
                } else {
                    pm.createScreenCaptureIntent()
                }
                startActivityForResult(consentIntent, requestCodeMediaProjection)
            }

            "stopScreenCast" -> {
                val stopIntent = Intent(this, ScreenCastService::class.java).apply {
                    action = ScreenCastService.ACTION_STOP
                }
                startService(stopIntent)
                result.success(null)
            }

            "openSystemCamera" -> {
                openSystemCamera(result)
            }

            "setKeepScreenOn" -> {
                if (call.argument<Boolean>("on") == true) {
                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                } else {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                }
                result.success(null)
            }

            "setStreamQuality" -> {
                val shortSide = call.argument<Int>("shortSide") ?: 720
                val quality = call.argument<Int>("jpegQuality") ?: 72
                val targetFps = call.argument<Int>("targetFps") ?: 24
                ScreenCastService.updateStreamQuality(shortSide, quality, targetFps)
                result.success(null)
            }

            "setViewerCount" -> {
                val count = call.argument<Int>("count") ?: 0
                ScreenCastService.updateViewerCount(count)
                result.success(null)
            }

            "setCleanWebcamMode" -> {
                val clean = call.argument<Boolean>("clean") ?: false
                ScreenCastService.updateCleanWebcamMode(clean)
                result.success(null)
            }

            "injectTouch" -> {
                val service = CamLinkAccessibilityService.instance
                if (service == null || !ScreenCastService.isRunning || ScreenCastService.isPrivacyPaused) {
                    result.success(false)
                    return
                }
                val events = (call.argument<List<*>>("events") ?: emptyList<Any?>())
                    .mapNotNull { (it as? List<*>)?.filterIsInstance<Number>() }
                    .filter { it.size >= 4 }
                events.lastOrNull { it[1].toInt() == RemoteTouchInjector.ACTION_DOWN }?.let {
                    ScreenCastService.activeService?.overlayManager
                        ?.showRemoteTapFeedback(it[2].toFloat(), it[3].toFloat())
                }
                service.touchInjector.handle(events)
                result.success(true)
            }

            "performGlobalAction" -> {
                val action = when (call.argument<String>("action")) {
                    "back" -> AccessibilityService.GLOBAL_ACTION_BACK
                    // Leaving the shared app only makes sense when everything is shared.
                    "home" -> AccessibilityService.GLOBAL_ACTION_HOME
                        .takeIf { !ScreenCastService.whitelistEnabled }
                    "recents" -> AccessibilityService.GLOBAL_ACTION_RECENTS
                        .takeIf { !ScreenCastService.whitelistEnabled }
                    else -> null
                }
                val service = CamLinkAccessibilityService.instance
                // A remote swipe can pull the shade down and trigger the privacy
                // shield; let "back" close it again, but nothing else.
                val allowed = !ScreenCastService.isPrivacyPaused ||
                    (action == AccessibilityService.GLOBAL_ACTION_BACK &&
                        ScreenCastService.isPausedByNotificationShade())
                result.success(
                    action != null && service != null && ScreenCastService.isRunning &&
                        allowed && service.performGlobalAction(action)
                )
            }

            "injectRemoteTap" -> {
                // Privacy Lock: reject remote clicks whenever Host is outside whitelisted apps!
                if (ScreenCastService.isPrivacyPaused) {
                    result.success(false)
                    return
                }
                val x = (call.argument<Double>("x") ?: 0.5).toFloat()
                val y = (call.argument<Double>("y") ?: 0.5).toFloat()
                ScreenCastService.activeService?.overlayManager?.showRemoteTapFeedback(x, y)
                val ok = CamLinkAccessibilityService.instance?.performNormalizedTap(x, y) ?: false
                result.success(ok)
            }

            "injectRemoteSwipe" -> {
                if (ScreenCastService.isPrivacyPaused) {
                    result.success(false)
                    return
                }
                val x1 = (call.argument<Double>("x1") ?: 0.5).toFloat()
                val y1 = (call.argument<Double>("y1") ?: 0.5).toFloat()
                val x2 = (call.argument<Double>("x2") ?: 0.5).toFloat()
                val y2 = (call.argument<Double>("y2") ?: 0.5).toFloat()
                val durationMs = (call.argument<Int>("durationMs") ?: 260).toLong()
                val ok = CamLinkAccessibilityService.instance
                    ?.performNormalizedSwipe(x1, y1, x2, y2, durationMs) ?: false
                result.success(ok)
            }

            "updateOverlayStrokes" -> {
                val showGrid = call.argument<Boolean>("showGrid") ?: false
                val rawStrokes = call.argument<List<Map<String, Any?>>>("strokes") ?: emptyList()
                val parsed = rawStrokes.map { map ->
                    val rawPts = (map["points"] as? List<*>) ?: emptyList<Any?>()
                    val pts = rawPts.mapNotNull { item ->
                        val pair = item as? List<*>
                        if (pair != null && pair.size >= 2) {
                            val px = (pair[0] as? Number)?.toFloat() ?: 0f
                            val py = (pair[1] as? Number)?.toFloat() ?: 0f
                            Pair(px, py)
                        } else {
                            null
                        }
                    }
                    OverlayStrokeData(
                        points = pts,
                        color = (map["color"] as? Number)?.toInt() ?: 0xFFFFD60A.toInt(),
                        isRectBox = (map["isRectBox"] as? Boolean) ?: false,
                        label = map["label"] as? String
                    )
                }
                ScreenCastService.activeService?.overlayManager?.updateStrokes(showGrid, parsed)
                result.success(null)
            }

            "showOverlayNudge" -> {
                val label = call.argument<String>("label") ?: ""
                if (label.isNotEmpty()) {
                    ScreenCastService.activeService?.overlayManager?.showNudge(label)
                }
                result.success(null)
            }

            "updateOverlayCountdown" -> {
                val sec = call.argument<Int>("remainingSec") ?: 0
                ScreenCastService.activeService?.overlayManager?.updateCountdown(sec)
                result.success(null)
            }

            else -> result.notImplemented()
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == requestCodeMediaProjection) {
            val callback = pendingScreenCastResult
            pendingScreenCastResult = null
            if (resultCode == Activity.RESULT_OK && data != null) {
                val serviceIntent = Intent(this, ScreenCastService::class.java).apply {
                    action = ScreenCastService.ACTION_START
                    putExtra(ScreenCastService.EXTRA_RESULT_CODE, resultCode)
                    putExtra(ScreenCastService.EXTRA_RESULT_DATA, data)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    startForegroundService(serviceIntent)
                } else {
                    startService(serviceIntent)
                }
                if (autoOpenCameraAfterCast) {
                    mainHandler.postDelayed({ openSystemCamera(null) }, 450L)
                }
                callback?.success(true)
            } else {
                callback?.success(false)
            }
        }
    }

    override fun onResume() {
        super.onResume()
        isActivityResumed = true
    }

    override fun onPause() {
        isActivityResumed = false
        super.onPause()
    }

    /** Camera-capable packages, preinstalled ones first. */
    private fun findCameraPackages(): List<String> {
        return listOf(
            Intent(MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA),
            Intent(MediaStore.ACTION_IMAGE_CAPTURE)
        )
            .flatMap { packageManager.queryIntentActivities(it, PackageManager.MATCH_DEFAULT_ONLY) }
            .mapNotNull { it.activityInfo }
            .filter { it.packageName != packageName }
            .sortedByDescending { (it.applicationInfo.flags and ApplicationInfo.FLAG_SYSTEM) != 0 }
            .map { it.packageName }
            .distinct()
    }

    /**
     * ACTION_IMAGE_CAPTURE is deliberately not used for launching: it throws
     * SecurityException while our own declared CAMERA permission is not granted.
     */
    private fun buildCameraIntents(cameraPackages: List<String>): List<Intent> {
        val intents = ArrayList<Intent>()
        val still = Intent(MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA)
        val defaultPkg = packageManager
            .resolveActivity(still, PackageManager.MATCH_DEFAULT_ONLY)?.activityInfo?.packageName
        // When several cameras are installed this resolves to the system chooser; skip it.
        if (defaultPkg != null && defaultPkg in cameraPackages) {
            intents.add(Intent(still).setPackage(defaultPkg))
        }
        for (pkg in cameraPackages) {
            val direct = Intent(still).setPackage(pkg)
            if (direct.resolveActivity(packageManager) != null) {
                intents.add(direct)
            }
            packageManager.getLaunchIntentForPackage(pkg)?.let { intents.add(it) }
        }
        intents.forEach { it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
        return intents
    }

    /**
     * Opens the OEM camera and reports what really happened. Android drops
     * background activity launches without throwing, so the outcome is checked
     * shortly afterwards: `opened`, `unconfirmed`, `blocked` or `no_camera`.
     */
    private fun openSystemCamera(result: MethodChannel.Result?) {
        val cameraPackages = findCameraPackages()
        val intents = buildCameraIntents(cameraPackages)
        val wasForeground = isActivityResumed
        val launched = intents.firstOrNull { intent ->
            try {
                startActivity(intent)
                true
            } catch (_: Exception) {
                false
            }
        }
        if (launched == null) {
            reportCameraLaunch("no_camera", result)
            return
        }

        mainHandler.postDelayed({
            val status = when {
                wasForeground -> if (isActivityResumed) "blocked" else "opened"
                CamLinkAccessibilityService.isEnabled() ->
                    if (CamLinkAccessibilityService.currentForegroundPackage in cameraPackages) {
                        "opened"
                    } else {
                        "blocked"
                    }
                Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
                    Settings.canDrawOverlays(this) -> "unconfirmed"
                else -> "blocked"
            }
            if (status == "blocked") {
                showOpenCameraNotification(launched)
            } else {
                notificationManager().cancel(openCameraNotificationId)
            }
            reportCameraLaunch(status, result)
        }, 1500L)
    }

    private fun reportCameraLaunch(status: String, result: MethodChannel.Result?) {
        if (result != null) {
            result.success(status)
        } else {
            stateEventSink?.success(mapOf("event" to "camera_launch", "status" to status))
        }
    }

    private fun notificationManager(): NotificationManager =
        getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    /** Tapping a notification may always start an activity, so it is the fallback. */
    private fun showOpenCameraNotification(cameraIntent: Intent) {
        val channelId = "camlink_open_camera"
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            notificationManager().createNotificationChannel(
                NotificationChannel(channelId, "打开相机提醒", NotificationManager.IMPORTANCE_HIGH)
            )
            Notification.Builder(this, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).setPriority(Notification.PRIORITY_HIGH)
        }
        val tapIntent = PendingIntent.getActivity(
            this,
            1,
            cameraIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        notificationManager().notify(
            openCameraNotificationId,
            builder
                .setContentTitle("副机请你打开相机")
                .setContentText("点这里打开系统相机")
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentIntent(tapIntent)
                .setAutoCancel(true)
                .build()
        )
    }

    /**
     * Queries installed camera apps and launcher apps so the user can pick a
     * privacy whitelist (with OEM camera & popular photo apps pre-flagged!).
     */
    private fun queryInstalledAppsForWhitelist(): List<Map<String, Any>> {
        val pm = packageManager
        val cameraPackages = HashSet<String>()

        val cameraIntents = listOf(
            Intent(MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA),
            Intent(MediaStore.ACTION_IMAGE_CAPTURE)
        )
        for (ci in cameraIntents) {
            val resolved = pm.queryIntentActivities(ci, PackageManager.MATCH_DEFAULT_ONLY)
            for (ri in resolved) {
                val pkg = ri.activityInfo?.packageName ?: continue
                if (pkg != packageName) {
                    cameraPackages.add(pkg)
                }
            }
        }

        val launcherIntent = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }
        val launcherApps = pm.queryIntentActivities(launcherIntent, 0)
        val seen = HashSet<String>()
        val results = ArrayList<Map<String, Any>>()

        val cameraKeywords = listOf(
            "camera", "gcam", "b612", "blackmagic", "proshot", "相机", "轻颜", "一甜", "无他"
        )

        for (ri in launcherApps) {
            val pkg = ri.activityInfo?.packageName ?: continue
            if (pkg == packageName || !seen.add(pkg)) continue

            val label = ri.loadLabel(pm)?.toString()?.trim().orEmpty().ifEmpty { pkg }
            val lowerPkg = pkg.lowercase()
            val lowerLabel = label.lowercase()
            val isCam = cameraPackages.contains(pkg) ||
                cameraKeywords.any { kw -> lowerPkg.contains(kw) || lowerLabel.contains(kw) }

            results.add(
                mapOf(
                    "packageName" to pkg,
                    "label" to label,
                    "isCameraApp" to isCam
                )
            )
        }

        // Also include system camera packages that may not expose a normal launcher icon.
        for (pkg in cameraPackages) {
            if (!seen.add(pkg)) continue
            val label = try {
                val appInfo = pm.getApplicationInfo(pkg, 0)
                pm.getApplicationLabel(appInfo).toString()
            } catch (_: Exception) {
                pkg
            }
            results.add(
                mapOf(
                    "packageName" to pkg,
                    "label" to label,
                    "isCameraApp" to true
                )
            )
        }

        // Sort camera apps first, then alphabetically by label.
        return results.sortedWith(
            compareByDescending<Map<String, Any>> { it["isCameraApp"] as Boolean }
                .thenBy { (it["label"] as String).lowercase() }
        )
    }

    // --- Outdoor LocalOnlyHotspot & WifiNetworkSpecifier ---

    @SuppressLint("MissingPermission")
    private fun startLocalOnlyHotspot(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            result.error("UNSUPPORTED", "需要 Android 8.0 及以上系统支持免流量本地热点", null)
            return
        }

        hotspotReservation?.let { existing ->
            val existingCreds = extractHotspotCredentials(existing)
            if (existingCreds != null) {
                result.success(existingCreds)
                return
            }
        }

        val wifiManager =
            applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        var replied = false

        try {
            wifiManager.startLocalOnlyHotspot(
                object : WifiManager.LocalOnlyHotspotCallback() {
                    override fun onStarted(reservation: WifiManager.LocalOnlyHotspotReservation) {
                        super.onStarted(reservation)
                        hotspotReservation = reservation
                        if (!replied) {
                            replied = true
                            val creds = extractHotspotCredentials(reservation)
                            if (creds != null) {
                                result.success(creds)
                            } else {
                                result.error("CREDENTIAL_ERROR", "无法读取本地热点名称与密码", null)
                            }
                        }
                    }

                    override fun onFailed(reason: Int) {
                        super.onFailed(reason)
                        if (!replied) {
                            replied = true
                            result.error(
                                "HOTSPOT_FAILED",
                                "开启本地热点失败 (错误码 $reason)，请先关闭系统已打开的个人热点或检查附近设备权限",
                                null
                            )
                        }
                    }

                    override fun onStopped() {
                        super.onStopped()
                        hotspotReservation = null
                    }
                },
                mainHandler
            )
        } catch (e: SecurityException) {
            if (!replied) {
                replied = true
                result.error("PERMISSION_DENIED", "缺少附近 Wi-Fi 设备或定位权限: ${e.message}", null)
            }
        } catch (e: Exception) {
            if (!replied) {
                replied = true
                result.error("HOTSPOT_EXCEPTION", e.message ?: "启动本地热点异常", null)
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun extractHotspotCredentials(
        reservation: WifiManager.LocalOnlyHotspotReservation
    ): Map<String, String>? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val conf = reservation.softApConfiguration
            val ssid = conf.ssid ?: return null
            val pwd = conf.passphrase ?: ""
            mapOf("ssid" to ssid, "password" to pwd)
        } else {
            val conf = reservation.wifiConfiguration ?: return null
            mapOf(
                "ssid" to (conf.SSID ?: ""),
                "password" to (conf.preSharedKey ?: "")
            )
        }
    }

    private fun stopLocalOnlyHotspotInternal() {
        try {
            hotspotReservation?.close()
        } catch (_: Exception) {
        } finally {
            hotspotReservation = null
        }
    }

    private fun joinHotspot(ssid: String, password: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            copyPasswordToClipboard(password)
            result.success(
                mapOf(
                    "joined" to false,
                    "copiedPassword" to true,
                    "message" to "密码已复制，请在系统 Wi-Fi 列表选择 \"$ssid\" 连接"
                )
            )
            return
        }

        unbindNetworkInternal()

        val connectivityManager =
            applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager

        val specifierBuilder = WifiNetworkSpecifier.Builder().setSsid(ssid)
        if (password.isNotEmpty()) {
            specifierBuilder.setWpa2Passphrase(password)
        }

        val networkRequest = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .setNetworkSpecifier(specifierBuilder.build())
            .build()

        var replied = false

        val callback = object : ConnectivityManager.NetworkCallback() {
            private var boundNetwork: Network? = null

            private fun completeWithNetwork(network: Network, linkProps: android.net.LinkProperties?) {
                if (replied) return
                val gwIp = extractGatewayIpv4(linkProps ?: connectivityManager.getLinkProperties(network))
                if (gwIp != null) {
                    replied = true
                    mainHandler.post {
                        result.success(
                            mapOf(
                                "joined" to true,
                                "copiedPassword" to false,
                                "gatewayIp" to gwIp,
                                "message" to "已成功接入直连热点 $ssid (网关 $gwIp)"
                            )
                        )
                    }
                }
            }

            override fun onAvailable(network: Network) {
                super.onAvailable(network)
                boundNetwork = network
                connectivityManager.bindProcessToNetwork(network)
                completeWithNetwork(network, null)
                // Fallback after 600ms if LinkProperties callback didn't report a gateway yet
                mainHandler.postDelayed({
                    if (!replied) {
                        replied = true
                        val gwIp = extractGatewayIpv4(connectivityManager.getLinkProperties(network))
                        result.success(
                            mapOf(
                                "joined" to true,
                                "copiedPassword" to false,
                                "gatewayIp" to (gwIp ?: ""),
                                "message" to "已成功接入直连热点 $ssid"
                            )
                        )
                    }
                }, 600L)
            }

            override fun onLinkPropertiesChanged(
                network: Network,
                linkProperties: android.net.LinkProperties
            ) {
                super.onLinkPropertiesChanged(network, linkProperties)
                if (boundNetwork == network) {
                    completeWithNetwork(network, linkProperties)
                }
            }

            override fun onUnavailable() {
                super.onUnavailable()
                if (!replied) {
                    replied = true
                    copyPasswordToClipboard(password)
                    mainHandler.post {
                        result.success(
                            mapOf(
                                "joined" to false,
                                "copiedPassword" to true,
                                "gatewayIp" to "",
                                "message" to "未完成自动连接，密码已复制，也可在系统 Wi-Fi 中手动连入 \"$ssid\""
                            )
                        )
                    }
                }
            }

            override fun onLost(network: Network) {
                super.onLost(network)
                connectivityManager.bindProcessToNetwork(null)
            }
        }

        activeNetworkCallback = callback
        connectivityManager.requestNetwork(networkRequest, callback, 15000)
    }

    private fun extractGatewayIpv4(linkProperties: android.net.LinkProperties?): String? {
        if (linkProperties == null) return null
        // Android 11+ (API 30+): exact DHCP server IPv4 of the Host's LocalOnlyHotspot!
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val dhcpAddr = linkProperties.dhcpServerAddress
            if (dhcpAddr is java.net.Inet4Address && !dhcpAddr.isLoopbackAddress) {
                return dhcpAddr.hostAddress
            }
        }
        // Fallback: check route gateways
        for (route in linkProperties.routes) {
            val gw = route.gateway
            if (gw is java.net.Inet4Address && !gw.isAnyLocalAddress && !gw.isLoopbackAddress) {
                return gw.hostAddress
            }
        }
        return null
    }

    private fun unbindNetworkInternal() {
        val connectivityManager =
            applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        connectivityManager.bindProcessToNetwork(null)
        activeNetworkCallback?.let {
            try {
                connectivityManager.unregisterNetworkCallback(it)
            } catch (_: Exception) {
            }
        }
        activeNetworkCallback = null
    }

    private fun copyPasswordToClipboard(password: String) {
        if (password.isEmpty()) return
        val clipboard =
            applicationContext.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        clipboard.setPrimaryClip(ClipData.newPlainText("Wi-Fi Password", password))
    }

    override fun onDestroy() {
        stopLocalOnlyHotspotInternal()
        unbindNetworkInternal()
        super.onDestroy()
    }
}
