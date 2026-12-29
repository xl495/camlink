import 'dart:async';
import 'dart:convert';

import 'package:bonsoir/bonsoir.dart';
import 'package:http/http.dart' as http;

import '../models/pairing_payload.dart';
import 'network_utils.dart';

/// Zero-configuration LAN / Hotspot mDNS (`_camlink._tcp`) service broadcaster
/// (on Camera Host) and live scanner (on Remote Viewer).
///
/// Hardened for Android `NsdManager`:
/// - Skips redundant broadcast restarts when IP/port/token are unchanged so
///   Android never creates `(1)`, `(2)`, `(3)` name-collision duplicates.
/// - Filters out this phone's own local IPv4 addresses so a Viewer never
///   discovers itself.
/// - Deduplicates discovered hosts strictly by `primaryIp:port`.
/// - Performs a fast `/health` liveness probe before surfacing a host so stale
///   Android mDNS cache entries disappear immediately.
class MdnsDiscoveryService {
  static const String serviceType = '_camlink._tcp';

  BonsoirBroadcast? _broadcast;
  String? _activeBroadcastSignature;
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _discoverySub;

  /// Keyed by canonical endpoint (`$primaryIp:$port`) to guarantee zero duplicates.
  final Map<String, PairingPayload> _foundHosts = <String, PairingPayload>{};

  /// Tracks which mDNS service names currently back each endpoint key.
  final Map<String, Set<String>> _endpointServiceNames =
      <String, Set<String>>{};

  Set<String> _selfIps = <String>{};
  int _discoveryGeneration = 0;

  final StreamController<List<PairingPayload>> _hostsController =
      StreamController<List<PairingPayload>>.broadcast();

  Stream<List<PairingPayload>> get discoveredHostsStream =>
      _hostsController.stream;
  List<PairingPayload> get currentHosts => _foundHosts.values.toList();

  Future<void> startBroadcast(PairingPayload payload) async {
    final String signature =
        '${payload.hostName}|${payload.ips.join(',')}|${payload.port}|${payload.token}';
    if (_broadcast != null &&
        !_broadcast!.isStopped &&
        _activeBroadcastSignature == signature) {
      // Identical payload already being broadcast — skip restart so Android
      // NsdManager doesn't spawn "(1)", "(2)" collision ghosts.
      return;
    }

    await stopBroadcast();
    try {
      final BonsoirService service = BonsoirService(
        name: 'CamLink-${payload.hostName}',
        type: serviceType,
        port: payload.port,
        attributes: <String, String>{
          'name': payload.hostName,
          'plat': payload.platform,
          'ips': payload.ips.join(','),
          'tok': payload.token,
        },
      );
      _broadcast = BonsoirBroadcast(service: service, printLogs: false);
      await _broadcast!.initialize();
      await _broadcast!.start();
      _activeBroadcastSignature = signature;
    } catch (_) {
      _activeBroadcastSignature = null;
    }
  }

  Future<void> stopBroadcast() async {
    _activeBroadcastSignature = null;
    try {
      if (_broadcast != null && !_broadcast!.isStopped) {
        await _broadcast!.stop();
      }
    } catch (_) {}
    _broadcast = null;
  }

  Future<void> startDiscovery() async {
    await stopDiscovery();
    final int gen = ++_discoveryGeneration;
    _foundHosts.clear();
    _endpointServiceNames.clear();
    _hostsController.add(const <PairingPayload>[]);

    _selfIps = (await NetworkUtils.listLocalIpv4Addresses()).toSet();

    try {
      final BonsoirDiscovery discovery = BonsoirDiscovery(
        type: serviceType,
        printLogs: false,
      );
      _discovery = discovery;
      await discovery.initialize();

      _discoverySub = discovery.eventStream?.listen(
        (BonsoirDiscoveryEvent event) {
          if (gen != _discoveryGeneration) return;
          switch (event) {
            case BonsoirDiscoveryServiceFoundEvent():
              try {
                discovery.serviceResolver.resolveService(event.service);
              } catch (_) {}
            case BonsoirDiscoveryServiceResolvedEvent():
              unawaited(_upsertResolvedService(event.service, gen));
            case BonsoirDiscoveryServiceUpdatedEvent():
              unawaited(_upsertResolvedService(event.service, gen));
            case BonsoirDiscoveryServiceLostEvent():
              _handleServiceLost(event.service.name);
            default:
              break;
          }
        },
      );

      await discovery.start();
    } catch (_) {}
  }

  /// Pure helper exposed for unit testing endpoint deduplication & self-IP filtering.
  static PairingPayload? buildNormalizedPayload({
    required String rawServiceName,
    required int port,
    required Map<String, String> attributes,
    required List<String> hostAddresses,
    required Set<String> selfIps,
  }) {
    final List<String> candidateIps = <String>[];

    final String? txtIps = attributes['ips'];
    if (txtIps != null && txtIps.isNotEmpty) {
      for (final String ip in txtIps.split(',')) {
        final String trimmed = ip.trim();
        if (trimmed.isNotEmpty && !candidateIps.contains(trimmed)) {
          candidateIps.add(trimmed);
        }
      }
    }

    for (final String addr in hostAddresses) {
      if (!addr.contains(':') && !candidateIps.contains(addr)) {
        candidateIps.add(addr);
      }
    }

    // Remove this device's own IPv4 addresses so Viewer never discovers itself!
    candidateIps.removeWhere(selfIps.contains);
    if (candidateIps.isEmpty) {
      return null;
    }

    return PairingPayload(
      hostName: attributes['name'] ?? rawServiceName,
      platform: attributes['plat'] ?? 'Android',
      ips: candidateIps,
      port: port,
      token: attributes['tok'] ?? '',
    );
  }

  Future<void> _upsertResolvedService(
    BonsoirService service,
    int generation,
  ) async {
    final PairingPayload? payload = buildNormalizedPayload(
      rawServiceName: service.name,
      port: service.port,
      attributes: service.attributes,
      hostAddresses: service.hostAddresses,
      selfIps: _selfIps,
    );
    if (payload == null) {
      return;
    }

    // Quick /health check filters out zombie mDNS records cached by Android NsdManager
    // after a Host has already closed or navigated away.
    final bool alive = await _isHostAlive(payload.primaryIp, payload.port);
    if (!alive || generation != _discoveryGeneration) {
      return;
    }

    final String endpointKey = '${payload.primaryIp}:${payload.port}';
    _endpointServiceNames
        .putIfAbsent(endpointKey, () => <String>{})
        .add(service.name);

    _foundHosts[endpointKey] = payload;
    _hostsController.add(_foundHosts.values.toList());
  }

  Future<bool> _isHostAlive(String ip, int port) async {
    try {
      final http.Response resp = await http
          .get(Uri.parse('http://$ip:$port/health'))
          .timeout(const Duration(milliseconds: 1200));
      if (resp.statusCode == 200) {
        final Map<String, dynamic> body =
            jsonDecode(resp.body) as Map<String, dynamic>;
        return body['app'] == 'camlink';
      }
    } catch (_) {}
    return false;
  }

  void _handleServiceLost(String serviceName) {
    final List<String> keysToRemove = <String>[];
    _endpointServiceNames.forEach((String key, Set<String> names) {
      names.remove(serviceName);
      if (names.isEmpty) {
        keysToRemove.add(key);
      }
    });
    if (keysToRemove.isEmpty) return;

    for (final String key in keysToRemove) {
      _endpointServiceNames.remove(key);
      _foundHosts.remove(key);
    }
    _hostsController.add(_foundHosts.values.toList());
  }

  Future<void> stopDiscovery() async {
    _discoveryGeneration += 1;
    await _discoverySub?.cancel();
    _discoverySub = null;
    try {
      if (_discovery != null && !_discovery!.isStopped) {
        await _discovery!.stop();
      }
    } catch (_) {}
    _discovery = null;
  }

  Future<void> dispose() async {
    await stopBroadcast();
    await stopDiscovery();
    await _hostsController.close();
  }
}
