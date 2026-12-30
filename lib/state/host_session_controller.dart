import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/host_screen_info.dart';
import '../models/pairing_payload.dart';
import '../models/protocol_message.dart';
import '../services/frame_encoder_isolate.dart';
import '../services/host_local_server.dart';
import '../services/hotspot_bridge.dart';
import '../services/mdns_discovery_service.dart';
import '../services/network_utils.dart';
import '../services/screen_cast_bridge.dart';

class HostSessionState {
  const HostSessionState({
    required this.isInitializing,
    required this.screenInfo,
    required this.localIps,
    required this.serverPort,
    required this.sessionToken,
    required this.connectedViewers,
    required this.installedApps,
    required this.whitelistedPackages,
    required this.syncedPhotoCount,
    this.hotspotSsid,
    this.hotspotPassword,
    this.isProgrammaticHotspotActive = false,
    this.cleanWebcamMode = false,
    this.hasActiveVpn = false,
    this.lastCapturedThumb,
    this.statusMessage,
    this.errorMessage,
  });

  factory HostSessionState.initial() {
    return HostSessionState(
      isInitializing: true,
      screenInfo: HostScreenInfo.initial(),
      localIps: const <String>[],
      serverPort: 8765,
      sessionToken: '',
      connectedViewers: 0,
      installedApps: const <InstalledAppItem>[],
      whitelistedPackages: const <String>{},
      syncedPhotoCount: 0,
    );
  }

  final bool isInitializing;
  final HostScreenInfo screenInfo;
  final List<String> localIps;
  final int serverPort;
  final String sessionToken;
  final int connectedViewers;
  final List<InstalledAppItem> installedApps;
  final Set<String> whitelistedPackages;
  final int syncedPhotoCount;

  final String? hotspotSsid;
  final String? hotspotPassword;
  final bool isProgrammaticHotspotActive;
  final bool cleanWebcamMode;
  final bool hasActiveVpn;
  final Uint8List? lastCapturedThumb;
  final String? statusMessage;
  final String? errorMessage;

  String? get primaryIp => localIps.isNotEmpty ? localIps.first : null;

  String get pcMonitorUrl => primaryIp == null
      ? ''
      : 'http://$primaryIp:$serverPort/?token=$sessionToken';

  String get obsMjpegUrl => primaryIp == null
      ? ''
      : 'http://$primaryIp:$serverPort/mjpeg?token=$sessionToken';

  PairingPayload get pairingPayload => PairingPayload(
        hostName: screenInfo.deviceName,
        platform: 'Android',
        ips: localIps,
        port: serverPort,
        token: sessionToken,
        hotspotSsid: hotspotSsid,
        hotspotPassword: hotspotPassword,
      );

  HostSessionState copyWith({
    bool? isInitializing,
    HostScreenInfo? screenInfo,
    List<String>? localIps,
    int? serverPort,
    String? sessionToken,
    int? connectedViewers,
    List<InstalledAppItem>? installedApps,
    Set<String>? whitelistedPackages,
    int? syncedPhotoCount,
    String? hotspotSsid,
    String? hotspotPassword,
    bool clearHotspot = false,
    bool? isProgrammaticHotspotActive,
    bool? cleanWebcamMode,
    bool? hasActiveVpn,
    Uint8List? lastCapturedThumb,
    String? statusMessage,
    bool clearStatus = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return HostSessionState(
      isInitializing: isInitializing ?? this.isInitializing,
      screenInfo: screenInfo ?? this.screenInfo,
      localIps: localIps ?? this.localIps,
      serverPort: serverPort ?? this.serverPort,
      sessionToken: sessionToken ?? this.sessionToken,
      connectedViewers: connectedViewers ?? this.connectedViewers,
      installedApps: installedApps ?? this.installedApps,
      whitelistedPackages: whitelistedPackages ?? this.whitelistedPackages,
      syncedPhotoCount: syncedPhotoCount ?? this.syncedPhotoCount,
      hotspotSsid: clearHotspot ? null : (hotspotSsid ?? this.hotspotSsid),
      hotspotPassword:
          clearHotspot ? null : (hotspotPassword ?? this.hotspotPassword),
      isProgrammaticHotspotActive:
          isProgrammaticHotspotActive ?? this.isProgrammaticHotspotActive,
      cleanWebcamMode: cleanWebcamMode ?? this.cleanWebcamMode,
      hasActiveVpn: hasActiveVpn ?? this.hasActiveVpn,
      lastCapturedThumb: lastCapturedThumb ?? this.lastCapturedThumb,
      statusMessage: clearStatus ? null : (statusMessage ?? this.statusMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final NotifierProvider<HostSessionController, HostSessionState>
    hostSessionProvider =
    NotifierProvider.autoDispose<HostSessionController, HostSessionState>(
  HostSessionController.new,
);

class HostSessionController extends Notifier<HostSessionState> {
  final HostLocalServer _server = HostLocalServer();
  final FrameEncoderIsolate _thumbnailEncoder = FrameEncoderIsolate();
  final MdnsDiscoveryService _mdns = MdnsDiscoveryService();
  final HotspotBridge _hotspot = HotspotBridge();
  final ScreenCastBridge _castBridge = ScreenCastBridge();
  final Uuid _uuid = const Uuid();

  bool _disposed = false;
  StreamSubscription<ProtocolMessage>? _wsControlSub;
  StreamSubscription<int>? _viewerCountSub;
  StreamSubscription<Uint8List>? _frameSub;
  StreamSubscription<Map<String, dynamic>>? _castEventsSub;
  Timer? _countdownTimer;

  @override
  HostSessionState build() {
    _disposed = false;
    ref.onDispose(_cleanup);
    Future<void>.microtask(_initializeHost);
    return HostSessionState.initial();
  }

  Future<void> _initializeHost() async {
    try {
      await _thumbnailEncoder.start();

      final HostNativePermissions perms =
          await _castBridge.getPermissionsStatus();
      final List<InstalledAppItem> apps = await _castBridge.listInstalledApps();

      // Auto-whitelist all detected camera & photography apps out of the box!
      final Set<String> defaultCameraWhitelist = apps
          .where((InstalledAppItem a) => a.isCameraApp)
          .map((InstalledAppItem a) => a.packageName)
          .toSet();

      await _castBridge.updateWhitelist(
        enabled: true,
        packages: defaultCameraWhitelist,
      );

      final String hostLabel = perms.deviceModel.isNotEmpty
          ? perms.deviceModel
          : 'Android 原相机主机';
      final String token = _uuid.v4().substring(0, 8);

      final int boundPort = await _server.start(
        sessionToken: token,
        hostName: hostLabel,
      );
      final List<String> ips = await NetworkUtils.listLocalIpv4Addresses();
      final bool vpnActive = await NetworkUtils.hasActiveVpnInterface();

      _wsControlSub = _server.incomingMessages.listen(_handleViewerCommand);
      _viewerCountSub = _server.clientCountStream.listen((int count) {
        if (_disposed) return;
        state = state.copyWith(connectedViewers: count);
        unawaited(_castBridge.setViewerCount(count));
        if (count > 0) {
          _broadcastScreenInfo();
        }
      });

      _frameSub = _castBridge.encodedFrameStream.listen((Uint8List jpeg) {
        if (!_disposed && _server.hasStreamSubscribers) {
          _server.broadcastVideoFrame(jpeg);
        }
      });

      _castEventsSub = _castBridge.castEventsStream.listen(_handleNativeEvent);

      state = state.copyWith(
        isInitializing: false,
        localIps: ips,
        hasActiveVpn: vpnActive,
        serverPort: boundPort,
        sessionToken: token,
        installedApps: apps,
        whitelistedPackages: defaultCameraWhitelist,
        screenInfo: state.screenInfo.copyWith(
          deviceName: hostLabel,
          isCasting: perms.isCasting,
          accessibilityEnabled: perms.accessibilityEnabled,
          overlayEnabled: perms.overlayEnabled,
          gallerySyncEnabled: perms.gallerySyncEnabled,
          isPrivacyPaused: perms.isPrivacyPaused,
          whitelistEnabled: true,
        ),
        clearError: true,
      );

      await _mdns.startBroadcast(state.pairingPayload);
    } catch (e) {
      if (!_disposed) {
        state = state.copyWith(
          isInitializing: false,
          errorMessage: '主机服务初始化失败: $e',
        );
      }
    }
  }

  /// Refreshes Accessibility, Overlay, and Gallery permissions (call on app resume).
  Future<void> refreshPermissionsAndNetwork() async {
    final HostNativePermissions perms =
        await _castBridge.getPermissionsStatus();
    final List<String> ips = await NetworkUtils.listLocalIpv4Addresses();
    final bool vpnActive = await NetworkUtils.hasActiveVpnInterface();
    if (_disposed) return;

    state = state.copyWith(
      localIps: ips,
      hasActiveVpn: vpnActive,
      screenInfo: state.screenInfo.copyWith(
        isCasting: perms.isCasting,
        accessibilityEnabled: perms.accessibilityEnabled,
        overlayEnabled: perms.overlayEnabled,
        gallerySyncEnabled: perms.gallerySyncEnabled,
        isPrivacyPaused: perms.isPrivacyPaused,
      ),
    );
    await _mdns.startBroadcast(state.pairingPayload);
    _broadcastScreenInfo();
  }

  Future<void> openAccessibilitySettings() =>
      _castBridge.openAccessibilitySettings();

  Future<void> openOverlaySettings() => _castBridge.openOverlaySettings();

  Future<void> requestGalleryPermission() async {
    final bool granted =
        await _castBridge.requestGalleryAndNotificationPermissions();
    if (_disposed) return;
    state = state.copyWith(
      screenInfo: state.screenInfo.copyWith(gallerySyncEnabled: granted),
    );
    _broadcastScreenInfo();
  }

  // --- App Whitelist Privacy Shield Controls ---

  Future<void> setWhitelistEnabled(bool enabled) async {
    state = state.copyWith(
      screenInfo: state.screenInfo.copyWith(
        whitelistEnabled: enabled,
        isPrivacyPaused: enabled ? state.screenInfo.isPrivacyPaused : false,
        privacyReason: enabled ? state.screenInfo.privacyReason : '',
      ),
    );
    await _castBridge.updateWhitelist(
      enabled: enabled,
      packages: state.whitelistedPackages,
    );
    _broadcastScreenInfo();
  }

  Future<void> toggleAppInWhitelist(String packageName) async {
    final Set<String> next = Set<String>.from(state.whitelistedPackages);
    if (next.contains(packageName)) {
      next.remove(packageName);
    } else {
      next.add(packageName);
    }
    state = state.copyWith(whitelistedPackages: next);
    await _castBridge.updateWhitelist(
      enabled: state.screenInfo.whitelistEnabled,
      packages: next,
    );
  }

  Future<void> selectOnlyCameraAppsInWhitelist() async {
    final Set<String> cameras = state.installedApps
        .where((InstalledAppItem a) => a.isCameraApp)
        .map((InstalledAppItem a) => a.packageName)
        .toSet();
    state = state.copyWith(whitelistedPackages: cameras);
    await _castBridge.updateWhitelist(
      enabled: state.screenInfo.whitelistEnabled,
      packages: cameras,
    );
  }

  // --- Screen Cast & System OEM Camera Controls ---

  /// The Host chose to cast although the whitelist cannot work yet. Remembered
  /// so that a cast requested later by the Viewer behaves the same.
  bool _allowUnprotected = false;

  Future<void> startScreenCast({
    bool openCamera = true,
    bool? allowUnprotected,
  }) async {
    _allowUnprotected = allowUnprotected ?? _allowUnprotected;
    await _castBridge.updateWhitelist(
      enabled: state.screenInfo.whitelistEnabled,
      packages: state.whitelistedPackages,
    );
    await _castBridge.setStreamQuality(state.screenInfo.qualityPreset);
    await _castBridge.setViewerCount(state.connectedViewers);

    final bool started =
        await _castBridge.startScreenCast(
      openCamera: openCamera,
      allowUnprotected: _allowUnprotected,
    );
    if (_disposed) return;

    if (!started) {
      state = state.copyWith(
        statusMessage: '已取消投屏授权，可再次点击开启',
      );
      return;
    }

    state = state.copyWith(
      screenInfo: state.screenInfo.copyWith(isCasting: true),
      statusMessage: openCamera ? '投屏已启动并切换至系统原相机' : '投屏已启动',
      clearError: true,
    );
    _broadcastScreenInfo();
  }

  Future<void> stopScreenCast() async {
    await _castBridge.stopScreenCast();
    if (_disposed) return;
    state = state.copyWith(
      screenInfo: state.screenInfo.copyWith(
        isCasting: false,
        isPrivacyPaused: false,
        privacyReason: '',
      ),
      statusMessage: '已停止屏幕投屏',
    );
    _broadcastScreenInfo();
  }

  Future<void> openSystemCamera() async {
    _reportCameraLaunch(await _castBridge.openSystemCamera());
  }

  /// Tells both phones when the camera did not open, instead of failing silently.
  void _reportCameraLaunch(CameraLaunchStatus status) {
    if (_disposed) return;
    switch (status) {
      case CameraLaunchStatus.opened:
        state = state.copyWith(clearError: true);
        _server.broadcastControl(
          ProtocolMessage.hostNotice('主机已打开原相机'),
        );
      case CameraLaunchStatus.unconfirmed:
        _server.broadcastControl(
          ProtocolMessage.hostNotice('已请求打开相机，若主机没反应请手动打开'),
        );
      case CameraLaunchStatus.blocked:
        state = state.copyWith(
          errorMessage: '系统拦截了自动打开相机。请点通知打开，并允许「悬浮窗」；'
              '小米/OPPO/vivo 还需在应用权限里允许「后台弹出界面」。',
        );
        _server.broadcastControl(
          ProtocolMessage.hostNotice('主机系统拦截了打开相机，请在主机上点通知打开'),
        );
      case CameraLaunchStatus.noCamera:
        state = state.copyWith(errorMessage: '没有找到可打开的相机应用，请手动打开相机');
        _server.broadcastControl(
          ProtocolMessage.hostNotice('主机没有找到相机应用，请手动打开'),
        );
    }
  }

  /// Viewer pressed "open camera". Without an active cast the camera alone would
  /// still leave the Viewer blank, so ask for the screen-cast consent first.
  Future<void> _handleOpenCameraRequest() async {
    if (state.screenInfo.isCasting) {
      await openSystemCamera();
      return;
    }
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      _server.broadcastControl(
        ProtocolMessage.hostNotice('主机尚未开启投屏，请在主机打开 CamLink 并点「开启投屏」'),
      );
      return;
    }
    _server.broadcastControl(
      ProtocolMessage.hostNotice('请在主机上允许投屏授权'),
    );
    await startScreenCast();
    if (!_disposed && !state.screenInfo.isCasting) {
      _server.broadcastControl(ProtocolMessage.hostNotice('主机未允许投屏授权'));
    }
  }

  Future<void> setQualityPreset(StreamQualityPreset preset) async {
    state = state.copyWith(
      screenInfo: state.screenInfo.copyWith(qualityPreset: preset),
    );
    await _castBridge.setStreamQuality(preset);
    _broadcastScreenInfo();
  }

  Future<void> setCleanWebcamMode(bool enabled) async {
    state = state.copyWith(cleanWebcamMode: enabled);
    await _castBridge.setCleanWebcamMode(enabled);
    if (enabled) {
      await setQualityPreset(StreamQualityPreset.sharp1080p);
    }
  }

  // --- Outdoor Zero-Data LocalOnlyHotspot ---

  Future<void> enableAndroidLocalHotspot() async {
    try {
      final Set<String> beforeIps =
          (await NetworkUtils.listLocalIpv4Addresses()).toSet();
      final LocalHotspotInfo info = await _hotspot.startLocalOnlyHotspot();

      // Android 11+ LocalOnlyHotspot assigns a randomized private subnet
      // (e.g. 192.168.187.1) asynchronously; poll up to 2.5s until the new
      // SoftAP IPv4 address appears and place it first in the QR code!
      List<String> latestIps = const <String>[];
      String? newHotspotIp;
      for (int attempt = 0; attempt < 10; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        latestIps = await NetworkUtils.listLocalIpv4Addresses();
        for (final String ip in latestIps) {
          if (!beforeIps.contains(ip)) {
            newHotspotIp = ip;
            break;
          }
        }
        if (newHotspotIp != null) {
          break;
        }
      }

      final List<String> orderedIps = <String>[
        ?newHotspotIp,
        ...latestIps.where((String ip) => ip != newHotspotIp),
        if (latestIps.isEmpty && newHotspotIp == null) '192.168.43.1',
      ];

      state = state.copyWith(
        hotspotSsid: info.ssid,
        hotspotPassword: info.password,
        isProgrammaticHotspotActive: true,
        localIps: orderedIps,
        clearError: true,
      );
      await _mdns.startBroadcast(state.pairingPayload);
    } catch (e) {
      state = state.copyWith(errorMessage: '$e');
    }
  }

  Future<void> disableAndroidLocalHotspot() async {
    await _hotspot.stopLocalOnlyHotspot();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final List<String> ips = await NetworkUtils.listLocalIpv4Addresses();
    state = state.copyWith(
      clearHotspot: true,
      isProgrammaticHotspotActive: false,
      localIps: ips,
    );
  }

  // --- Native Events (Cast Lifecycle, Privacy Shield & OEM Gallery Photo Sync) ---

  Future<void> _handleNativeEvent(Map<String, dynamic> event) async {
    if (_disposed) return;
    final String kind = (event['event'] as String?) ?? '';

    switch (kind) {
      case 'cast_started':
        final int w = (event['screenWidth'] as num?)?.toInt() ?? 1080;
        final int h = (event['screenHeight'] as num?)?.toInt() ?? 2400;
        state = state.copyWith(
          screenInfo: state.screenInfo.copyWith(
            isCasting: true,
            screenWidth: w,
            screenHeight: h,
          ),
        );
        _broadcastScreenInfo();

      case 'cast_resized':
        state = state.copyWith(
          screenInfo: state.screenInfo.copyWith(
            screenWidth: (event['screenWidth'] as num?)?.toInt(),
            screenHeight: (event['screenHeight'] as num?)?.toInt(),
          ),
        );
        _broadcastScreenInfo();

      case 'accessibility_changed':
        if (event['enabled'] == true) _allowUnprotected = false;
        state = state.copyWith(
          screenInfo: state.screenInfo.copyWith(
            accessibilityEnabled: event['enabled'] as bool?,
          ),
        );
        _broadcastScreenInfo();

      case 'camera_launch':
        _reportCameraLaunch(
          CameraLaunchStatus.parse(event['status'] as String?),
        );

      case 'cast_failed':
        state = state.copyWith(
          screenInfo: state.screenInfo.copyWith(isCasting: false),
          errorMessage: '投屏启动失败：${event['reason'] ?? '未知原因'}，请重试',
        );
        _broadcastScreenInfo();
        _server.broadcastControl(ProtocolMessage.hostNotice('主机投屏启动失败，请重试'));

      case 'cast_stopped':
        _server.clearLastFrame();
        state = state.copyWith(
          screenInfo: state.screenInfo.copyWith(
            isCasting: false,
            isPrivacyPaused: false,
            privacyReason: '',
          ),
        );
        _broadcastScreenInfo();

      case 'privacy_changed':
        final bool paused = (event['isPrivacyPaused'] as bool?) ?? false;
        final String reason = (event['privacyReason'] as String?) ?? '';
        if (paused) _server.clearLastFrame();
        state = state.copyWith(
          screenInfo: state.screenInfo.copyWith(
            isPrivacyPaused: paused,
            privacyReason: reason,
          ),
        );
        _broadcastScreenInfo();

      case 'new_photo':
        final String? filePath = event['filePath'] as String?;
        if (filePath != null && filePath.isNotEmpty) {
          await _registerNewOemPhoto(
            filePath: filePath,
            fallbackWidth: (event['width'] as num?)?.toInt() ?? 0,
            fallbackHeight: (event['height'] as num?)?.toInt() ?? 0,
            fileSizeBytes: (event['fileSizeBytes'] as num?)?.toInt() ?? 0,
          );
        }
    }
  }

  Future<void> _registerNewOemPhoto({
    required String filePath,
    required int fallbackWidth,
    required int fallbackHeight,
    required int fileSizeBytes,
  }) async {
    try {
      final File f = File(filePath);
      if (!await f.exists()) return;

      final ThumbnailResult? thumb =
          await _thumbnailEncoder.generatePhotoThumbnail(filePath);
      if (_disposed) return;

      final Uint8List thumbBytes =
          thumb?.jpegBytes ?? await f.readAsBytes();
      final String mediaId = _uuid.v4().substring(0, 10);

      final CapturedMediaItem item = CapturedMediaItem(
        id: mediaId,
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        thumbPath: '/media/thumb/$mediaId',
        fullPath: '/media/full/$mediaId',
        isVideo: false,
        width: (thumb?.width ?? 0) > 0 ? thumb!.width : fallbackWidth,
        height: (thumb?.height ?? 0) > 0 ? thumb!.height : fallbackHeight,
        fileSizeBytes: fileSizeBytes > 0 ? fileSizeBytes : await f.length(),
      );

      _server.registerCapturedMedia(
        RegisteredMediaFile(
          item: item,
          fullFilePath: filePath,
          thumbnailBytes: thumbBytes,
        ),
      );

      state = state.copyWith(
        syncedPhotoCount: state.syncedPhotoCount + 1,
        lastCapturedThumb: thumbBytes,
      );
    } catch (_) {}
  }

  // --- Incoming Viewer Remote Control Commands ---

  Future<void> _handleViewerCommand(ProtocolMessage msg) async {
    if (_disposed) return;

    switch (msg.type) {
      case ProtocolMessage.typeHello:
        _broadcastScreenInfo();

      case ProtocolMessage.typeTouch:
        await _castBridge.injectTouch(
          msg.payload['events'] as List<dynamic>? ?? const <dynamic>[],
        );

      case ProtocolMessage.typeGlobalAction:
        final bool done = await _castBridge
            .performGlobalAction(msg.payload['action']?.toString() ?? '');
        if (!done && !_disposed) {
          _server.broadcastControl(
            ProtocolMessage.hostNotice('主机当前不允许这个操作'),
          );
        }

      case ProtocolMessage.typeRemoteTap:
        final double x = (msg.payload['x'] as num?)?.toDouble() ?? 0.5;
        final double y = (msg.payload['y'] as num?)?.toDouble() ?? 0.5;
        await _castBridge.injectRemoteTap(x, y);

      case ProtocolMessage.typeRemoteSwipe:
        final double x1 = (msg.payload['x1'] as num?)?.toDouble() ?? 0.5;
        final double y1 = (msg.payload['y1'] as num?)?.toDouble() ?? 0.5;
        final double x2 = (msg.payload['x2'] as num?)?.toDouble() ?? 0.5;
        final double y2 = (msg.payload['y2'] as num?)?.toDouble() ?? 0.5;
        final int durationMs =
            (msg.payload['durationMs'] as num?)?.toInt() ?? 260;
        await _castBridge.injectRemoteSwipe(
          x1: x1,
          y1: y1,
          x2: x2,
          y2: y2,
          durationMs: durationMs,
        );

      case ProtocolMessage.typeRemoteShutter:
        final double x = (msg.payload['x'] as num?)?.toDouble() ?? 0.5;
        final double y = (msg.payload['y'] as num?)?.toDouble() ?? 0.87;
        final int delaySec = (msg.payload['delaySec'] as num?)?.toInt() ?? 0;
        await _triggerRemoteShutterWithCountdown(x, y, delaySec);

      case ProtocolMessage.typeOpenCamera:
        await _handleOpenCameraRequest();

      case ProtocolMessage.typeSetStreamQuality:
        final StreamQualityPreset preset = StreamQualityPreset.values
            .firstWhere(
              (StreamQualityPreset p) => p.name == msg.payload['preset'],
              orElse: () => StreamQualityPreset.balanced720p,
            );
        await setQualityPreset(preset);

      case ProtocolMessage.typeOverlaySync:
        final bool showGrid = (msg.payload['showGrid'] as bool?) ?? false;
        final List<OverlayStroke> strokes =
            (msg.payload['strokes'] as List<dynamic>? ?? <dynamic>[])
                .map(
                  (dynamic e) =>
                      OverlayStroke.fromJson(e as Map<String, dynamic>),
                )
                .toList();
        await _castBridge.updateOverlayStrokes(
          showGrid: showGrid,
          strokes: strokes,
        );

      case ProtocolMessage.typeDirectionNudge:
        final DirectionNudge? nudge = DirectionNudge.values
            .where((DirectionNudge n) => n.name == msg.payload['nudge'])
            .firstOrNull;
        if (nudge != null) {
          await _castBridge.showOverlayNudge(nudge.label);
        }
    }
  }

  Future<void> _triggerRemoteShutterWithCountdown(
    double normX,
    double normY,
    int delaySec,
  ) async {
    _countdownTimer?.cancel();
    if (delaySec <= 0) {
      await _castBridge.injectRemoteTap(normX, normY);
      return;
    }

    int remaining = delaySec;
    await _castBridge.updateOverlayCountdown(remaining);
    _server.broadcastControl(ProtocolMessage.countdownTick(remaining));

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (Timer t) {
      if (_disposed) {
        t.cancel();
        return;
      }
      remaining -= 1;
      unawaited(_castBridge.updateOverlayCountdown(remaining));
      _server.broadcastControl(ProtocolMessage.countdownTick(remaining));

      if (remaining <= 0) {
        t.cancel();
        unawaited(_castBridge.injectRemoteTap(normX, normY));
      }
    });
  }

  void _broadcastScreenInfo() {
    _server.broadcastControl(ProtocolMessage.hostScreenInfo(state.screenInfo));
  }

  void _cleanup() {
    _disposed = true;
    _countdownTimer?.cancel();
    _wsControlSub?.cancel();
    _viewerCountSub?.cancel();
    _frameSub?.cancel();
    _castEventsSub?.cancel();
    unawaited(_castBridge.stopScreenCast());
    unawaited(_hotspot.stopLocalOnlyHotspot());
    unawaited(_mdns.dispose());
    unawaited(_server.dispose());
    unawaited(_thumbnailEncoder.dispose());
  }
}
