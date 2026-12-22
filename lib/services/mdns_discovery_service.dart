import 'dart:async';

import 'package:bonsoir/bonsoir.dart';

import '../models/pairing_payload.dart';

/// Zero-configuration LAN / Hotspot mDNS (`_camlink._tcp`) service broadcaster
/// (on Camera Host) and live scanner (on Remote Viewer).
class MdnsDiscoveryService {
  static const String serviceType = '_camlink._tcp';

  BonsoirBroadcast? _broadcast;
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _discoverySub;

  final Map<String, PairingPayload> _foundHosts = <String, PairingPayload>{};
  final StreamController<List<PairingPayload>> _hostsController =
      StreamController<List<PairingPayload>>.broadcast();

  Stream<List<PairingPayload>> get discoveredHostsStream =>
      _hostsController.stream;
  List<PairingPayload> get currentHosts => _foundHosts.values.toList();

  Future<void> startBroadcast(PairingPayload payload) async {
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
    } catch (_) {
      // mDNS broadcast may fail on restricted simulator interfaces; QR fallback always works.
    }
  }

  Future<void> stopBroadcast() async {
    try {
      if (_broadcast != null && !_broadcast!.isStopped) {
        await _broadcast!.stop();
      }
    } catch (_) {}
    _broadcast = null;
  }

  Future<void> startDiscovery() async {
    await stopDiscovery();
    _foundHosts.clear();
    _hostsController.add(const <PairingPayload>[]);

    try {
      final BonsoirDiscovery discovery = BonsoirDiscovery(
        type: serviceType,
        printLogs: false,
      );
      _discovery = discovery;
      await discovery.initialize();

      _discoverySub = discovery.eventStream?.listen(
        (BonsoirDiscoveryEvent event) {
          switch (event) {
            case BonsoirDiscoveryServiceFoundEvent():
              try {
                discovery.serviceResolver.resolveService(event.service);
              } catch (_) {}
            case BonsoirDiscoveryServiceResolvedEvent():
              _upsertResolvedService(event.service);
            case BonsoirDiscoveryServiceUpdatedEvent():
              _upsertResolvedService(event.service);
            case BonsoirDiscoveryServiceLostEvent():
              _foundHosts.remove(event.service.name);
              _hostsController.add(_foundHosts.values.toList());
            default:
              break;
          }
        },
      );

      await discovery.start();
    } catch (_) {}
  }

  void _upsertResolvedService(BonsoirService service) {
    final Map<String, String> attrs = service.attributes;
    final List<String> candidateIps = <String>[];

    final String? txtIps = attrs['ips'];
    if (txtIps != null && txtIps.isNotEmpty) {
      for (final String ip in txtIps.split(',')) {
        final String trimmed = ip.trim();
        if (trimmed.isNotEmpty && !candidateIps.contains(trimmed)) {
          candidateIps.add(trimmed);
        }
      }
    }

    for (final String addr in service.hostAddresses) {
      // Prefer IPv4 literals for direct socket URLs without zone-id ambiguity.
      if (!addr.contains(':') && !candidateIps.contains(addr)) {
        candidateIps.add(addr);
      }
    }

    if (candidateIps.isEmpty) {
      return;
    }

    _foundHosts[service.name] = PairingPayload(
      hostName: attrs['name'] ?? service.name,
      platform: attrs['plat'] ?? 'unknown',
      ips: candidateIps,
      port: service.port,
      token: attrs['tok'] ?? '',
    );
    _hostsController.add(_foundHosts.values.toList());
  }

  Future<void> stopDiscovery() async {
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
