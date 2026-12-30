enum StreamQualityPreset {
  fast540p('极速 540P', 540, 68, 24),
  balanced720p('高清 720P', 720, 72, 24),
  sharp1080p('超清 1080P', 1080, 72, 20);

  const StreamQualityPreset(
    this.label,
    this.shortSide,
    this.jpegQuality,
    this.targetFps,
  );

  final String label;
  /// Pixels along the short screen edge (the usual meaning of "720P").
  final int shortSide;
  final int jpegQuality;
  final int targetFps;
}

/// Live screen-cast state and remote-control capabilities broadcast from the
/// Android Camera Host to the Remote Viewer.
class HostScreenInfo {
  const HostScreenInfo({
    required this.deviceName,
    required this.screenWidth,
    required this.screenHeight,
    required this.isCasting,
    required this.accessibilityEnabled,
    required this.overlayEnabled,
    required this.gallerySyncEnabled,
    required this.qualityPreset,
    this.whitelistEnabled = true,
    this.isPrivacyPaused = false,
    this.privacyReason = '',
  });

  factory HostScreenInfo.initial() {
    return const HostScreenInfo(
      deviceName: 'Android 原相机主机',
      screenWidth: 1080,
      screenHeight: 2400,
      isCasting: false,
      accessibilityEnabled: false,
      overlayEnabled: false,
      gallerySyncEnabled: false,
      qualityPreset: StreamQualityPreset.balanced720p,
    );
  }

  factory HostScreenInfo.fromJson(Map<String, dynamic> json) {
    return HostScreenInfo(
      deviceName: (json['deviceName'] as String?) ?? 'Android 原相机主机',
      screenWidth: (json['screenWidth'] as num?)?.toInt() ?? 1080,
      screenHeight: (json['screenHeight'] as num?)?.toInt() ?? 2400,
      isCasting: (json['isCasting'] as bool?) ?? false,
      accessibilityEnabled: (json['accessibilityEnabled'] as bool?) ?? false,
      overlayEnabled: (json['overlayEnabled'] as bool?) ?? false,
      gallerySyncEnabled: (json['gallerySyncEnabled'] as bool?) ?? false,
      qualityPreset: StreamQualityPreset.values.firstWhere(
        (StreamQualityPreset e) => e.name == json['qualityPreset'],
        orElse: () => StreamQualityPreset.balanced720p,
      ),
      whitelistEnabled: (json['whitelistEnabled'] as bool?) ?? true,
      isPrivacyPaused: (json['isPrivacyPaused'] as bool?) ?? false,
      privacyReason: (json['privacyReason'] as String?) ?? '',
    );
  }

  final String deviceName;
  final int screenWidth;
  final int screenHeight;
  final bool isCasting;
  final bool accessibilityEnabled;
  final bool overlayEnabled;
  final bool gallerySyncEnabled;
  final StreamQualityPreset qualityPreset;
  final bool whitelistEnabled;
  final bool isPrivacyPaused;
  final String privacyReason;

  double get aspectRatio {
    if (screenWidth <= 0 || screenHeight <= 0) {
      return 9 / 19.5;
    }
    return screenWidth / screenHeight;
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'deviceName': deviceName,
      'screenWidth': screenWidth,
      'screenHeight': screenHeight,
      'isCasting': isCasting,
      'accessibilityEnabled': accessibilityEnabled,
      'overlayEnabled': overlayEnabled,
      'gallerySyncEnabled': gallerySyncEnabled,
      'qualityPreset': qualityPreset.name,
      'whitelistEnabled': whitelistEnabled,
      'isPrivacyPaused': isPrivacyPaused,
      'privacyReason': privacyReason,
    };
  }

  HostScreenInfo copyWith({
    String? deviceName,
    int? screenWidth,
    int? screenHeight,
    bool? isCasting,
    bool? accessibilityEnabled,
    bool? overlayEnabled,
    bool? gallerySyncEnabled,
    StreamQualityPreset? qualityPreset,
    bool? whitelistEnabled,
    bool? isPrivacyPaused,
    String? privacyReason,
  }) {
    return HostScreenInfo(
      deviceName: deviceName ?? this.deviceName,
      screenWidth: screenWidth ?? this.screenWidth,
      screenHeight: screenHeight ?? this.screenHeight,
      isCasting: isCasting ?? this.isCasting,
      accessibilityEnabled: accessibilityEnabled ?? this.accessibilityEnabled,
      overlayEnabled: overlayEnabled ?? this.overlayEnabled,
      gallerySyncEnabled: gallerySyncEnabled ?? this.gallerySyncEnabled,
      qualityPreset: qualityPreset ?? this.qualityPreset,
      whitelistEnabled: whitelistEnabled ?? this.whitelistEnabled,
      isPrivacyPaused: isPrivacyPaused ?? this.isPrivacyPaused,
      privacyReason: privacyReason ?? this.privacyReason,
    );
  }
}
