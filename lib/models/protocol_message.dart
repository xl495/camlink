import 'dart:convert';
import 'dart:ui';

import 'camera_capabilities.dart';

/// Preset direction nudges that the Viewer can send with one tap to guide
/// the person holding the Host phone.
enum DirectionNudge {
  moveUp('⬆️ 手机抬高一点'),
  crouchLow('⬇️ 蹲低一点仰拍'),
  moveLeft('⬅️ 往左移一点'),
  moveRight('➡️ 往右移一点'),
  stepCloser('🔍 靠近一点拍'),
  stepBack('↔️ 往后退一点拍全身'),
  tiltDown('📐 稍微低头俯拍'),
  holdSteady('✨ 构图完美！保持别动');

  const DirectionNudge(this.label);
  final String label;
}

/// A normalized `[0..1] x [0..1]` stroke or rectangle drawn on the Viewer's
/// viewfinder and projected live onto the Host's camera screen.
class OverlayStroke {
  const OverlayStroke({
    required this.id,
    required this.points,
    required this.colorValue,
    this.isRectBox = false,
    this.label,
  });

  factory OverlayStroke.fromJson(Map<String, dynamic> json) {
    final List<Offset> pts = (json['points'] as List<dynamic>? ?? <dynamic>[])
        .map((dynamic item) {
      final List<dynamic> pair = item as List<dynamic>;
      return Offset(
        (pair[0] as num).toDouble().clamp(0.0, 1.0),
        (pair[1] as num).toDouble().clamp(0.0, 1.0),
      );
    }).toList();

    return OverlayStroke(
      id: (json['id'] as String?) ?? '',
      points: pts,
      colorValue: (json['color'] as num?)?.toInt() ?? 0xFFFFD60A,
      isRectBox: (json['isRectBox'] as bool?) ?? false,
      label: json['label'] as String?,
    );
  }

  final String id;
  final List<Offset> points;
  final int colorValue;
  final bool isRectBox;
  final String? label;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'points': points
          .map(
            (Offset p) => <double>[
              double.parse(p.dx.toStringAsFixed(4)),
              double.parse(p.dy.toStringAsFixed(4)),
            ],
          )
          .toList(),
      'color': colorValue,
      'isRectBox': isRectBox,
      if (label != null) 'label': label,
    };
  }
}

/// Metadata pushed immediately (<300ms) after the Host takes a photo/video so
/// the Viewer can preview the shot and optionally pull the lossless original.
class CapturedMediaItem {
  const CapturedMediaItem({
    required this.id,
    required this.timestampMs,
    required this.thumbPath,
    required this.fullPath,
    required this.isVideo,
    required this.width,
    required this.height,
    required this.fileSizeBytes,
  });

  factory CapturedMediaItem.fromJson(Map<String, dynamic> json) {
    return CapturedMediaItem(
      id: (json['id'] as String?) ?? '',
      timestampMs: (json['timestampMs'] as num?)?.toInt() ?? 0,
      thumbPath: (json['thumbPath'] as String?) ?? '',
      fullPath: (json['fullPath'] as String?) ?? '',
      isVideo: (json['isVideo'] as bool?) ?? false,
      width: (json['width'] as num?)?.toInt() ?? 0,
      height: (json['height'] as num?)?.toInt() ?? 0,
      fileSizeBytes: (json['fileSizeBytes'] as num?)?.toInt() ?? 0,
    );
  }

  final String id;
  final int timestampMs;
  final String thumbPath;
  final String fullPath;
  final bool isVideo;
  final int width;
  final int height;
  final int fileSizeBytes;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'timestampMs': timestampMs,
      'thumbPath': thumbPath,
      'fullPath': fullPath,
      'isVideo': isVideo,
      'width': width,
      'height': height,
      'fileSizeBytes': fileSizeBytes,
    };
  }
}

/// Envelope for all bidirectional JSON control messages sent over Local
/// WebSocket or WebRTC `RTCDataChannel`.
class ProtocolMessage {
  const ProtocolMessage({
    required this.type,
    this.payload = const <String, dynamic>{},
  });

  factory ProtocolMessage.fromJsonString(String raw) {
    final Map<String, dynamic> decoded =
        jsonDecode(raw) as Map<String, dynamic>;
    return ProtocolMessage(
      type: (decoded['type'] as String?) ?? 'unknown',
      payload:
          (decoded['payload'] as Map<String, dynamic>?) ?? <String, dynamic>{},
    );
  }

  // --- Message Type Constants ---
  static const String typeHello = 'hello';
  static const String typeCapabilities = 'capabilities';
  static const String typePing = 'ping';
  static const String typePong = 'pong';

  // Camera control commands (Viewer -> Host)
  static const String typeShutter = 'cmd_shutter';
  static const String typeSwitchCamera = 'cmd_switch_camera';
  static const String typeSetZoom = 'cmd_set_zoom';
  static const String typeFocusPoint = 'cmd_focus_point';
  static const String typeSetExposure = 'cmd_set_exposure';
  static const String typeSetFlash = 'cmd_set_flash';
  static const String typeSetCaptureMode = 'cmd_set_capture_mode';
  static const String typeSetStreamQuality = 'cmd_set_stream_quality';
  static const String typeSetStreamEngine = 'cmd_set_stream_engine';

  // Composition guidance & anti-awkward countdown sync
  static const String typeOverlaySync = 'overlay_sync';
  static const String typeDirectionNudge = 'direction_nudge';
  static const String typeCountdownTick = 'countdown_tick';
  static const String typeLevelTelemetry = 'level_telemetry';

  // Media sync notifications
  static const String typeMediaReady = 'media_ready';

  // Offline WebRTC signaling messages
  static const String typeRtcRequestOffer = 'rtc_request_offer';
  static const String typeRtcOffer = 'rtc_offer';
  static const String typeRtcAnswer = 'rtc_answer';
  static const String typeRtcCandidate = 'rtc_candidate';

  final String type;
  final Map<String, dynamic> payload;

  String encode() => jsonEncode(<String, dynamic>{
        'type': type,
        'payload': payload,
      });

  // --- Convenient Builders ---
  static ProtocolMessage capabilities(CameraCapabilities caps) =>
      ProtocolMessage(type: typeCapabilities, payload: caps.toJson());

  static ProtocolMessage shutter({int delaySec = 0}) => ProtocolMessage(
        type: typeShutter,
        payload: <String, dynamic>{'delaySec': delaySec},
      );

  static ProtocolMessage focusPoint(double normX, double normY) =>
      ProtocolMessage(
        type: typeFocusPoint,
        payload: <String, dynamic>{
          'x': normX.clamp(0.0, 1.0),
          'y': normY.clamp(0.0, 1.0),
        },
      );

  static ProtocolMessage setZoom(double zoom) => ProtocolMessage(
        type: typeSetZoom,
        payload: <String, dynamic>{'zoom': zoom},
      );

  static ProtocolMessage setExposure(double ev) => ProtocolMessage(
        type: typeSetExposure,
        payload: <String, dynamic>{'ev': ev},
      );

  static ProtocolMessage setFlash(FlashControlMode mode) => ProtocolMessage(
        type: typeSetFlash,
        payload: <String, dynamic>{'flashMode': mode.name},
      );

  static ProtocolMessage setCaptureMode(CaptureMode mode) => ProtocolMessage(
        type: typeSetCaptureMode,
        payload: <String, dynamic>{'captureMode': mode.name},
      );

  static ProtocolMessage overlaySync({
    required bool showGrid,
    required List<OverlayStroke> strokes,
  }) =>
      ProtocolMessage(
        type: typeOverlaySync,
        payload: <String, dynamic>{
          'showGrid': showGrid,
          'strokes': strokes.map((OverlayStroke s) => s.toJson()).toList(),
        },
      );

  static ProtocolMessage directionNudge(DirectionNudge nudge) =>
      ProtocolMessage(
        type: typeDirectionNudge,
        payload: <String, dynamic>{'nudge': nudge.name},
      );

  static ProtocolMessage countdownTick(int remainingSec) => ProtocolMessage(
        type: typeCountdownTick,
        payload: <String, dynamic>{'remainingSec': remainingSec},
      );

  static ProtocolMessage levelTelemetry({
    required double rollDeg,
    required double pitchDeg,
  }) =>
      ProtocolMessage(
        type: typeLevelTelemetry,
        payload: <String, dynamic>{
          'rollDeg': rollDeg,
          'pitchDeg': pitchDeg,
        },
      );

  static ProtocolMessage mediaReady(CapturedMediaItem item) => ProtocolMessage(
        type: typeMediaReady,
        payload: item.toJson(),
      );
}
