enum StreamEngineMode {
  /// Single-owner native CameraController: supports full-res 12MP/48MP HDR capture,
  /// optical lens switching, tap-to-focus/EV, flash, video recording, and low-latency
  /// Isolate-encoded live frame streaming without hardware camera contention.
  proPhotoStream,

  /// Pure hardware H.264 WebRTC P2P mode with optional two-way voice intercom.
  webrtcHardware,
}

enum FlashControlMode {
  off,
  auto,
  always,
  torch,
}

enum CaptureMode {
  photo,
  video,
}

class CameraCapabilities {
  const CameraCapabilities({
    required this.deviceName,
    required this.platform,
    required this.minZoom,
    required this.maxZoom,
    required this.presetZooms,
    required this.hasFlash,
    required this.hasFrontCamera,
    required this.previewAspectRatio,
    required this.currentZoom,
    required this.isFrontCamera,
    required this.flashMode,
    required this.captureMode,
    required this.isRecordingVideo,
    required this.streamMode,
    required this.minExposureOffset,
    required this.maxExposureOffset,
    required this.currentExposureOffset,
  });

  factory CameraCapabilities.initial() {
    return const CameraCapabilities(
      deviceName: 'CamLink Host',
      platform: 'unknown',
      minZoom: 1.0,
      maxZoom: 5.0,
      presetZooms: <double>[1.0, 2.0, 3.0],
      hasFlash: true,
      hasFrontCamera: true,
      previewAspectRatio: 4 / 3,
      currentZoom: 1.0,
      isFrontCamera: false,
      flashMode: FlashControlMode.off,
      captureMode: CaptureMode.photo,
      isRecordingVideo: false,
      streamMode: StreamEngineMode.proPhotoStream,
      minExposureOffset: -2.0,
      maxExposureOffset: 2.0,
      currentExposureOffset: 0.0,
    );
  }

  factory CameraCapabilities.fromJson(Map<String, dynamic> json) {
    return CameraCapabilities(
      deviceName: (json['deviceName'] as String?) ?? 'CamLink Host',
      platform: (json['platform'] as String?) ?? 'unknown',
      minZoom: (json['minZoom'] as num?)?.toDouble() ?? 1.0,
      maxZoom: (json['maxZoom'] as num?)?.toDouble() ?? 5.0,
      presetZooms: (json['presetZooms'] as List<dynamic>?)
              ?.map((dynamic e) => (e as num).toDouble())
              .toList() ??
          const <double>[1.0, 2.0],
      hasFlash: (json['hasFlash'] as bool?) ?? true,
      hasFrontCamera: (json['hasFrontCamera'] as bool?) ?? true,
      previewAspectRatio:
          (json['previewAspectRatio'] as num?)?.toDouble() ?? (4 / 3),
      currentZoom: (json['currentZoom'] as num?)?.toDouble() ?? 1.0,
      isFrontCamera: (json['isFrontCamera'] as bool?) ?? false,
      flashMode: FlashControlMode.values.firstWhere(
        (FlashControlMode e) => e.name == json['flashMode'],
        orElse: () => FlashControlMode.off,
      ),
      captureMode: CaptureMode.values.firstWhere(
        (CaptureMode e) => e.name == json['captureMode'],
        orElse: () => CaptureMode.photo,
      ),
      isRecordingVideo: (json['isRecordingVideo'] as bool?) ?? false,
      streamMode: StreamEngineMode.values.firstWhere(
        (StreamEngineMode e) => e.name == json['streamMode'],
        orElse: () => StreamEngineMode.proPhotoStream,
      ),
      minExposureOffset:
          (json['minExposureOffset'] as num?)?.toDouble() ?? -2.0,
      maxExposureOffset: (json['maxExposureOffset'] as num?)?.toDouble() ?? 2.0,
      currentExposureOffset:
          (json['currentExposureOffset'] as num?)?.toDouble() ?? 0.0,
    );
  }

  final String deviceName;
  final String platform;
  final double minZoom;
  final double maxZoom;
  final List<double> presetZooms;
  final bool hasFlash;
  final bool hasFrontCamera;
  final double previewAspectRatio;
  final double currentZoom;
  final bool isFrontCamera;
  final FlashControlMode flashMode;
  final CaptureMode captureMode;
  final bool isRecordingVideo;
  final StreamEngineMode streamMode;
  final double minExposureOffset;
  final double maxExposureOffset;
  final double currentExposureOffset;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'deviceName': deviceName,
      'platform': platform,
      'minZoom': minZoom,
      'maxZoom': maxZoom,
      'presetZooms': presetZooms,
      'hasFlash': hasFlash,
      'hasFrontCamera': hasFrontCamera,
      'previewAspectRatio': previewAspectRatio,
      'currentZoom': currentZoom,
      'isFrontCamera': isFrontCamera,
      'flashMode': flashMode.name,
      'captureMode': captureMode.name,
      'isRecordingVideo': isRecordingVideo,
      'streamMode': streamMode.name,
      'minExposureOffset': minExposureOffset,
      'maxExposureOffset': maxExposureOffset,
      'currentExposureOffset': currentExposureOffset,
    };
  }

  CameraCapabilities copyWith({
    String? deviceName,
    String? platform,
    double? minZoom,
    double? maxZoom,
    List<double>? presetZooms,
    bool? hasFlash,
    bool? hasFrontCamera,
    double? previewAspectRatio,
    double? currentZoom,
    bool? isFrontCamera,
    FlashControlMode? flashMode,
    CaptureMode? captureMode,
    bool? isRecordingVideo,
    StreamEngineMode? streamMode,
    double? minExposureOffset,
    double? maxExposureOffset,
    double? currentExposureOffset,
  }) {
    return CameraCapabilities(
      deviceName: deviceName ?? this.deviceName,
      platform: platform ?? this.platform,
      minZoom: minZoom ?? this.minZoom,
      maxZoom: maxZoom ?? this.maxZoom,
      presetZooms: presetZooms ?? this.presetZooms,
      hasFlash: hasFlash ?? this.hasFlash,
      hasFrontCamera: hasFrontCamera ?? this.hasFrontCamera,
      previewAspectRatio: previewAspectRatio ?? this.previewAspectRatio,
      currentZoom: currentZoom ?? this.currentZoom,
      isFrontCamera: isFrontCamera ?? this.isFrontCamera,
      flashMode: flashMode ?? this.flashMode,
      captureMode: captureMode ?? this.captureMode,
      isRecordingVideo: isRecordingVideo ?? this.isRecordingVideo,
      streamMode: streamMode ?? this.streamMode,
      minExposureOffset: minExposureOffset ?? this.minExposureOffset,
      maxExposureOffset: maxExposureOffset ?? this.maxExposureOffset,
      currentExposureOffset:
          currentExposureOffset ?? this.currentExposureOffset,
    );
  }
}
