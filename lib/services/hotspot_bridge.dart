import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

class LocalHotspotInfo {
  const LocalHotspotInfo({
    required this.ssid,
    required this.password,
  });

  final String ssid;
  final String password;
}

class HotspotJoinResult {
  const HotspotJoinResult({
    required this.joined,
    required this.copiedPasswordFallback,
    required this.message,
    this.gatewayIp,
  });

  final bool joined;
  final bool copiedPasswordFallback;
  final String message;
  final String? gatewayIp;
}

/// Cross-platform bridge to `com.camlink/hotspot` implemented natively in
/// Kotlin (`MainActivity.kt`) and Swift (`AppDelegate.swift`).
///
/// - Android Host: starts a zero-mobile-data `WifiManager.startLocalOnlyHotspot`
/// - iOS Viewer: one-tap joins via `NEHotspotConfigurationManager` (with automatic
///   clipboard fallback when signed without the paid HotspotConfiguration entitlement)
/// - Android Viewer: joins via `WifiNetworkSpecifier` and binds socket routing via
///   `ConnectivityManager.bindProcessToNetwork` so offline hotspot traffic never
///   leaks onto 5G cellular
class HotspotBridge {
  static const MethodChannel _channel = MethodChannel('com.camlink/hotspot');

  bool get supportsProgrammaticLocalHotspot => Platform.isAndroid;

  Future<LocalHotspotInfo> startLocalOnlyHotspot() async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('iOS 请在系统设置开启「个人热点」，并在下方填入热点信息生成一码直连二维码');
    }

    // Request Android 13+ NEARBY_WIFI_DEVICES or Android <=12 fine location.
    final PermissionStatus nearbyStatus =
        await Permission.nearbyWifiDevices.request();
    if (!nearbyStatus.isGranted) {
      await Permission.locationWhenInUse.request();
    }

    final Map<Object?, Object?>? res = await _channel.invokeMethod<
        Map<Object?, Object?>>('startLocalOnlyHotspot');
    if (res == null) {
      throw PlatformException(
        code: 'HOTSPOT_NULL',
        message: '未能启动本地免流量热点',
      );
    }
    return LocalHotspotInfo(
      ssid: (res['ssid']?.toString()) ?? '',
      password: (res['password']?.toString()) ?? '',
    );
  }

  Future<void> stopLocalOnlyHotspot() async {
    if (!Platform.isAndroid) {
      return;
    }
    try {
      await _channel.invokeMethod<void>('stopLocalOnlyHotspot');
    } catch (_) {}
  }

  Future<HotspotJoinResult> joinHotspot({
    required String ssid,
    required String password,
  }) async {
    if (ssid.trim().isEmpty) {
      return const HotspotJoinResult(
        joined: false,
        copiedPasswordFallback: false,
        message: '热点名称为空',
      );
    }
    try {
      final Map<Object?, Object?>? res =
          await _channel.invokeMethod<Map<Object?, Object?>>(
        'joinHotspot',
        <String, dynamic>{
          'ssid': ssid,
          'password': password,
        },
      );
      final bool joined = (res?['joined'] as bool?) ?? false;
      final bool copied = (res?['copiedPassword'] as bool?) ?? false;
      final String rawGw = (res?['gatewayIp']?.toString() ?? '').trim();
      final String msg = (res?['message']?.toString()) ??
          (joined ? '已连入热点 $ssid' : '无法自动连入热点');
      return HotspotJoinResult(
        joined: joined,
        copiedPasswordFallback: copied,
        message: msg,
        gatewayIp: rawGw.isEmpty ? null : rawGw,
      );
    } on PlatformException catch (e) {
      await Clipboard.setData(ClipboardData(text: password));
      return HotspotJoinResult(
        joined: false,
        copiedPasswordFallback: true,
        message:
            '热点密码已自动复制 (${e.message ?? e.code})，请在系统 Wi-Fi 选择 "$ssid" 粘贴连接',
      );
    }
  }

  Future<void> unbindHotspotNetwork() async {
    if (!Platform.isAndroid) {
      return;
    }
    try {
      await _channel.invokeMethod<void>('unbindHotspotNetwork');
    } catch (_) {}
  }
}
