import 'dart:convert';
import 'dart:ui';

import 'host_screen_info.dart';

/// Preset direction nudges that the Viewer can send with one tap to pop up as
/// a floating capsule right on top of the Host's native OEM Camera app.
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

/// A normalized `[0..1] x [0..1]` pose box or guide arrow drawn on the Viewer's
/// mirrored screen and projected live onto the Host's floating overlay.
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

/// Metadata pushed automatically whenever the Host's native OEM Camera app
/// saves a new photo into Android MediaStore so the Viewer gets an instant
/// preview and can pull the full lossless original.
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

/// Envelope for all bidirectional JSON control messages sent over Local WebSocket.
/// Order matters: the index is the value understood by `RemoteTouchInjector.kt`.
enum RemoteTouchAction { down, move, up, keepAlive }

class RemoteTouchEvent {
  const RemoteTouchEvent(this.id, this.action, this.point);

  final int id;
  final RemoteTouchAction action;

  /// Normalized 0..1 position on the Host's screen.
  final Offset point;

  List<num> toJson() => <num>[
        id,
        action.index,
        double.parse(point.dx.clamp(0.0, 1.0).toStringAsFixed(4)),
        double.parse(point.dy.clamp(0.0, 1.0).toStringAsFixed(4)),
      ];
}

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

  // --- Session & Telemetry ---
  static const String typeHello = 'hello';
  static const String typeHostScreenInfo = 'host_screen_info';
  static const String typePing = 'ping';
  static const String typePong = 'pong';

  /// Short human-readable feedback from the Host (e.g. camera launch blocked).
  static const String typeHostNotice = 'host_notice';

  // --- Remote Screen Touch & OEM Camera Commands (Viewer -> Host) ---
  static const String typeRemoteTap = 'cmd_remote_tap';
  static const String typeRemoteSwipe = 'cmd_remote_swipe';
  static const String typeRemoteShutter = 'cmd_remote_shutter';

  /// Live fingers: `events` is an ordered list of `[id, action, x, y]`.
  static const String typeTouch = 'cmd_touch';

  /// System navigation: `back`, `home` or `recents`.
  static const String typeGlobalAction = 'cmd_global_action';
  static const String typeOpenCamera = 'cmd_open_camera';
  static const String typeSetStreamQuality = 'cmd_set_stream_quality';

  // --- Floating Composition Guidance & Anti-Awkward Countdown ---
  static const String typeOverlaySync = 'overlay_sync';
  static const String typeDirectionNudge = 'direction_nudge';
  static const String typeCountdownTick = 'countdown_tick';

  // --- Auto Gallery Photo Sync ---
  static const String typeMediaReady = 'media_ready';

  final String type;
  final Map<String, dynamic> payload;

  String encode() => jsonEncode(<String, dynamic>{
        'type': type,
        'payload': payload,
      });

  // --- Builders ---
  static ProtocolMessage hostScreenInfo(HostScreenInfo info) =>
      ProtocolMessage(type: typeHostScreenInfo, payload: info.toJson());

  static ProtocolMessage hostNotice(String text) => ProtocolMessage(
        type: typeHostNotice,
        payload: <String, dynamic>{'text': text},
      );

  static ProtocolMessage remoteTap(double normX, double normY) =>
      ProtocolMessage(
        type: typeRemoteTap,
        payload: <String, dynamic>{
          'x': normX.clamp(0.0, 1.0),
          'y': normY.clamp(0.0, 1.0),
        },
      );

  static ProtocolMessage touch(List<RemoteTouchEvent> events) =>
      ProtocolMessage(
        type: typeTouch,
        payload: <String, dynamic>{
          'events': <List<num>>[
            for (final RemoteTouchEvent e in events) e.toJson(),
          ],
        },
      );

  static ProtocolMessage globalAction(String action) => ProtocolMessage(
        type: typeGlobalAction,
        payload: <String, dynamic>{'action': action},
      );

  static ProtocolMessage remoteSwipe({
    required double x1,
    required double y1,
    required double x2,
    required double y2,
    int durationMs = 260,
  }) =>
      ProtocolMessage(
        type: typeRemoteSwipe,
        payload: <String, dynamic>{
          'x1': x1.clamp(0.0, 1.0),
          'y1': y1.clamp(0.0, 1.0),
          'x2': x2.clamp(0.0, 1.0),
          'y2': y2.clamp(0.0, 1.0),
          'durationMs': durationMs.clamp(80, 1200),
        },
      );

  static ProtocolMessage remoteShutter({
    required double normX,
    required double normY,
    int delaySec = 0,
  }) =>
      ProtocolMessage(
        type: typeRemoteShutter,
        payload: <String, dynamic>{
          'x': normX.clamp(0.0, 1.0),
          'y': normY.clamp(0.0, 1.0),
          'delaySec': delaySec,
        },
      );

  static ProtocolMessage openCamera() =>
      const ProtocolMessage(type: typeOpenCamera);

  static ProtocolMessage setStreamQuality(StreamQualityPreset preset) =>
      ProtocolMessage(
        type: typeSetStreamQuality,
        payload: <String, dynamic>{'preset': preset.name},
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

  static ProtocolMessage mediaReady(CapturedMediaItem item) => ProtocolMessage(
        type: typeMediaReady,
        payload: item.toJson(),
      );
}
