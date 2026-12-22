import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../models/pairing_payload.dart';
import '../../services/viewer_client_service.dart';
import '../../state/viewer_session_controller.dart';
import 'viewer_monitor_screen.dart';

class ViewerConnectScreen extends ConsumerStatefulWidget {
  const ViewerConnectScreen({super.key});

  @override
  ConsumerState<ViewerConnectScreen> createState() =>
      _ViewerConnectScreenState();
}

class _ViewerConnectScreenState extends ConsumerState<ViewerConnectScreen> {
  final MobileScannerController _scannerController = MobileScannerController();
  final TextEditingController _manualIpCtrl = TextEditingController();
  final TextEditingController _manualTokenCtrl = TextEditingController();
  bool _isConnecting = false;

  @override
  void dispose() {
    _scannerController.dispose();
    _manualIpCtrl.dispose();
    _manualTokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _handlePairingPayload(
    PairingPayload payload, {
    bool skipHotspotJoin = false,
  }) async {
    if (_isConnecting) {
      return;
    }
    setState(() => _isConnecting = true);
    await _scannerController.stop();

    final ViewerSessionController controller =
        ref.read(viewerSessionProvider.notifier);
    final bool ok = await controller.connectWithPayload(
      payload,
      skipHotspotJoin: skipHotspotJoin,
    );

    if (!mounted) {
      return;
    }
    setState(() => _isConnecting = false);

    if (ok) {
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => const ViewerMonitorScreen(),
        ),
      );
    } else {
      await _scannerController.start();
    }
  }

  void _showManualIpDialog() {
    showDialog<void>(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          backgroundColor: const Color(0xFF171C26),
          title: const Text(
            '手动输入主机地址直连',
            style: TextStyle(color: Colors.white, fontSize: 17),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(
                controller: _manualIpCtrl,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: '主机 IP (例如 172.20.10.1 或 192.168.43.1)',
                  labelStyle: TextStyle(color: Colors.white60, fontSize: 12.5),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _manualTokenCtrl,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: '会话验证码 (配对码下方 8 位字符)',
                  labelStyle: TextStyle(color: Colors.white60, fontSize: 12.5),
                ),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                final String rawIp = _manualIpCtrl.text.trim();
                if (rawIp.isEmpty) {
                  return;
                }
                Navigator.of(ctx).pop();
                setState(() => _isConnecting = true);
                final bool ok = await ref
                    .read(viewerSessionProvider.notifier)
                    .connectManualIp(
                      ip: rawIp,
                      token: _manualTokenCtrl.text.trim(),
                    );
                if (!mounted) return;
                setState(() => _isConnecting = false);
                if (ok) {
                  await Navigator.of(context).pushReplacement(
                    MaterialPageRoute<void>(
                      builder: (_) => const ViewerMonitorScreen(),
                    ),
                  );
                }
              },
              child: const Text('立即连接'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ViewerSessionState state = ref.watch(viewerSessionProvider);
    final ViewerSessionController controller =
        ref.read(viewerSessionProvider.notifier);

    return Scaffold(
      backgroundColor: const Color(0xFF0A0C10),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0C10),
        foregroundColor: Colors.white,
        title: const Text(
          '连接拍摄主机',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
        ),
        actions: <Widget>[
          TextButton.icon(
            onPressed: _showManualIpDialog,
            icon: const Icon(Icons.lan_rounded, size: 18),
            label: const Text('手动 IP'),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          // Live QR Scanner Box
          Expanded(
            flex: 6,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    MobileScanner(
                      controller: _scannerController,
                      onDetect: (BarcodeCapture capture) {
                        if (_isConnecting) return;
                        for (final Barcode barcode in capture.barcodes) {
                          final String? raw = barcode.rawValue;
                          if (raw == null) continue;
                          final PairingPayload? parsed =
                              PairingPayload.tryParseQr(raw);
                          if (parsed != null) {
                            _handlePairingPayload(parsed);
                            break;
                          }
                        }
                      },
                    ),
                    // Framing corner overlay
                    Center(
                      child: Container(
                        width: 220,
                        height: 220,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: const Color(0xFF30D158),
                            width: 2.5,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: 14,
                      left: 16,
                      right: 16,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          _statusLabel(state.phase),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    if (_isConnecting)
                      Container(
                        color: Colors.black54,
                        alignment: Alignment.center,
                        child: const CircularProgressIndicator(
                          color: Color(0xFF30D158),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (state.errorMessage != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFF453A).withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFF453A)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      state.errorMessage!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                      ),
                    ),
                    if (state.pendingPayload != null)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () => _handlePairingPayload(
                            state.pendingPayload!,
                            skipHotspotJoin: true,
                          ),
                          icon: const Icon(Icons.bolt_rounded, size: 16),
                          label: const Text('已连上该热点，点此立即进画面'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          // Nearby Auto-Discovered mDNS Hosts
          Expanded(
            flex: 4,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
              decoration: const BoxDecoration(
                color: Color(0xFF141821),
                borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(
                        Icons.radar_rounded,
                        color: Color(0xFF30D158),
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          '同 Wi-Fi / 热点内自动发现的拍摄端',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: controller.refreshNearbyDiscovery,
                        icon: const Icon(
                          Icons.refresh_rounded,
                          color: Colors.white60,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: state.discoveredHosts.isEmpty
                        ? const Center(
                            child: Text(
                              '正在搜索附近拍摄主机...\n若在户外未连同一网络，请直接扫描主机屏幕上的二维码',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Color(0xFF8E96A8),
                                fontSize: 12.5,
                                height: 1.5,
                              ),
                            ),
                          )
                        : ListView.separated(
                            itemCount: state.discoveredHosts.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (BuildContext context, int index) {
                              final PairingPayload host =
                                  state.discoveredHosts[index];
                              return ListTile(
                                tileColor: const Color(0xFF1D2331),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                leading: const CircleAvatar(
                                  backgroundColor: Color(0xFF26352C),
                                  child: Icon(
                                    Icons.camera_alt_rounded,
                                    color: Color(0xFF30D158),
                                  ),
                                ),
                                title: Text(
                                  host.hostName,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                                subtitle: Text(
                                  '${host.platform} • ${host.primaryIp}:${host.port}',
                                  style: const TextStyle(
                                    color: Colors.white60,
                                    fontSize: 12,
                                  ),
                                ),
                                trailing: FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF30D158),
                                    foregroundColor: Colors.black,
                                  ),
                                  onPressed: () => _handlePairingPayload(
                                    host,
                                    skipHotspotJoin: true,
                                  ),
                                  child: const Text(
                                    '秒连',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _statusLabel(ViewerConnectionPhase phase) {
    return switch (phase) {
      ViewerConnectionPhase.joiningHotspot => '正在自动接入拍摄端免流量直连热点...',
      ViewerConnectionPhase.probingHost => '正在探测最快直连通道并握手...',
      ViewerConnectionPhase.connected => '已连接！正在进入实时取景器...',
      _ => '将取景框对准拍摄端手机的配对二维码（自动连热点并进画面）',
    };
  }
}
