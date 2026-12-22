import 'dart:convert';

/// Encodes connection and optional Wi-Fi hotspot credentials into a compact
/// QR / mDNS pairing payload so the Viewer phone can join the Host's outdoor
/// hotspot and connect to the local server in a single scan.
class PairingPayload {
  const PairingPayload({
    required this.hostName,
    required this.platform,
    required this.ips,
    required this.port,
    required this.token,
    this.hotspotSsid,
    this.hotspotPassword,
  });

  factory PairingPayload.fromJson(Map<String, dynamic> json) {
    final List<String> parsedIps = (json['ips'] as List<dynamic>?)
            ?.map((dynamic e) => e.toString())
            .where((String ip) => ip.isNotEmpty)
            .toList() ??
        <String>[];
    final String? singleIp = json['ip'] as String?;
    if (parsedIps.isEmpty && singleIp != null && singleIp.isNotEmpty) {
      parsedIps.add(singleIp);
    }

    return PairingPayload(
      hostName: (json['name'] as String?) ?? 'CamLink Host',
      platform: (json['plat'] as String?) ?? 'unknown',
      ips: parsedIps,
      port: (json['port'] as num?)?.toInt() ?? 8765,
      token: (json['tok'] as String?) ?? '',
      hotspotSsid: json['ssid'] as String?,
      hotspotPassword: json['pwd'] as String?,
    );
  }

  /// Parses either a `camlink://pair?...` URI or raw JSON string from QR scan.
  static PairingPayload? tryParseQr(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    try {
      if (trimmed.startsWith('camlink://')) {
        final Uri uri = Uri.parse(trimmed);
        final String? encodedData = uri.queryParameters['d'];
        if (encodedData != null && encodedData.isNotEmpty) {
          final String decoded =
              utf8.decode(base64Url.decode(base64Url.normalize(encodedData)));
          return PairingPayload.fromJson(
            jsonDecode(decoded) as Map<String, dynamic>,
          );
        }
      }
      if (trimmed.startsWith('{')) {
        return PairingPayload.fromJson(
          jsonDecode(trimmed) as Map<String, dynamic>,
        );
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  final String hostName;
  final String platform;
  final List<String> ips;
  final int port;
  final String token;
  final String? hotspotSsid;
  final String? hotspotPassword;

  String get primaryIp => ips.isNotEmpty ? ips.first : '127.0.0.1';

  bool get hasHotspotCredentials =>
      hotspotSsid != null && hotspotSsid!.trim().isNotEmpty;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'name': hostName,
      'plat': platform,
      'ips': ips,
      'port': port,
      'tok': token,
      if (hotspotSsid != null && hotspotSsid!.isNotEmpty) 'ssid': hotspotSsid,
      if (hotspotPassword != null && hotspotPassword!.isNotEmpty)
        'pwd': hotspotPassword,
    };
  }

  String toQrString() {
    final String jsonStr = jsonEncode(toJson());
    final String b64 = base64UrlEncode(utf8.encode(jsonStr)).replaceAll('=', '');
    return 'camlink://pair?d=$b64';
  }
}
