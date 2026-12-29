import 'dart:io';

/// Discovers all active non-loopback IPv4 addresses on the phone, sorting
/// mobile hotspot / SoftAP interfaces (`bridge100`, `ap0`, `swlan0`, `wlan1`,
/// `172.20.10.x`, `192.168.43.x`, `192.168.49.x`) ahead of standard Wi-Fi LAN
/// interfaces so outdoor QR codes work out-of-the-box on both iPhone Personal
/// Hotspot and Android LocalOnlyHotspot.
class NetworkUtils {
  const NetworkUtils._();

  static Future<List<String>> listLocalIpv4Addresses() async {
    try {
      final List<NetworkInterface> interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );

      final List<_ScoredIp> candidates = <_ScoredIp>[];
      for (final NetworkInterface iface in interfaces) {
        final String name = iface.name.toLowerCase();
        // Skip cellular/VPN tunnel interfaces where direct LAN bind is unreachable by local Wi-Fi peers.
        if (name.startsWith('pdp_ip') ||
            name.startsWith('rmnet') ||
            name.startsWith('ccmni') ||
            name.startsWith('utun') ||
            name.startsWith('tun') ||
            name.startsWith('ipsec')) {
          continue;
        }

        for (final InternetAddress addr in iface.addresses) {
          if (addr.isLoopback || addr.isLinkLocal) {
            continue;
          }
          final String ip = addr.address;
          candidates.add(_ScoredIp(ip: ip, score: _scoreInterface(name, ip)));
        }
      }

      candidates.sort((_ScoredIp a, _ScoredIp b) => b.score.compareTo(a.score));

      final List<String> unique = <String>[];
      for (final _ScoredIp item in candidates) {
        if (!unique.contains(item.ip)) {
          unique.add(item.ip);
        }
      }
      return unique;
    } catch (_) {
      return const <String>[];
    }
  }

  /// Detects active VPN/proxy virtual tunnel interfaces (`tun0`, `utun`, `wg0`,
  /// `ppp0`, `ipsec`) that frequently intercept private LAN `192.168.x.x` traffic.
  static Future<bool> hasActiveVpnInterface() async {
    try {
      final List<NetworkInterface> interfaces = await NetworkInterface.list(
        includeLoopback: false,
      );
      for (final NetworkInterface iface in interfaces) {
        final String name = iface.name.toLowerCase();
        if (name.startsWith('tun') ||
            name.startsWith('utun') ||
            name.startsWith('ppp') ||
            name.startsWith('wg') ||
            name.startsWith('ipsec')) {
          return true;
        }
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  static int _scoreInterface(String ifaceName, String ip) {
    int score = 10;
    // iOS Personal Hotspot bridge interface (e.g., bridge100 -> 172.20.10.1)
    if (ifaceName.startsWith('bridge') || ip.startsWith('172.20.10.')) {
      score += 100;
    }
    // Android SoftAP / LocalOnlyHotspot / Wi-Fi Direct interfaces
    if (ifaceName.startsWith('ap') ||
        ifaceName.startsWith('swlan') ||
        ifaceName.startsWith('wlan1') ||
        ifaceName.startsWith('p2p') ||
        ip.startsWith('192.168.43.') ||
        ip.startsWith('192.168.49.')) {
      score += 95;
    }
    // Standard Wi-Fi interface on iOS (en0) and Android (wlan0)
    if (ifaceName == 'en0' || ifaceName == 'wlan0') {
      score += 60;
    } else if (ifaceName.startsWith('en') || ifaceName.startsWith('wlan')) {
      score += 40;
    }
    if (ip.startsWith('192.168.') || ip.startsWith('10.')) {
      score += 20;
    }
    return score;
  }
}

class _ScoredIp {
  const _ScoredIp({required this.ip, required this.score});
  final String ip;
  final int score;
}
