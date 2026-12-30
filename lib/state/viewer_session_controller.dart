import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:uuid/uuid.dart';

import '../models/host_screen_info.dart';
import '../models/pairing_payload.dart';
import '../models/protocol_message.dart';
import '../services/hotspot_bridge.dart';
import '../services/mdns_discovery_service.dart';
import '../services/remote_touch_sender.dart';
import '../services/viewer_client_service.dart';

enum ViewerInteractionMode {
  /// Default: tap or swipe anywhere on the mirrored screen to operate the
  /// Host's native OEM Camera app directly!
  remoteTouch,

  /// Tap once on the Host's OEM shutter button in the mirrored view to lock
  /// the exact coordinate used by the big bottom Remote Shutter & Countdown button.
  pinShutter,

  /// Drag a green pose target box projected onto the Host's floating overlay.
  poseBox,

  /// Draw yellow guide arrows projected onto the Host's floating overlay.
  freehand,
}

class SyncedMediaEntry {
  const SyncedMediaEntry({
    required this.item,
    this.thumbnailBytes,
    this.isSavingOriginal = false,
    this.isSavedToGallery = false,
  });

  final CapturedMediaItem item;
  final Uint8List? thumbnailBytes;
  final bool isSavingOriginal;
  final bool isSavedToGallery;

  SyncedMediaEntry copyWith({
    Uint8List? thumbnailBytes,
    bool? isSavingOriginal,
    bool? isSavedToGallery,
  }) {
    return SyncedMediaEntry(
      item: item,
      thumbnailBytes: thumbnailBytes ?? this.thumbnailBytes,
      isSavingOriginal: isSavingOriginal ?? this.isSavingOriginal,
      isSavedToGallery: isSavedToGallery ?? this.isSavedToGallery,
    );
  }
}

class ViewerSessionState {
  const ViewerSessionState({
    required this.phase,
    required this.discoveredHosts,
    required this.hostScreenInfo,
    required this.showGrid,
    required this.interactionMode,
    required this.strokes,
    required this.shutterPoint,
    required this.selectedDelaySec,
    required this.countdownRemaining,
    required this.autoSaveOriginals,
    required this.syncedMedia,
    this.connectedIp,
    this.pendingPayload,
    this.lastTapFeedbackPoint,
    this.statusBanner,
    this.errorMessage,
  });

  factory ViewerSessionState.initial() {
    return ViewerSessionState(
      phase: ViewerConnectionPhase.disconnected,
      discoveredHosts: const <PairingPayload>[],
      hostScreenInfo: HostScreenInfo.initial(),
      showGrid: false,
      interactionMode: ViewerInteractionMode.remoteTouch,
      strokes: const <OverlayStroke>[],
      // Default Android OEM shutter position (bottom center)
      shutterPoint: const Offset(0.50, 0.87),
      selectedDelaySec: 0,
      countdownRemaining: 0,
      autoSaveOriginals: false,
      syncedMedia: const <SyncedMediaEntry>[],
    );
  }

  final ViewerConnectionPhase phase;
  final List<PairingPayload> discoveredHosts;
  final HostScreenInfo hostScreenInfo;
  final bool showGrid;
  final ViewerInteractionMode interactionMode;
  final List<OverlayStroke> strokes;
  final Offset shutterPoint;
  final int selectedDelaySec;
  final int countdownRemaining;
  final bool autoSaveOriginals;
  final List<SyncedMediaEntry> syncedMedia;

  final String? connectedIp;
  final PairingPayload? pendingPayload;
  final Offset? lastTapFeedbackPoint;
  final String? statusBanner;
  final String? errorMessage;

  bool get isConnected => phase == ViewerConnectionPhase.connected;

  /// Connected AND the Host is really casting (being connected is not enough).
  bool get isReceivingCast => isConnected && hostScreenInfo.isCasting;

  /// Fingers on the mirrored picture go straight to the Host's screen.
  bool get canControlHost =>
      isReceivingCast &&
      !hostScreenInfo.isPrivacyPaused &&
      hostScreenInfo.accessibilityEnabled;

  ViewerSessionState copyWith({
    ViewerConnectionPhase? phase,
    List<PairingPayload>? discoveredHosts,
    HostScreenInfo? hostScreenInfo,
    bool? showGrid,
    ViewerInteractionMode? interactionMode,
    List<OverlayStroke>? strokes,
    Offset? shutterPoint,
    int? selectedDelaySec,
    int? countdownRemaining,
    bool? autoSaveOriginals,
    List<SyncedMediaEntry>? syncedMedia,
    String? connectedIp,
    PairingPayload? pendingPayload,
    Offset? lastTapFeedbackPoint,
    bool clearTapFeedback = false,
    String? statusBanner,
    bool clearBanner = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ViewerSessionState(
      phase: phase ?? this.phase,
      discoveredHosts: discoveredHosts ?? this.discoveredHosts,
      hostScreenInfo: hostScreenInfo ?? this.hostScreenInfo,
      showGrid: showGrid ?? this.showGrid,
      interactionMode: interactionMode ?? this.interactionMode,
      strokes: strokes ?? this.strokes,
      shutterPoint: shutterPoint ?? this.shutterPoint,
      selectedDelaySec: selectedDelaySec ?? this.selectedDelaySec,
      countdownRemaining: countdownRemaining ?? this.countdownRemaining,
      autoSaveOriginals: autoSaveOriginals ?? this.autoSaveOriginals,
      syncedMedia: syncedMedia ?? this.syncedMedia,
      connectedIp: connectedIp ?? this.connectedIp,
      pendingPayload: pendingPayload ?? this.pendingPayload,
      lastTapFeedbackPoint: clearTapFeedback
          ? null
          : (lastTapFeedbackPoint ?? this.lastTapFeedbackPoint),
      statusBanner: clearBanner ? null : (statusBanner ?? this.statusBanner),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final NotifierProvider<ViewerSessionController, ViewerSessionState>
    viewerSessionProvider =
    NotifierProvider.autoDispose<ViewerSessionController, ViewerSessionState>(
  ViewerSessionController.new,
);

class ViewerSessionController extends Notifier<ViewerSessionState> {
  final ViewerClientService clientService = ViewerClientService();
  late final RemoteTouchSender _touch = RemoteTouchSender(clientService.send);
  final MdnsDiscoveryService _mdns = MdnsDiscoveryService();
  final HotspotBridge _hotspot = HotspotBridge();
  final Uuid _uuid = const Uuid();

  bool _disposed = false;
  StreamSubscription<List<PairingPayload>>? _mdnsSub;
  StreamSubscription<ProtocolMessage>? _wsMsgSub;
  StreamSubscription<ViewerConnectionPhase>? _phaseSub;
  Timer? _tapClearTimer;
  Timer? _bannerClearTimer;
  DateTime _lastOverlaySyncSent = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  ViewerSessionState build() {
    _disposed = false;
    ref.onDispose(_cleanup);
    Future<void>.microtask(_initializeDiscoveryAndListeners);
    return ViewerSessionState.initial();
  }

  Future<void> _initializeDiscoveryAndListeners() async {
    _mdnsSub = _mdns.discoveredHostsStream.listen((List<PairingPayload> hosts) {
      if (!_disposed) {
        state = state.copyWith(discoveredHosts: hosts);
      }
    });

    _phaseSub = clientService.phaseStream.listen((ViewerConnectionPhase phase) {
      if (!_disposed) {
        if (phase != ViewerConnectionPhase.connected) _touch.releaseAll();
        state = state.copyWith(
          phase: phase,
          countdownRemaining:
              phase == ViewerConnectionPhase.connected ? null : 0,
        );
      }
    });

    _wsMsgSub = clientService.incomingMessages.listen(_handleHostMessage);
    await _mdns.startDiscovery();
  }

  Future<void> refreshNearbyDiscovery() async {
    await _mdns.startDiscovery();
  }

  Future<bool> connectWithPayload(
    PairingPayload payload, {
    bool skipHotspotJoin = false,
  }) async {
    state = state.copyWith(
      pendingPayload: payload,
      clearError: true,
      phase: payload.hasHotspotCredentials && !skipHotspotJoin
          ? ViewerConnectionPhase.joiningHotspot
          : ViewerConnectionPhase.probingHost,
    );

    PairingPayload effectivePayload = payload;

    if (payload.hasHotspotCredentials && !skipHotspotJoin) {
      final HotspotJoinResult joinRes = await _hotspot.joinHotspot(
        ssid: payload.hotspotSsid!,
        password: payload.hotspotPassword ?? '',
      );
      if (joinRes.joined) {
        if (joinRes.gatewayIp != null &&
            joinRes.gatewayIp!.isNotEmpty &&
            !payload.ips.contains(joinRes.gatewayIp)) {
          effectivePayload = PairingPayload(
            hostName: payload.hostName,
            platform: payload.platform,
            ips: <String>[joinRes.gatewayIp!, ...payload.ips],
            port: payload.port,
            token: payload.token,
            hotspotSsid: payload.hotspotSsid,
            hotspotPassword: payload.hotspotPassword,
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 600));
      } else if (joinRes.copiedPasswordFallback) {
        try {
          final String ip = await clientService.connect(effectivePayload);
          state = state.copyWith(
            phase: ViewerConnectionPhase.connected,
            connectedIp: ip,
            clearError: true,
          );
          return true;
        } catch (_) {
          state = state.copyWith(
            phase: ViewerConnectionPhase.error,
            errorMessage: joinRes.message,
          );
          return false;
        }
      }
    }

    try {
      final String reachableIp = await clientService.connect(effectivePayload);
      state = state.copyWith(
        phase: ViewerConnectionPhase.connected,
        connectedIp: reachableIp,
        clearError: true,
      );
      HapticFeedback.mediumImpact();
      return true;
    } catch (e) {
      state = state.copyWith(
        phase: ViewerConnectionPhase.error,
        errorMessage: '$e',
      );
      return false;
    }
  }

  /// Manual retry once automatic reconnecting has given up.
  Future<void> retryConnection() async {
    final PairingPayload? payload = state.pendingPayload;
    if (payload != null) await connectWithPayload(payload);
  }

  Future<bool> connectManualIp({
    required String ip,
    int port = 8765,
    String token = '',
  }) async {
    final PairingPayload manual = PairingPayload(
      hostName: ip.trim(),
      platform: 'Android',
      ips: <String>[ip.trim()],
      port: port,
      token: token.trim(),
    );
    return connectWithPayload(manual, skipHotspotJoin: true);
  }

  Future<void> _handleHostMessage(ProtocolMessage msg) async {
    if (_disposed) return;

    switch (msg.type) {
      case ProtocolMessage.typeHostScreenInfo:
        final HostScreenInfo info = HostScreenInfo.fromJson(msg.payload);
        state = state.copyWith(hostScreenInfo: info);
        if (!state.canControlHost) _touch.releaseAll();
        if (!info.isCasting) {
          clientService.clearLiveFrame();
        }

      case ProtocolMessage.typeHostNotice:
        final String text = (msg.payload['text'] as String?) ?? '';
        if (text.isNotEmpty) _showBriefBanner(text);

      case ProtocolMessage.typeCountdownTick:
        final int rem = (msg.payload['remainingSec'] as num?)?.toInt() ?? 0;
        if (rem > 0) {
          HapticFeedback.selectionClick();
        } else {
          HapticFeedback.heavyImpact();
        }
        state = state.copyWith(countdownRemaining: rem);

      case ProtocolMessage.typeMediaReady:
        final CapturedMediaItem item = CapturedMediaItem.fromJson(msg.payload);
        await _onNewMediaCaptured(item);
    }
  }

  Future<void> _onNewMediaCaptured(CapturedMediaItem item) async {
    final Uint8List? thumbBytes =
        item.isVideo ? null : await clientService.fetchThumbnailBytes(item);
    if (_disposed) return;

    final SyncedMediaEntry newEntry = SyncedMediaEntry(
      item: item,
      thumbnailBytes: thumbBytes,
    );
    state = state.copyWith(
      syncedMedia: <SyncedMediaEntry>[newEntry, ...state.syncedMedia],
    );
    _showBriefBanner('📸 主机原相机已出片，点击左下角可放大检查');

    if (state.autoSaveOriginals) {
      await saveOriginalToViewerGallery(item.id);
    }
  }

  Future<void> saveOriginalToViewerGallery(String mediaId) async {
    final int idx = state.syncedMedia
        .indexWhere((SyncedMediaEntry e) => e.item.id == mediaId);
    if (idx < 0) return;
    final SyncedMediaEntry target = state.syncedMedia[idx];
    if (target.isSavingOriginal || target.isSavedToGallery) return;

    _updateMediaEntry(mediaId, target.copyWith(isSavingOriginal: true));
    try {
      final File tempFile =
          await clientService.downloadFullOriginalToTempFile(target.item);
      if (target.item.isVideo) {
        await Gal.putVideo(tempFile.path, album: 'CamLink');
      } else {
        await Gal.putImage(tempFile.path, album: 'CamLink');
      }
      if (!_disposed) {
        _updateMediaEntry(
          mediaId,
          target.copyWith(isSavingOriginal: false, isSavedToGallery: true),
        );
        HapticFeedback.mediumImpact();
        _showBriefBanner('✅ 无损原片已保存至本机相册');
      }
    } catch (e) {
      if (!_disposed) {
        _updateMediaEntry(mediaId, target.copyWith(isSavingOriginal: false));
        _showBriefBanner('保存原片失败: $e');
      }
    }
  }

  void _updateMediaEntry(String mediaId, SyncedMediaEntry updated) {
    state = state.copyWith(
      syncedMedia: <SyncedMediaEntry>[
        for (final SyncedMediaEntry e in state.syncedMedia)
          if (e.item.id == mediaId) updated else e,
      ],
    );
  }

  // --- Remote OEM Screen Touch & Shutter Controls ---

  void setInteractionMode(ViewerInteractionMode mode) {
    HapticFeedback.selectionClick();
    _touch.releaseAll();
    state = state.copyWith(interactionMode: mode);
    if (mode == ViewerInteractionMode.pinShutter) {
      _showBriefBanner('🎯 请点击画面中主机原相机的「快门按钮」完成定位');
    }
  }

  void handleScreenTap(Offset normalizedPt) {
    final Offset clamped = Offset(
      normalizedPt.dx.clamp(0.01, 0.99),
      normalizedPt.dy.clamp(0.01, 0.99),
    );

    if (state.interactionMode == ViewerInteractionMode.pinShutter) {
      HapticFeedback.mediumImpact();
      state = state.copyWith(
        shutterPoint: clamped,
        interactionMode: ViewerInteractionMode.remoteTouch,
      );
      _showBriefBanner('✅ 已锁定主机原相机快门位置，下方大按钮可一键遥控拍照');
      return;
    }

    if (!state.isReceivingCast) return;

    if (state.hostScreenInfo.isPrivacyPaused) {
      _showBriefBanner('🔒 主机处于非白名单隐私保护中，远程触控已自动锁定');
      return;
    }

    if (!state.hostScreenInfo.accessibilityEnabled) {
      _showBriefBanner('💡 请在主机开启「无障碍遥控权限」后，这里就能直接操控主机屏幕');
      return;
    }

  }

  // --- Live remote touch ---

  void touchDown(int pointer, Offset point) {
    if (!state.canControlHost) return;
    if (!_touch.hasActiveFingers) HapticFeedback.selectionClick();
    _touch.down(pointer, point);
    state = state.copyWith(lastTapFeedbackPoint: point);
    _tapClearTimer?.cancel();
    _tapClearTimer = Timer(const Duration(milliseconds: 900), () {
      if (!_disposed) {
        state = state.copyWith(clearTapFeedback: true);
      }
    });
  }

  void touchMove(int pointer, Offset point) => _touch.move(pointer, point);

  void touchUp(int pointer, [Offset? point]) => _touch.up(pointer, point);

  /// [action] is `back`, `home` or `recents`.
  void sendGlobalAction(String action) {
    if (!state.isReceivingCast) return;
    if (!state.hostScreenInfo.accessibilityEnabled) {
      _showBriefBanner('💡 请在主机开启「无障碍遥控权限」后再操作');
      return;
    }
    HapticFeedback.selectionClick();
    clientService.send(ProtocolMessage.globalAction(action));
  }

  void setShutterDelay(int seconds) {
    state = state.copyWith(selectedDelaySec: seconds);
  }

  void triggerPinnedShutter() {
    if (!state.isReceivingCast) {
      _showBriefBanner('主机还没有开始投屏，暂时不能遥控快门');
      return;
    }
    if (state.hostScreenInfo.isPrivacyPaused) {
      _showBriefBanner('🔒 主机已切出白名单应用，请主机切回相机后再拍');
      return;
    }
    if (!state.hostScreenInfo.accessibilityEnabled) {
      _showBriefBanner('💡 请先在主机开启「无障碍遥控权限」以启用远程快门');
      return;
    }
    HapticFeedback.mediumImpact();
    clientService.send(
      ProtocolMessage.remoteShutter(
        normX: state.shutterPoint.dx,
        normY: state.shutterPoint.dy,
        delaySec: state.selectedDelaySec,
      ),
    );
  }

  void requestOpenHostCamera() {
    HapticFeedback.lightImpact();
    clientService.send(ProtocolMessage.openCamera());
    _showBriefBanner('已发送请求，等待主机响应');
  }

  void cycleStreamQuality() {
    final List<StreamQualityPreset> values = StreamQualityPreset.values;
    final int nextIdx =
        (values.indexOf(state.hostScreenInfo.qualityPreset) + 1) %
            values.length;
    final StreamQualityPreset next = values[nextIdx];
    state = state.copyWith(
      hostScreenInfo: state.hostScreenInfo.copyWith(qualityPreset: next),
    );
    clientService.send(ProtocolMessage.setStreamQuality(next));
    _showBriefBanner('画质已切换至：${next.label}');
  }

  void toggleAutoSaveOriginals() {
    final bool next = !state.autoSaveOriginals;
    state = state.copyWith(autoSaveOriginals: next);
    _showBriefBanner(next ? '已开启：拍完自动保存无损原片到副机' : '已关闭自动保存原片（可手动挑选保存）');
  }

  // --- Floating Composition Overlay Sync ---

  void toggleGrid() {
    final bool next = !state.showGrid;
    state = state.copyWith(showGrid: next);
    _syncOverlayToHost(force: true);
  }

  void startDrawingStroke(Offset normalizedPoint) {
    final bool isBox = state.interactionMode == ViewerInteractionMode.poseBox;
    final OverlayStroke newStroke = OverlayStroke(
      id: _uuid.v4().substring(0, 6),
      points: isBox
          ? <Offset>[normalizedPoint, normalizedPoint]
          : <Offset>[normalizedPoint],
      colorValue: isBox ? 0xFF30D158 : 0xFFFFD60A,
      isRectBox: isBox,
      label: isBox ? '理想人物站位框' : null,
    );
    state = state.copyWith(
      strokes: <OverlayStroke>[...state.strokes, newStroke],
    );
    _syncOverlayToHost(force: true);
  }

  void updateDrawingStroke(Offset normalizedPoint) {
    if (state.strokes.isEmpty) return;
    final OverlayStroke current = state.strokes.last;
    final List<Offset> updatedPts = current.isRectBox
        ? <Offset>[current.points.first, normalizedPoint]
        : <Offset>[...current.points, normalizedPoint];

    final OverlayStroke updatedStroke = OverlayStroke(
      id: current.id,
      points: updatedPts,
      colorValue: current.colorValue,
      isRectBox: current.isRectBox,
      label: current.label,
    );

    final List<OverlayStroke> nextList =
        List<OverlayStroke>.from(state.strokes);
    nextList[nextList.length - 1] = updatedStroke;
    state = state.copyWith(strokes: nextList);
    _syncOverlayToHost(force: false);
  }

  void finishDrawingStroke() {
    _syncOverlayToHost(force: true);
  }

  void undoLastStroke() {
    if (state.strokes.isEmpty) return;
    final List<OverlayStroke> next =
        state.strokes.sublist(0, state.strokes.length - 1);
    state = state.copyWith(strokes: next);
    _syncOverlayToHost(force: true);
  }

  void clearAllStrokes() {
    if (state.strokes.isEmpty) return;
    state = state.copyWith(strokes: const <OverlayStroke>[]);
    _syncOverlayToHost(force: true);
  }

  void sendDirectionNudge(DirectionNudge nudge) {
    HapticFeedback.lightImpact();
    clientService.send(ProtocolMessage.directionNudge(nudge));
    _showBriefBanner('已浮窗提示持机人：${nudge.label}');
  }

  void _syncOverlayToHost({required bool force}) {
    final DateTime now = DateTime.now();
    if (!force &&
        now.difference(_lastOverlaySyncSent).inMilliseconds < 45) {
      return;
    }
    _lastOverlaySyncSent = now;
    clientService.send(
      ProtocolMessage.overlaySync(
        showGrid: state.showGrid,
        strokes: state.strokes,
      ),
    );
  }

  void _showBriefBanner(String text) {
    state = state.copyWith(statusBanner: text);
    _bannerClearTimer?.cancel();
    _bannerClearTimer = Timer(const Duration(seconds: 3), () {
      if (!_disposed) {
        state = state.copyWith(clearBanner: true);
      }
    });
  }

  Future<void> disconnectFromHost() async {
    await clientService.disconnect();
    await _hotspot.unbindHotspotNetwork();
    if (!_disposed) {
      state = state.copyWith(phase: ViewerConnectionPhase.disconnected);
    }
  }

  void _cleanup() {
    _disposed = true;
    _touch.dispose();
    _tapClearTimer?.cancel();
    _bannerClearTimer?.cancel();
    _mdnsSub?.cancel();
    _wsMsgSub?.cancel();
    _phaseSub?.cancel();
    unawaited(_hotspot.unbindHotspotNetwork());
    unawaited(clientService.dispose());
    unawaited(_mdns.dispose());
  }
}
