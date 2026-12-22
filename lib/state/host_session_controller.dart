import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:uuid/uuid.dart';

import '../models/camera_capabilities.dart';
import '../models/pairing_payload.dart';
import '../models/protocol_message.dart';
import '../services/frame_encoder_isolate.dart';
import '../services/host_local_server.dart';
import '../services/hotspot_bridge.dart';
import '../services/mdns_discovery_service.dart';
import '../services/network_utils.dart';
import '../services/webrtc_peer_service.dart';

class HostSessionState {
  const HostSessionState({
    required this.isInitializing,
    required this.capabilities,
    required this.localIps,
    required this.serverPort,
    required this.sessionToken,
    required this.connectedViewers,
    required this.showGrid,
    required this.overlayStrokes,
    required this.rollDeg,
    required this.pitchDeg,
    required this.countdownRemaining,
    required this.isHighQualityStream,
    required this.capturedCount,
    this.hotspotSsid,
    this.hotspotPassword,
    this.isProgrammaticHotspotActive = false,
    this.activeNudge,
    this.lastFocusPoint,
    this.lastCapturedThumb,
    this.errorMessage,
  });

  factory HostSessionState.initial() {
    return HostSessionState(
      isInitializing: true,
      capabilities: CameraCapabilities.initial(),
      localIps: const <String>[],
      serverPort: 8765,
      sessionToken: '',
      connectedViewers: 0,
      showGrid: true,
      overlayStrokes: const <OverlayStroke>[],
      rollDeg: 0.0,
      pitchDeg: 0.0,
      countdownRemaining: 0,
      isHighQualityStream: true,
      capturedCount: 0,
    );
  }

  final bool isInitializing;
  final CameraCapabilities capabilities;
  final List<String> localIps;
  final int serverPort;
  final String sessionToken;
  final int connectedViewers;
  final bool showGrid;
  final List<OverlayStroke> overlayStrokes;
  final double rollDeg;
  final double pitchDeg;
  final int countdownRemaining;
  final bool isHighQualityStream;
  final int capturedCount;

  final String? hotspotSsid;
  final String? hotspotPassword;
  final bool isProgrammaticHotspotActive;
  final DirectionNudge? activeNudge;
  final Offset? lastFocusPoint;
  final Uint8List? lastCapturedThumb;
  final String? errorMessage;

  PairingPayload get pairingPayload => PairingPayload(
        hostName: capabilities.deviceName,
        platform: capabilities.platform,
        ips: localIps,
        port: serverPort,
        token: sessionToken,
        hotspotSsid: hotspotSsid,
        hotspotPassword: hotspotPassword,
      );

  HostSessionState copyWith({
    bool? isInitializing,
    CameraCapabilities? capabilities,
    List<String>? localIps,
    int? serverPort,
    String? sessionToken,
    int? connectedViewers,
    bool? showGrid,
    List<OverlayStroke>? overlayStrokes,
    double? rollDeg,
    double? pitchDeg,
    int? countdownRemaining,
    bool? isHighQualityStream,
    int? capturedCount,
    String? hotspotSsid,
    String? hotspotPassword,
    bool clearHotspot = false,
    bool? isProgrammaticHotspotActive,
    DirectionNudge? activeNudge,
    bool clearNudge = false,
    Offset? lastFocusPoint,
    bool clearFocusPoint = false,
    Uint8List? lastCapturedThumb,
    String? errorMessage,
    bool clearError = false,
  }) {
    return HostSessionState(
      isInitializing: isInitializing ?? this.isInitializing,
      capabilities: capabilities ?? this.capabilities,
      localIps: localIps ?? this.localIps,
      serverPort: serverPort ?? this.serverPort,
      sessionToken: sessionToken ?? this.sessionToken,
      connectedViewers: connectedViewers ?? this.connectedViewers,
      showGrid: showGrid ?? this.showGrid,
      overlayStrokes: overlayStrokes ?? this.overlayStrokes,
      rollDeg: rollDeg ?? this.rollDeg,
      pitchDeg: pitchDeg ?? this.pitchDeg,
      countdownRemaining: countdownRemaining ?? this.countdownRemaining,
      isHighQualityStream: isHighQualityStream ?? this.isHighQualityStream,
      capturedCount: capturedCount ?? this.capturedCount,
      hotspotSsid: clearHotspot ? null : (hotspotSsid ?? this.hotspotSsid),
      hotspotPassword:
          clearHotspot ? null : (hotspotPassword ?? this.hotspotPassword),
      isProgrammaticHotspotActive:
          isProgrammaticHotspotActive ?? this.isProgrammaticHotspotActive,
      activeNudge: clearNudge ? null : (activeNudge ?? this.activeNudge),
      lastFocusPoint:
          clearFocusPoint ? null : (lastFocusPoint ?? this.lastFocusPoint),
      lastCapturedThumb: lastCapturedThumb ?? this.lastCapturedThumb,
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
  final FrameEncoderIsolate _encoder = FrameEncoderIsolate();
  final MdnsDiscoveryService _mdns = MdnsDiscoveryService();
  final HotspotBridge _hotspot = HotspotBridge();
  final WebRtcPeerService webrtcService = WebRtcPeerService();
  final Uuid _uuid = const Uuid();

  List<CameraDescription> _cameras = <CameraDescription>[];
  CameraController? cameraController;
  bool _isCapturingStill = false;
  bool _disposed = false;

  StreamSubscription<ProtocolMessage>? _wsControlSub;
  StreamSubscription<ProtocolMessage>? _dcControlSub;
  StreamSubscription<int>? _viewerCountSub;
  StreamSubscription<AccelerometerEvent>? _accelSub;
  Timer? _nudgeClearTimer;
  Timer? _focusClearTimer;
  Timer? _countdownTimer;
  DateTime _lastLevelBroadcast = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  HostSessionState build() {
    _disposed = false;
    ref.onDispose(_cleanup);
    Future<void>.microtask(_initializeSession);
    return HostSessionState.initial();
  }

  Future<void> _initializeSession() async {
    try {
      await <Permission>[
        Permission.camera,
        Permission.microphone,
      ].request();

      final String platformName = Platform.isIOS
          ? 'iOS'
          : Platform.isAndroid
              ? 'Android'
              : Platform.operatingSystem;
      final String hostLabel =
          Platform.isIOS ? 'iPhone 拍摄主机' : 'Android 拍摄主机';
      final String token = _uuid.v4().substring(0, 8);

      await _encoder.start();
      final int boundPort = await _server.start(
        sessionToken: token,
        hostName: hostLabel,
      );
      final List<String> ips = await NetworkUtils.listLocalIpv4Addresses();

      _wsControlSub = _server.incomingMessages.listen(_handleIncomingCommand);
      _dcControlSub =
          webrtcService.dataChannelMessages.listen(_handleIncomingCommand);
      _viewerCountSub = _server.clientCountStream.listen((int count) {
        if (_disposed) return;
        state = state.copyWith(connectedViewers: count);
        if (count > 0) {
          _broadcastCapabilities();
        }
      });

      _cameras = await availableCameras();
      state = state.copyWith(
        localIps: ips,
        serverPort: boundPort,
        sessionToken: token,
        capabilities: state.capabilities.copyWith(
          deviceName: hostLabel,
          platform: platformName,
          hasFrontCamera: _cameras.any(
            (CameraDescription c) =>
                c.lensDirection == CameraLensDirection.front,
          ),
        ),
      );

      await _initNativeCamera(front: false);
      await _mdns.startBroadcast(state.pairingPayload);
      _startSpiritLevelSensor();

      if (!_disposed) {
        state = state.copyWith(isInitializing: false, clearError: true);
      }
    } catch (e) {
      if (!_disposed) {
        state = state.copyWith(
          isInitializing: false,
          errorMessage: '相机或本地服务初始化失败: $e',
        );
      }
    }
  }

  Future<void> _initNativeCamera({required bool front}) async {
    await _disposeCameraController();
    if (_cameras.isEmpty) {
      state = state.copyWith(
        errorMessage: '未检测到可用摄像头（请在真机上运行以采集相机画面）',
      );
      return;
    }

    final CameraLensDirection desired =
        front ? CameraLensDirection.front : CameraLensDirection.back;
    final CameraDescription selected = _cameras.firstWhere(
      (CameraDescription c) => c.lensDirection == desired,
      orElse: () => _cameras.first,
    );

    final CameraController controller = CameraController(
      selected,
      ResolutionPreset.max,
      enableAudio: true,
      imageFormatGroup: Platform.isIOS
          ? ImageFormatGroup.bgra8888
          : ImageFormatGroup.yuv420,
    );

    await controller.initialize();
    cameraController = controller;

    double minZoom = 1.0;
    double maxZoom = 5.0;
    double minEv = -2.0;
    double maxEv = 2.0;
    try {
      minZoom = await controller.getMinZoomLevel();
      maxZoom = await controller.getMaxZoomLevel();
    } catch (_) {}
    try {
      minEv = await controller.getMinExposureOffset();
      maxEv = await controller.getMaxExposureOffset();
    } catch (_) {}

    final List<double> candidatePresets = <double>[0.5, 1.0, 2.0, 3.0, 5.0];
    final List<double> supportedPresets = candidatePresets
        .where((double z) => z >= minZoom - 0.05 && z <= maxZoom + 0.05)
        .map((double z) => z.clamp(minZoom, maxZoom))
        .toSet()
        .toList()
      ..sort();
    if (supportedPresets.isEmpty) {
      supportedPresets.add(1.0.clamp(minZoom, maxZoom));
    }

    final double initialZoom = 1.0.clamp(minZoom, maxZoom);
    try {
      await controller.setZoomLevel(initialZoom);
      await controller.setFlashMode(FlashMode.off);
    } catch (_) {}

    final double rawRatio = controller.value.aspectRatio;
    // CameraController reports landscape aspectRatio (>1); normalize for portrait display.
    final double portraitAspect = rawRatio > 1.0 ? (1.0 / rawRatio) : rawRatio;

    await _startLiveImageStream(controller, selected);

    if (!_disposed) {
      state = state.copyWith(
        capabilities: state.capabilities.copyWith(
          minZoom: minZoom,
          maxZoom: maxZoom,
          presetZooms: supportedPresets,
          currentZoom: initialZoom,
          isFrontCamera: selected.lensDirection == CameraLensDirection.front,
          hasFlash: selected.lensDirection == CameraLensDirection.back,
          flashMode: FlashControlMode.off,
          previewAspectRatio: portraitAspect,
          minExposureOffset: minEv,
          maxExposureOffset: maxEv,
          currentExposureOffset: 0.0,
          streamMode: StreamEngineMode.proPhotoStream,
        ),
        clearError: true,
      );
      _broadcastCapabilities();
    }
  }

  Future<void> _startLiveImageStream(
    CameraController controller,
    CameraDescription description,
  ) async {
    if (controller.value.isStreamingImages) {
      return;
    }
    try {
      await controller.startImageStream((CameraImage image) async {
        if (_disposed ||
            _isCapturingStill ||
            !_server.hasStreamSubscribers ||
            _encoder.isBusy) {
          return;
        }
        final Uint8List? jpeg = await _encoder.encodeLiveCameraFrame(
          cameraImage: image,
          sensorOrientation: description.sensorOrientation,
          isFrontCamera:
              description.lensDirection == CameraLensDirection.front,
        );
        if (jpeg != null && !_disposed) {
          _server.broadcastVideoFrame(jpeg);
        }
      });
    } catch (_) {}
  }

  void _startSpiritLevelSensor() {
    _accelSub?.cancel();
    _accelSub = accelerometerEventStream().listen((AccelerometerEvent event) {
      if (_disposed) return;
      final double rollRad = math.atan2(event.x, event.y);
      final double pitchRad = math.atan2(
        event.z,
        math.sqrt(event.x * event.x + event.y * event.y),
      );
      final double newRoll = (rollRad * 180.0 / math.pi).clamp(-90.0, 90.0);
      final double newPitch = (pitchRad * 180.0 / math.pi).clamp(-90.0, 90.0);

      // Smooth low-pass filter to eliminate sensor jitter.
      final double smoothRoll = state.rollDeg * 0.75 + newRoll * 0.25;
      final double smoothPitch = state.pitchDeg * 0.75 + newPitch * 0.25;
      state = state.copyWith(rollDeg: smoothRoll, pitchDeg: smoothPitch);

      final DateTime now = DateTime.now();
      if (state.connectedViewers > 0 &&
          now.difference(_lastLevelBroadcast).inMilliseconds >= 200) {
        _lastLevelBroadcast = now;
        _sendControl(
          ProtocolMessage.levelTelemetry(
            rollDeg: double.parse(smoothRoll.toStringAsFixed(1)),
            pitchDeg: double.parse(smoothPitch.toStringAsFixed(1)),
          ),
        );
      }
    });
  }

  Future<void> _handleIncomingCommand(ProtocolMessage msg) async {
    if (_disposed) return;

    switch (msg.type) {
      case ProtocolMessage.typeHello:
        _broadcastCapabilities();
        if (state.capabilities.streamMode == StreamEngineMode.webrtcHardware) {
          await webrtcService.createAndSendHostOffer(
            sendSignaling: _server.broadcastControl,
          );
        }
      case ProtocolMessage.typeShutter:
        final int delay = (msg.payload['delaySec'] as num?)?.toInt() ?? 0;
        await triggerShutter(delaySec: delay);
      case ProtocolMessage.typeSwitchCamera:
        await switchCamera();
      case ProtocolMessage.typeSetZoom:
        final double zoom = (msg.payload['zoom'] as num?)?.toDouble() ?? 1.0;
        await setZoom(zoom);
      case ProtocolMessage.typeFocusPoint:
        final double x = (msg.payload['x'] as num?)?.toDouble() ?? 0.5;
        final double y = (msg.payload['y'] as num?)?.toDouble() ?? 0.5;
        await setFocusAndExposurePoint(Offset(x, y));
      case ProtocolMessage.typeSetExposure:
        final double ev = (msg.payload['ev'] as num?)?.toDouble() ?? 0.0;
        await setExposureOffset(ev);
      case ProtocolMessage.typeSetFlash:
        final FlashControlMode mode = FlashControlMode.values.firstWhere(
          (FlashControlMode m) => m.name == msg.payload['flashMode'],
          orElse: () => FlashControlMode.off,
        );
        await setFlashMode(mode);
      case ProtocolMessage.typeSetCaptureMode:
        final CaptureMode mode = CaptureMode.values.firstWhere(
          (CaptureMode m) => m.name == msg.payload['captureMode'],
          orElse: () => CaptureMode.photo,
        );
        setCaptureMode(mode);
      case ProtocolMessage.typeSetStreamQuality:
        final bool high = (msg.payload['highQuality'] as bool?) ?? true;
        setStreamQuality(highQuality: high);
      case ProtocolMessage.typeSetStreamEngine:
        final StreamEngineMode engineMode = StreamEngineMode.values.firstWhere(
          (StreamEngineMode e) => e.name == msg.payload['streamMode'],
          orElse: () => StreamEngineMode.proPhotoStream,
        );
        await setStreamEngineMode(engineMode);
      case ProtocolMessage.typeOverlaySync:
        final bool showGrid = (msg.payload['showGrid'] as bool?) ?? true;
        final List<OverlayStroke> strokes =
            (msg.payload['strokes'] as List<dynamic>? ?? <dynamic>[])
                .map(
                  (dynamic e) =>
                      OverlayStroke.fromJson(e as Map<String, dynamic>),
                )
                .toList();
        state = state.copyWith(showGrid: showGrid, overlayStrokes: strokes);
      case ProtocolMessage.typeDirectionNudge:
        final DirectionNudge? nudge = DirectionNudge.values
            .where((DirectionNudge n) => n.name == msg.payload['nudge'])
            .firstOrNull;
        if (nudge != null) {
          _showDirectionNudge(nudge);
        }
      case ProtocolMessage.typeRtcRequestOffer:
        if (state.capabilities.streamMode == StreamEngineMode.webrtcHardware) {
          await webrtcService.createAndSendHostOffer(
            sendSignaling: _server.broadcastControl,
          );
        }
      case ProtocolMessage.typeRtcAnswer:
        await webrtcService.handleAnswerOnHost(msg.payload);
      case ProtocolMessage.typeRtcCandidate:
        await webrtcService.handleRemoteCandidate(msg.payload);
    }
  }

  void _showDirectionNudge(DirectionNudge nudge) {
    HapticFeedback.mediumImpact();
    state = state.copyWith(activeNudge: nudge);
    _nudgeClearTimer?.cancel();
    _nudgeClearTimer = Timer(const Duration(seconds: 4), () {
      if (!_disposed) {
        state = state.copyWith(clearNudge: true);
      }
    });
  }

  /// Triggers a photo capture or video recording start/stop, optionally with a
  /// pocket-hide countdown (`2s / 3s / 5s`) so the person posing can put the
  /// Viewer phone away cleanly before the shutter fires.
  Future<void> triggerShutter({int delaySec = 0}) async {
    if (_isCapturingStill) {
      return;
    }

    if (state.capabilities.captureMode == CaptureMode.video &&
        state.capabilities.isRecordingVideo) {
      await _stopVideoRecording();
      return;
    }

    _countdownTimer?.cancel();
    if (delaySec <= 0) {
      await _executeCaptureNow();
      return;
    }

    int remaining = delaySec;
    state = state.copyWith(countdownRemaining: remaining);
    _sendControl(ProtocolMessage.countdownTick(remaining));
    HapticFeedback.lightImpact();

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (Timer t) {
      if (_disposed) {
        t.cancel();
        return;
      }
      remaining -= 1;
      state = state.copyWith(countdownRemaining: remaining);
      _sendControl(ProtocolMessage.countdownTick(remaining));

      if (remaining > 0) {
        HapticFeedback.selectionClick();
      } else {
        t.cancel();
        unawaited(_executeCaptureNow());
      }
    });
  }

  Future<void> _executeCaptureNow() async {
    // If currently in hardware WebRTC mode, switch back to native pro photo
    // pipeline automatically when taking a high-res photo if needed.
    if (state.capabilities.streamMode == StreamEngineMode.webrtcHardware) {
      await setStreamEngineMode(StreamEngineMode.proPhotoStream);
    }

    final CameraController? controller = cameraController;
    if (controller == null || !controller.value.isInitialized) {
      return;
    }

    if (state.capabilities.captureMode == CaptureMode.video) {
      await _startVideoRecording();
      return;
    }

    _isCapturingStill = true;
    HapticFeedback.heavyImpact();

    try {
      final bool wasStreaming = controller.value.isStreamingImages;
      if (wasStreaming && Platform.isAndroid) {
        try {
          await controller.stopImageStream();
        } catch (_) {}
      }

      final XFile photo = await controller.takePicture();

      if (wasStreaming &&
          Platform.isAndroid &&
          !controller.value.isStreamingImages) {
        await _startLiveImageStream(controller, controller.description);
      }

      // Save lossless full-res original directly to Host phone's Photos / Gallery.
      try {
        await Gal.putImage(photo.path, album: 'CamLink');
      } catch (_) {}

      final int fileSize = await File(photo.path).length();
      final ThumbnailResult? thumb =
          await _encoder.generatePhotoThumbnail(photo.path);
      final Uint8List thumbBytes =
          thumb?.jpegBytes ?? await File(photo.path).readAsBytes();

      final String mediaId = _uuid.v4().substring(0, 10);
      final CapturedMediaItem item = CapturedMediaItem(
        id: mediaId,
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        thumbPath: '/media/thumb/$mediaId',
        fullPath: '/media/full/$mediaId',
        isVideo: false,
        width: thumb?.width ?? 0,
        height: thumb?.height ?? 0,
        fileSizeBytes: fileSize,
      );

      _server.registerCapturedMedia(
        RegisteredMediaFile(
          item: item,
          fullFilePath: photo.path,
          thumbnailBytes: thumbBytes,
        ),
      );

      if (!_disposed) {
        state = state.copyWith(
          capturedCount: state.capturedCount + 1,
          lastCapturedThumb: thumbBytes,
        );
      }
    } catch (e) {
      if (!_disposed) {
        state = state.copyWith(errorMessage: '拍照失败: $e');
      }
    } finally {
      _isCapturingStill = false;
    }
  }

  Future<void> _startVideoRecording() async {
    final CameraController? controller = cameraController;
    if (controller == null || controller.value.isRecordingVideo) {
      return;
    }
    try {
      await controller.startVideoRecording();
      HapticFeedback.heavyImpact();
      state = state.copyWith(
        capabilities: state.capabilities.copyWith(isRecordingVideo: true),
      );
      _broadcastCapabilities();
    } catch (e) {
      state = state.copyWith(errorMessage: '开启录像失败: $e');
    }
  }

  Future<void> _stopVideoRecording() async {
    final CameraController? controller = cameraController;
    if (controller == null || !controller.value.isRecordingVideo) {
      return;
    }
    try {
      final XFile videoFile = await controller.stopVideoRecording();
      HapticFeedback.mediumImpact();
      state = state.copyWith(
        capabilities: state.capabilities.copyWith(isRecordingVideo: false),
      );
      _broadcastCapabilities();

      try {
        await Gal.putVideo(videoFile.path, album: 'CamLink');
      } catch (_) {}

      final int fileSize = await File(videoFile.path).length();
      final String mediaId = _uuid.v4().substring(0, 10);
      final CapturedMediaItem item = CapturedMediaItem(
        id: mediaId,
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        thumbPath: '/media/thumb/$mediaId',
        fullPath: '/media/full/$mediaId',
        isVideo: true,
        width: 1920,
        height: 1080,
        fileSizeBytes: fileSize,
      );

      _server.registerCapturedMedia(
        RegisteredMediaFile(
          item: item,
          fullFilePath: videoFile.path,
          thumbnailBytes: state.lastCapturedThumb ?? Uint8List(0),
        ),
      );
      state = state.copyWith(capturedCount: state.capturedCount + 1);
    } catch (e) {
      state = state.copyWith(errorMessage: '保存录像失败: $e');
    }
  }

  Future<void> switchCamera() async {
    final bool nextFront = !state.capabilities.isFrontCamera;
    if (state.capabilities.streamMode == StreamEngineMode.webrtcHardware) {
      await webrtcService.startHostMedia(
        frontCamera: nextFront,
        enableAudio: webrtcService.isIntercomEnabled,
      );
      state = state.copyWith(
        capabilities: state.capabilities.copyWith(isFrontCamera: nextFront),
      );
      _broadcastCapabilities();
      if (state.connectedViewers > 0) {
        await webrtcService.createAndSendHostOffer(
          sendSignaling: _server.broadcastControl,
        );
      }
      return;
    }
    await _initNativeCamera(front: nextFront);
  }

  Future<void> setZoom(double zoom) async {
    final CameraController? controller = cameraController;
    final double clamped = zoom.clamp(
      state.capabilities.minZoom,
      state.capabilities.maxZoom,
    );
    if (controller != null && controller.value.isInitialized) {
      try {
        await controller.setZoomLevel(clamped);
      } catch (_) {}
    }
    state = state.copyWith(
      capabilities: state.capabilities.copyWith(currentZoom: clamped),
    );
    _broadcastCapabilities();
  }

  Future<void> setFocusAndExposurePoint(Offset normalizedPt) async {
    final CameraController? controller = cameraController;
    final Offset clamped = Offset(
      normalizedPt.dx.clamp(0.02, 0.98),
      normalizedPt.dy.clamp(0.02, 0.98),
    );
    if (controller != null && controller.value.isInitialized) {
      try {
        await controller.setFocusMode(FocusMode.auto);
        await controller.setFocusPoint(clamped);
      } catch (_) {}
      try {
        await controller.setExposureMode(ExposureMode.auto);
        await controller.setExposurePoint(clamped);
      } catch (_) {}
    }

    state = state.copyWith(lastFocusPoint: clamped);
    _focusClearTimer?.cancel();
    _focusClearTimer = Timer(const Duration(milliseconds: 1800), () {
      if (!_disposed) {
        state = state.copyWith(clearFocusPoint: true);
      }
    });
  }

  Future<void> setExposureOffset(double ev) async {
    final CameraController? controller = cameraController;
    final double clamped = ev.clamp(
      state.capabilities.minExposureOffset,
      state.capabilities.maxExposureOffset,
    );
    if (controller != null && controller.value.isInitialized) {
      try {
        await controller.setExposureOffset(clamped);
      } catch (_) {}
    }
    state = state.copyWith(
      capabilities: state.capabilities.copyWith(currentExposureOffset: clamped),
    );
    _broadcastCapabilities();
  }

  Future<void> setFlashMode(FlashControlMode mode) async {
    final CameraController? controller = cameraController;
    if (controller != null && controller.value.isInitialized) {
      try {
        final FlashMode mapped = switch (mode) {
          FlashControlMode.off => FlashMode.off,
          FlashControlMode.auto => FlashMode.auto,
          FlashControlMode.always => FlashMode.always,
          FlashControlMode.torch => FlashMode.torch,
        };
        await controller.setFlashMode(mapped);
      } catch (_) {}
    }
    state = state.copyWith(
      capabilities: state.capabilities.copyWith(flashMode: mode),
    );
    _broadcastCapabilities();
  }

  void setCaptureMode(CaptureMode mode) {
    if (state.capabilities.isRecordingVideo) {
      return;
    }
    state = state.copyWith(
      capabilities: state.capabilities.copyWith(captureMode: mode),
    );
    _broadcastCapabilities();
  }

  void setStreamQuality({required bool highQuality}) {
    _encoder.targetLongSide = highQuality ? 720 : 540;
    _encoder.jpegQuality = highQuality ? 68 : 54;
    state = state.copyWith(isHighQualityStream: highQuality);
  }

  /// Toggles between Single-Owner Native Pro Photo mode (full-res photos +
  /// optical zoom/focus + live Isolate stream) and Pure Hardware WebRTC H.264 +
  /// Two-Way Intercom mode.
  Future<void> setStreamEngineMode(StreamEngineMode targetMode) async {
    if (state.capabilities.streamMode == targetMode) {
      return;
    }
    if (targetMode == StreamEngineMode.webrtcHardware) {
      await _disposeCameraController();
      await webrtcService.startHostMedia(
        frontCamera: state.capabilities.isFrontCamera,
        enableAudio: true,
      );
      state = state.copyWith(
        capabilities: state.capabilities.copyWith(streamMode: targetMode),
      );
      _broadcastCapabilities();
      if (state.connectedViewers > 0) {
        await webrtcService.createAndSendHostOffer(
          sendSignaling: _server.broadcastControl,
        );
      }
    } else {
      await webrtcService.closeAll();
      await _initNativeCamera(front: state.capabilities.isFrontCamera);
    }
  }

  /// Refreshes local IPv4 addresses (e.g., after turning on Personal Hotspot or Wi-Fi).
  Future<void> refreshNetworkAddresses() async {
    final List<String> ips = await NetworkUtils.listLocalIpv4Addresses();
    state = state.copyWith(localIps: ips);
    await _mdns.startBroadcast(state.pairingPayload);
  }

  /// Starts Android's zero-mobile-data `LocalOnlyHotspot` and updates the QR code.
  Future<void> enableAndroidLocalHotspot() async {
    try {
      final LocalHotspotInfo info = await _hotspot.startLocalOnlyHotspot();
      await Future<void>.delayed(const Duration(milliseconds: 700));
      final List<String> ips = await NetworkUtils.listLocalIpv4Addresses();
      state = state.copyWith(
        hotspotSsid: info.ssid,
        hotspotPassword: info.password,
        isProgrammaticHotspotActive: true,
        localIps: ips.isNotEmpty ? ips : <String>['192.168.43.1'],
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

  /// Embeds iPhone Personal Hotspot (or manual hotspot) SSID & password into
  /// the QR code so the other phone auto-joins Wi-Fi upon scanning.
  Future<void> setManualHotspotCredentials({
    required String ssid,
    required String password,
  }) async {
    final List<String> ips = await NetworkUtils.listLocalIpv4Addresses();
    // Ensure iOS Personal Hotspot standard gateway IP 172.20.10.1 is included on iOS.
    final List<String> merged = <String>[
      ...ips,
      if (Platform.isIOS && !ips.contains('172.20.10.1')) '172.20.10.1',
    ];
    state = state.copyWith(
      hotspotSsid: ssid.trim().isEmpty ? null : ssid.trim(),
      hotspotPassword: password.trim(),
      clearHotspot: ssid.trim().isEmpty,
      localIps: merged,
    );
  }

  void clearOverlayStrokes() {
    state = state.copyWith(overlayStrokes: const <OverlayStroke>[]);
  }

  void toggleGrid() {
    state = state.copyWith(showGrid: !state.showGrid);
  }

  void _broadcastCapabilities() {
    _sendControl(ProtocolMessage.capabilities(state.capabilities));
  }

  void _sendControl(ProtocolMessage msg) {
    if (!webrtcService.sendOverDataChannel(msg)) {
      _server.broadcastControl(msg);
    } else {
      // Keep WS control synced if multiple viewers are watching.
      _server.broadcastControl(msg);
    }
  }

  Future<void> _disposeCameraController() async {
    final CameraController? existing = cameraController;
    cameraController = null;
    if (existing != null) {
      try {
        if (existing.value.isStreamingImages) {
          await existing.stopImageStream();
        }
      } catch (_) {}
      try {
        await existing.dispose();
      } catch (_) {}
    }
  }

  void _cleanup() {
    _disposed = true;
    _nudgeClearTimer?.cancel();
    _focusClearTimer?.cancel();
    _countdownTimer?.cancel();
    _wsControlSub?.cancel();
    _dcControlSub?.cancel();
    _viewerCountSub?.cancel();
    _accelSub?.cancel();
    unawaited(_disposeCameraController());
    unawaited(webrtcService.dispose());
    unawaited(_hotspot.stopLocalOnlyHotspot());
    unawaited(_mdns.dispose());
    unawaited(_server.dispose());
    unawaited(_encoder.dispose());
  }
}
