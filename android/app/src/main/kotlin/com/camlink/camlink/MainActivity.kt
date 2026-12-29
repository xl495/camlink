package com.camlink.camlink

import android.annotation.SuppressLint
import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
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
    private val mainHandler = Handler(Looper.getMainLooper())

    private var hotspotReservation: WifiManager.LocalOnlyHotspotReservation? = null
    private var activeNetworkCallback: ConnectivityManager.NetworkCallback? = null

    private var pendingScreenCastResult: MethodChannel.Result? = null
    private var autoOpenCameraAfterCast: Boolean = false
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
                if (ScreenCastService.isRunning) {
                    if (autoOpenCameraAfterCast) {
                        launchSystemCameraApp()
                    }
                    result.success(true)
                    return
                }
                pendingScreenCastResult = result
                val pm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                startActivityForResult(pm.createScreenCaptureIntent(), requestCodeMediaProjection)
            }

            "stopScreenCast" -> {
                val stopIntent = Intent(this, ScreenCastService::class.java).apply {
                    action = ScreenCastService.ACTION_STOP
                }
                startService(stopIntent)
                result.success(null)
            }

            "openSystemCamera" -> {
                val launched = launchSystemCameraApp()
                result.success(launched)
            }

            "setStreamQuality" -> {
                val maxLongSide = call.argument<Int>("maxLongSide") ?: 720
                val quality = call.argument<Int>("jpegQuality") ?: 72
                val targetFps = call.argument<Int>("targetFps") ?: 24
                ScreenCastService.updateStreamQuality(maxLongSide, quality, targetFps)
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
                    mainHandler.postDelayed({ launchSystemCameraApp() }, 450L)
                }
                callback?.success(true)
            } else {
                callback?.success(false)
            }
        }
    }

    private fun launchSystemCameraApp(): Boolean {
        val candidates = listOf(
            Intent(MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA),
            Intent(MediaStore.ACTION_IMAGE_CAPTURE)
        )
        for (intent in candidates) {
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            if (intent.resolveActivity(packageManager) != null) {
                try {
                    startActivity(intent)
                    return true
                } catch (_: Exception) {
                }
            }
        }
        return false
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
            "camera", "cam", "photo", "meitu", "beauty", "qingyan", "lightroom",
            "blackmagic", "proshot", "gcam", "opencamera", "相机", "美颜", "轻颜", "一甜", "醒图", "无他"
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
