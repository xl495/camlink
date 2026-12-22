import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:uuid/uuid.dart';

import '../models/camera_capabilities.dart';
import '../models/pairing_payload.dart';
import '../models/protocol_message.dart';
import '../services/hotspot_bridge.dart';
import '../services/mdns_discovery_service.dart';
import '../services/viewer_client_service.dart';
import '../services/webrtc_peer_service.dart';

enum DrawingToolMode {
  /// Default touch mode: tap anywhere to focus/meter, pinch to zoom.
  focusAndZoom,

  /// Drag a rectangle target box ("人物站位框") projected live onto Host screen.
  poseBox,

  /// Draw freehand guide lines / arrows projected live onto Host screen.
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
    required this.hostCapabilities,
    required this.showGrid,
    required this.showSpiritLevel,
    required this.drawingMode,
    required this.strokes,
    required this.selectedDelaySec,
    required this.countdownRemaining,
    required this.hostRollDeg,
    required this.hostPitchDeg,
    required this.isHighQualityStream,
    required this.autoSaveOriginals,
    required this.isIntercomMuted,
    required this.syncedMedia,
    this.connectedIp,
    this.pendingPayload,
    this.lastFocusPoint,
    this.statusBanner,
    this.errorMessage,
  });

  factory ViewerSessionState.initial() {
    return ViewerSessionState(
      phase: ViewerConnectionPhase.disconnected,
      discoveredHosts: const <PairingPayload>[],
      hostCapabilities: CameraCapabilities.initial(),
      showGrid: true,
      showSpiritLevel: true,
      drawingMode: DrawingToolMode.focusAndZoom,
      strokes: const <OverlayStroke>[],
      selectedDelaySec: 0,
      countdownRemaining: 0,
      hostRollDeg: 0.0,
      hostPitchDeg: 0.0,
      isHighQualityStream: true,
      autoSaveOriginals: false,
      isIntercomMuted: false,
      syncedMedia: const <SyncedMediaEntry>[],
    );
  }

  final ViewerConnectionPhase phase;
  final List<PairingPayload> discoveredHosts;
  final CameraCapabilities hostCapabilities;
  final bool showGrid;
  final bool showSpiritLevel;
  final DrawingToolMode drawingMode;
  final List<OverlayStroke> strokes;
  final int selectedDelaySec;
  final int countdownRemaining;
  final double hostRollDeg;
  final double hostPitchDeg;
  final bool isHighQualityStream;
  final bool autoSaveOriginals;
  final bool isIntercomMuted;
  final List<SyncedMediaEntry> syncedMedia;

  final String? connectedIp;
  final PairingPayload? pendingPayload;
  final Offset? lastFocusPoint;
  final String? statusBanner;
  final String? errorMessage;

  bool get isConnected => phase == ViewerConnectionPhase.connected;

  ViewerSessionState copyWith({
    ViewerConnectionPhase? phase,
    List<PairingPayload>? discoveredHosts,
    CameraCapabilities? hostCapabilities,
    bool? showGrid,
    bool? showSpiritLevel,
    DrawingToolMode? drawingMode,
    List<OverlayStroke>? strokes,
    int? selectedDelaySec,
    int? countdownRemaining,
    double? hostRollDeg,
    double? hostPitchDeg,
    bool? isHighQualityStream,
    bool? autoSaveOriginals,
    bool? isIntercomMuted,
    List<SyncedMediaEntry>? syncedMedia,
    String? connectedIp,
    PairingPayload? pendingPayload,
    Offset? lastFocusPoint,
    bool clearFocusPoint = false,
    String? statusBanner,
    bool clearBanner = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ViewerSessionState(
      phase: phase ?? this.phase,
      discoveredHosts: discoveredHosts ?? this.discoveredHosts,
      hostCapabilities: hostCapabilities ?? this.hostCapabilities,
      showGrid: showGrid ?? this.showGrid,
      showSpiritLevel: showSpiritLevel ?? this.showSpiritLevel,
      drawingMode: drawingMode ?? this.drawingMode,
      strokes: strokes ?? this.strokes,
      selectedDelaySec: selectedDelaySec ?? this.selectedDelaySec,
      countdownRemaining: countdownRemaining ?? this.countdownRemaining,
      hostRollDeg: hostRollDeg ?? this.hostRollDeg,
      hostPitchDeg: hostPitchDeg ?? this.hostPitchDeg,
      isHighQualityStream: isHighQualityStream ?? this.isHighQualityStream,
      autoSaveOriginals: autoSaveOriginals ?? this.autoSaveOriginals,
      isIntercomMuted: isIntercomMuted ?? this.isIntercomMuted,
      syncedMedia: syncedMedia ?? this.syncedMedia,
      connectedIp: connectedIp ?? this.connectedIp,
      pendingPayload: pendingPayload ?? this.pendingPayload,
      lastFocusPoint:
          clearFocusPoint ? null : (lastFocusPoint ?? this.lastFocusPoint),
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
  final WebRtcPeerService webrtcService = WebRtcPeerService();
  final MdnsDiscoveryService _mdns = MdnsDiscoveryService();
  final HotspotBridge _hotspot = HotspotBridge();
  final Uuid _uuid = const Uuid();

  bool _disposed = false;
  StreamSubscription<List<PairingPayload>>? _mdnsSub;
  StreamSubscription<ProtocolMessage>? _wsMsgSub;
  StreamSubscription<ProtocolMessage>? _dcMsgSub;
  StreamSubscription<ViewerConnectionPhase>? _phaseSub;
  Timer? _focusClearTimer;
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
        state = state.copyWith(phase: phase);
      }
    });

    _wsMsgSub = clientService.incomingMessages.listen(_handleHostMessage);
    _dcMsgSub = webrtcService.dataChannelMessages.listen(_handleHostMessage);

    await _mdns.startDiscovery();
  }

  Future<void> refreshNearbyDiscovery() async {
    await _mdns.startDiscovery();
  }

  /// Connects to the Host using a scanned QR or mDNS [PairingPayload].
  /// Automatically joins the Host's outdoor Wi-Fi hotspot first if credentials
  /// are embedded in the payload!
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

    if (payload.hasHotspotCredentials && !skipHotspotJoin) {
      final HotspotJoinResult joinRes = await _hotspot.joinHotspot(
        ssid: payload.hotspotSsid!,
        password: payload.hotspotPassword ?? '',
      );
      if (joinRes.joined) {
        // Give DHCP 900ms to assign an IPv4 address on the hotspot interface.
        await Future<void>.delayed(const Duration(milliseconds: 900));
      } else if (joinRes.copiedPasswordFallback) {
        // Still try probing in case the user was ALREADY connected to that Wi-Fi!
        try {
          final String ip = await clientService.connect(payload);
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
      final String reachableIp = await clientService.connect(payload);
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

  Future<bool> connectManualIp({
    required String ip,
    int port = 8765,
    String token = '',
  }) async {
    final PairingPayload manual = PairingPayload(
      hostName: ip.trim(),
      platform: 'Host',
      ips: <String>[ip.trim()],
      port: port,
      token: token.trim(),
    );
    return connectWithPayload(manual, skipHotspotJoin: true);
  }

  Future<void> _handleHostMessage(ProtocolMessage msg) async {
    if (_disposed) return;

    switch (msg.type) {
      case ProtocolMessage.typeCapabilities:
        final CameraCapabilities caps =
            CameraCapabilities.fromJson(msg.payload);
        state = state.copyWith(hostCapabilities: caps);
      case ProtocolMessage.typeCountdownTick:
        final int rem = (msg.payload['remainingSec'] as num?)?.toInt() ?? 0;
        if (rem > 0) {
          HapticFeedback.selectionClick();
        } else {
          HapticFeedback.heavyImpact();
        }
        state = state.copyWith(countdownRemaining: rem);
      case ProtocolMessage.typeLevelTelemetry:
        final double roll = (msg.payload['rollDeg'] as num?)?.toDouble() ?? 0.0;
        final double pitch =
            (msg.payload['pitchDeg'] as num?)?.toDouble() ?? 0.0;
        state = state.copyWith(hostRollDeg: roll, hostPitchDeg: pitch);
      case ProtocolMessage.typeMediaReady:
        final CapturedMediaItem item = CapturedMediaItem.fromJson(msg.payload);
        await _onNewMediaCaptured(item);
      case ProtocolMessage.typeRtcOffer:
        await webrtcService.handleOfferOnViewer(
          payload: msg.payload,
          sendSignaling: clientService.send,
          enableViewerReturnAudio: true,
        );
      case ProtocolMessage.typeRtcCandidate:
        await webrtcService.handleRemoteCandidate(msg.payload);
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
    _showBriefBanner(item.isVideo ? '🎬 已录制新视频' : '📸 新照片已传回预览');

    if (state.autoSaveOriginals) {
      await saveOriginalToViewerGallery(item.id);
    }
  }

  /// Downloads the 12MP/48MP lossless original file from the Host and saves it
  /// into the Viewer phone's system Photos / Gallery album (`CamLink`).
  Future<void> saveOriginalToViewerGallery(String mediaId) async {
    final int idx = state.syncedMedia
        .indexWhere((SyncedMediaEntry e) => e.item.id == mediaId);
    if (idx < 0) {
      return;
    }
    final SyncedMediaEntry target = state.syncedMedia[idx];
    if (target.isSavingOriginal || target.isSavedToGallery) {
      return;
    }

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

  // --- Remote Camera Commands ---

  void setShutterDelay(int seconds) {
    state = state.copyWith(selectedDelaySec: seconds);
  }

  void triggerRemoteShutter() {
    HapticFeedback.mediumImpact();
    _sendControl(ProtocolMessage.shutter(delaySec: state.selectedDelaySec));
  }

  void switchRemoteCamera() {
    HapticFeedback.selectionClick();
    _sendControl(
      const ProtocolMessage(type: ProtocolMessage.typeSwitchCamera),
    );
  }

  void setRemoteZoom(double zoom) {
    final double clamped = zoom.clamp(
      state.hostCapabilities.minZoom,
      state.hostCapabilities.maxZoom,
    );
    state = state.copyWith(
      hostCapabilities: state.hostCapabilities.copyWith(currentZoom: clamped),
    );
    _sendControl(ProtocolMessage.setZoom(clamped));
  }

  void tapToFocus(Offset normalizedPoint) {
    final Offset clamped = Offset(
      normalizedPoint.dx.clamp(0.02, 0.98),
      normalizedPoint.dy.clamp(0.02, 0.98),
    );
    HapticFeedback.selectionClick();
    state = state.copyWith(lastFocusPoint: clamped);
    _sendControl(ProtocolMessage.focusPoint(clamped.dx, clamped.dy));

    _focusClearTimer?.cancel();
    _focusClearTimer = Timer(const Duration(milliseconds: 2200), () {
      if (!_disposed) {
        state = state.copyWith(clearFocusPoint: true);
      }
    });
  }

  void setRemoteExposure(double ev) {
    final double clamped = ev.clamp(
      state.hostCapabilities.minExposureOffset,
      state.hostCapabilities.maxExposureOffset,
    );
    state = state.copyWith(
      hostCapabilities:
          state.hostCapabilities.copyWith(currentExposureOffset: clamped),
    );
    _sendControl(ProtocolMessage.setExposure(clamped));
  }

  void cycleFlashMode() {
    final List<FlashControlMode> values = FlashControlMode.values;
    final int nextIdx =
        (values.indexOf(state.hostCapabilities.flashMode) + 1) % values.length;
    final FlashControlMode next = values[nextIdx];
    HapticFeedback.selectionClick();
    state = state.copyWith(
      hostCapabilities: state.hostCapabilities.copyWith(flashMode: next),
    );
    _sendControl(ProtocolMessage.setFlash(next));
  }

  void setRemoteCaptureMode(CaptureMode mode) {
    HapticFeedback.selectionClick();
    state = state.copyWith(
      hostCapabilities: state.hostCapabilities.copyWith(captureMode: mode),
    );
    _sendControl(ProtocolMessage.setCaptureMode(mode));
  }

  void toggleStreamQuality() {
    final bool nextHigh = !state.isHighQualityStream;
    state = state.copyWith(isHighQualityStream: nextHigh);
    _sendControl(
      ProtocolMessage(
        type: ProtocolMessage.typeSetStreamQuality,
        payload: <String, dynamic>{'highQuality': nextHigh},
      ),
    );
    _showBriefBanner(nextHigh ? '已切换至高清画质 (720p)' : '已切换至极速流畅 (540p)');
  }

  void toggleStreamEngine() {
    final StreamEngineMode next =
        state.hostCapabilities.streamMode == StreamEngineMode.proPhotoStream
            ? StreamEngineMode.webrtcHardware
            : StreamEngineMode.proPhotoStream;
    _sendControl(
      ProtocolMessage(
        type: ProtocolMessage.typeSetStreamEngine,
        payload: <String, dynamic>{'streamMode': next.name},
      ),
    );
    _showBriefBanner(
      next == StreamEngineMode.webrtcHardware
          ? '已开启 WebRTC 硬件编码 + 双向语音对讲'
          : '已切换至全像素原生高清拍照管线',
    );
  }

  void toggleIntercomMute() {
    final bool nextMuted = !state.isIntercomMuted;
    webrtcService.setIntercomMuted(nextMuted);
    state = state.copyWith(isIntercomMuted: nextMuted);
  }

  void toggleAutoSaveOriginals() {
    final bool next = !state.autoSaveOriginals;
    state = state.copyWith(autoSaveOriginals: next);
    _showBriefBanner(next ? '已开启：拍完自动保存无损原片到副机' : '已关闭自动保存原片（可手动挑选保存）');
  }

  // --- Composition Guidance & Live Drawing ---

  void setDrawingToolMode(DrawingToolMode mode) {
    HapticFeedback.selectionClick();
    state = state.copyWith(drawingMode: mode);
  }

  void toggleGrid() {
    final bool next = !state.showGrid;
    state = state.copyWith(showGrid: next);
    _syncOverlayToHost(force: true);
  }

  void toggleSpiritLevel() {
    state = state.copyWith(showSpiritLevel: !state.showSpiritLevel);
  }

  void startDrawingStroke(Offset normalizedPoint) {
    final bool isBox = state.drawingMode == DrawingToolMode.poseBox;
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
    if (state.strokes.isEmpty) {
      return;
    }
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
    if (state.strokes.isEmpty) {
      return;
    }
    final List<OverlayStroke> next =
        state.strokes.sublist(0, state.strokes.length - 1);
    state = state.copyWith(strokes: next);
    _syncOverlayToHost(force: true);
  }

  void clearAllStrokes() {
    if (state.strokes.isEmpty) {
      return;
    }
    state = state.copyWith(strokes: const <OverlayStroke>[]);
    _syncOverlayToHost(force: true);
  }

  void sendDirectionNudge(DirectionNudge nudge) {
    HapticFeedback.lightImpact();
    _sendControl(ProtocolMessage.directionNudge(nudge));
    _showBriefBanner('已提示持机人：${nudge.label}');
  }

  void _syncOverlayToHost({required bool force}) {
    final DateTime now = DateTime.now();
    if (!force &&
        now.difference(_lastOverlaySyncSent).inMilliseconds < 45) {
      return;
    }
    _lastOverlaySyncSent = now;
    _sendControl(
      ProtocolMessage.overlaySync(
        showGrid: state.showGrid,
        strokes: state.strokes,
      ),
    );
  }

  void _sendControl(ProtocolMessage msg) {
    if (!webrtcService.sendOverDataChannel(msg)) {
      clientService.send(msg);
    }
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
    await webrtcService.closeAll();
    await clientService.disconnect();
    await _hotspot.unbindHotspotNetwork();
    if (!_disposed) {
      state = state.copyWith(phase: ViewerConnectionPhase.disconnected);
    }
  }

  void _cleanup() {
    _disposed = true;
    _focusClearTimer?.cancel();
    _bannerClearTimer?.cancel();
    _mdnsSub?.cancel();
    _wsMsgSub?.cancel();
    _dcMsgSub?.cancel();
    _phaseSub?.cancel();
    unawaited(_hotspot.unbindHotspotNetwork());
    unawaited(webrtcService.dispose());
    unawaited(clientService.dispose());
    unawaited(_mdns.dispose());
  }
}
