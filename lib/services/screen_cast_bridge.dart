import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/host_screen_info.dart';
import '../models/protocol_message.dart';

class InstalledAppItem {
  const InstalledAppItem({
    required this.packageName,
    required this.label,
    required this.isCameraApp,
  });

  factory InstalledAppItem.fromMap(Map<Object?, Object?> map) {
    return InstalledAppItem(
      packageName: map['packageName']?.toString() ?? '',
      label: map['label']?.toString() ?? '',
      isCameraApp: (map['isCameraApp'] as bool?) ?? false,
    );
  }

  final String packageName;
  final String label;
  final bool isCameraApp;
}

/// What actually happened after asking Android to open the OEM camera. The
/// system can drop background launches without any error.
enum CameraLaunchStatus {
  opened,
  unconfirmed,
  blocked,
  noCamera;

  static CameraLaunchStatus parse(String? raw) => switch (raw) {
        'opened' => opened,
        'blocked' => blocked,
        'no_camera' => noCamera,
        _ => unconfirmed,
      };
}

class HostNativePermissions {
  const HostNativePermissions({
    required this.accessibilityEnabled,
    required this.overlayEnabled,
    required this.gallerySyncEnabled,
    required this.isCasting,
    required this.isPrivacyPaused,
    required this.deviceModel,
  });

  final bool accessibilityEnabled;
  final bool overlayEnabled;
  final bool gallerySyncEnabled;
  final bool isCasting;
  final bool isPrivacyPaused;
  final String deviceModel;
}

/// Dart bridge to `com.camlink/screencast` implemented natively in Kotlin.
class ScreenCastBridge {
  static const MethodChannel _methodChannel =
      MethodChannel('com.camlink/screencast');
  static const EventChannel _frameEventChannel =
      EventChannel('com.camlink/screencast_frames');
  static const EventChannel _stateEventChannel =
      EventChannel('com.camlink/screencast_events');

  Stream<Uint8List> get encodedFrameStream => _frameEventChannel
      .receiveBroadcastStream()
      .where((dynamic event) => event is Uint8List)
      .cast<Uint8List>();

  Stream<Map<String, dynamic>> get castEventsStream => _stateEventChannel
      .receiveBroadcastStream()
      .where((dynamic event) => event is Map)
      .map(
        (dynamic event) => Map<String, dynamic>.from(event as Map<Object?, Object?>),
      );

  Future<HostNativePermissions> getPermissionsStatus() async {
    if (!Platform.isAndroid) {
      return const HostNativePermissions(
        accessibilityEnabled: false,
        overlayEnabled: false,
        gallerySyncEnabled: false,
        isCasting: false,
        isPrivacyPaused: false,
        deviceModel: 'Desktop/Simulator',
      );
    }
    final Map<Object?, Object?>? res = await _methodChannel
        .invokeMethod<Map<Object?, Object?>>('getPermissionsStatus');
    final bool hasPhotos = await Permission.photos.isGranted ||
        await Permission.storage.isGranted;

    return HostNativePermissions(
      accessibilityEnabled: (res?['accessibilityEnabled'] as bool?) ?? false,
      overlayEnabled: (res?['overlayEnabled'] as bool?) ?? false,
      gallerySyncEnabled: hasPhotos,
      isCasting: (res?['isCasting'] as bool?) ?? false,
      isPrivacyPaused: (res?['isPrivacyPaused'] as bool?) ?? false,
      deviceModel: res?['deviceModel']?.toString() ?? 'Android 主机',
    );
  }

  Future<void> openAccessibilitySettings() async {
    if (!Platform.isAndroid) return;
    await _methodChannel.invokeMethod<void>('openAccessibilitySettings');
  }

  Future<void> openOverlaySettings() async {
    if (!Platform.isAndroid) return;
    await _methodChannel.invokeMethod<void>('openOverlaySettings');
  }

  Future<bool> requestGalleryAndNotificationPermissions() async {
    if (!Platform.isAndroid) return false;
    await Permission.notification.request();
    final PermissionStatus photoStatus = await Permission.photos.request();
    if (photoStatus.isGranted || photoStatus.isLimited) {
      return true;
    }
    final PermissionStatus storageStatus = await Permission.storage.request();
    return storageStatus.isGranted;
  }

  Future<List<InstalledAppItem>> listInstalledApps() async {
    if (!Platform.isAndroid) {
      return const <InstalledAppItem>[];
    }
    final List<Object?>? raw =
        await _methodChannel.invokeMethod<List<Object?>>('listInstalledApps');
    if (raw == null) return const <InstalledAppItem>[];
    return raw
        .whereType<Map<Object?, Object?>>()
        .map(InstalledAppItem.fromMap)
        .toList();
  }

  Future<void> updateWhitelist({
    required bool enabled,
    required Set<String> packages,
  }) async {
    if (!Platform.isAndroid) return;
    await _methodChannel.invokeMethod<void>(
      'updateWhitelist',
      <String, dynamic>{
        'enabled': enabled,
        'packages': packages.toList(),
      },
    );
  }

  Future<bool> startScreenCast({
    bool openCamera = true,
    bool allowUnprotected = false,
  }) async {
    if (!Platform.isAndroid) return false;
    await Permission.notification.request();
    final bool? ok = await _methodChannel.invokeMethod<bool>(
      'startScreenCast',
      <String, dynamic>{
        'openCamera': openCamera,
        'allowUnprotected': allowUnprotected,
      },
    );
    return ok ?? false;
  }

  Future<void> stopScreenCast() async {
    if (!Platform.isAndroid) return;
    await _methodChannel.invokeMethod<void>('stopScreenCast');
  }

  Future<CameraLaunchStatus> openSystemCamera() async {
    if (!Platform.isAndroid) return CameraLaunchStatus.noCamera;
    return CameraLaunchStatus.parse(
      await _methodChannel.invokeMethod<String>('openSystemCamera'),
    );
  }

  Future<void> setKeepScreenOn(bool on) async {
    if (!Platform.isAndroid) return;
    await _methodChannel.invokeMethod<void>(
      'setKeepScreenOn',
      <String, dynamic>{'on': on},
    );
  }

  Future<void> setStreamQuality(StreamQualityPreset preset) async {
    if (!Platform.isAndroid) return;
    await _methodChannel.invokeMethod<void>(
      'setStreamQuality',
      <String, dynamic>{
        'shortSide': preset.shortSide,
        'jpegQuality': preset.jpegQuality,
        'targetFps': preset.targetFps,
      },
    );
  }

  Future<void> setViewerCount(int count) async {
    if (!Platform.isAndroid) return;
    await _methodChannel.invokeMethod<void>(
      'setViewerCount',
      <String, dynamic>{'count': count},
    );
  }

  Future<void> setCleanWebcamMode(bool clean) async {
    if (!Platform.isAndroid) return;
    await _methodChannel.invokeMethod<void>(
      'setCleanWebcamMode',
      <String, dynamic>{'clean': clean},
    );
  }

  Future<bool> injectTouch(List<dynamic> events) async {
    if (!Platform.isAndroid) return false;
    final bool? ok = await _methodChannel.invokeMethod<bool>(
      'injectTouch',
      <String, dynamic>{'events': events},
    );
    return ok ?? false;
  }

  Future<bool> performGlobalAction(String action) async {
    if (!Platform.isAndroid) return false;
    final bool? ok = await _methodChannel.invokeMethod<bool>(
      'performGlobalAction',
      <String, dynamic>{'action': action},
    );
    return ok ?? false;
  }

  Future<bool> injectRemoteTap(double normX, double normY) async {
    if (!Platform.isAndroid) return false;
    final bool? ok = await _methodChannel.invokeMethod<bool>(
      'injectRemoteTap',
      <String, dynamic>{'x': normX, 'y': normY},
    );
    return ok ?? false;
  }

  Future<bool> injectRemoteSwipe({
    required double x1,
    required double y1,
    required double x2,
    required double y2,
    int durationMs = 260,
  }) async {
    if (!Platform.isAndroid) return false;
    final bool? ok = await _methodChannel.invokeMethod<bool>(
      'injectRemoteSwipe',
      <String, dynamic>{
        'x1': x1,
        'y1': y1,
        'x2': x2,
        'y2': y2,
        'durationMs': durationMs,
      },
    );
    return ok ?? false;
  }

  Future<void> updateOverlayStrokes({
    required bool showGrid,
    required List<OverlayStroke> strokes,
  }) async {
    if (!Platform.isAndroid) return;
    await _methodChannel.invokeMethod<void>(
      'updateOverlayStrokes',
      <String, dynamic>{
        'showGrid': showGrid,
        'strokes': strokes.map((OverlayStroke s) => s.toJson()).toList(),
      },
    );
  }

  Future<void> showOverlayNudge(String label) async {
    if (!Platform.isAndroid) return;
    await _methodChannel.invokeMethod<void>(
      'showOverlayNudge',
      <String, dynamic>{'label': label},
    );
  }

  Future<void> updateOverlayCountdown(int remainingSec) async {
    if (!Platform.isAndroid) return;
    await _methodChannel.invokeMethod<void>(
      'updateOverlayCountdown',
      <String, dynamic>{'remainingSec': remainingSec},
    );
  }
}
