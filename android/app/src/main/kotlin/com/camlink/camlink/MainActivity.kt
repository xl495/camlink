package com.camlink.camlink

import android.annotation.SuppressLint
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiManager
import android.net.wifi.WifiNetworkSpecifier
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.camlink/hotspot"
    private var hotspotReservation: WifiManager.LocalOnlyHotspotReservation? = null
    private var activeNetworkCallback: ConnectivityManager.NetworkCallback? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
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
    }

    @SuppressLint("MissingPermission")
    private fun startLocalOnlyHotspot(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            result.error("UNSUPPORTED", "需要 Android 8.0 及以上系统支持免流量本地热点", null)
            return
        }

        // Reuse active reservation if already running.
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
                Handler(Looper.getMainLooper())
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
        val mainHandler = Handler(Looper.getMainLooper())

        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                super.onAvailable(network)
                // Bind app sockets directly to this offline local Wi-Fi network
                // so Android never routes packets over 5G cellular!
                connectivityManager.bindProcessToNetwork(network)
                if (!replied) {
                    replied = true
                    mainHandler.post {
                        result.success(
                            mapOf(
                                "joined" to true,
                                "copiedPassword" to false,
                                "message" to "已成功接入直连热点 $ssid"
                            )
                        )
                    }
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
