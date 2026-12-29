import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../models/pairing_payload.dart';
import '../../services/viewer_client_service.dart';
import '../../state/viewer_session_controller.dart';
import '../../theme/cam_tokens.dart';
import '../widgets/cam_widgets.dart';
import 'viewer_monitor_screen.dart';

class ViewerConnectScreen extends ConsumerStatefulWidget {
  const ViewerConnectScreen({super.key});

  @override
  ConsumerState<ViewerConnectScreen> createState() =>
      _ViewerConnectScreenState();
}

class _ViewerConnectScreenState extends ConsumerState<ViewerConnectScreen>
    with SingleTickerProviderStateMixin {
  final MobileScannerController _scannerController = MobileScannerController();
  late final AnimationController _laserCtrl;
  bool _isConnecting = false;
  bool _scanHit = false;

  @override
  void initState() {
    super.initState();
    _laserCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _laserCtrl.dispose();
    _scannerController.dispose();
    super.dispose();
  }

  Future<void> _handlePairingPayload(
    PairingPayload payload, {
    bool skipHotspotJoin = false,
  }) async {
    if (_isConnecting) return;
    setState(() {
      _isConnecting = true;
      _scanHit = true;
    });
    await _scannerController.stop();

    final ViewerSessionController controller =
        ref.read(viewerSessionProvider.notifier);
    final bool ok = await controller.connectWithPayload(
      payload,
      skipHotspotJoin: skipHotspotJoin,
    );

    if (!mounted) return;
    setState(() {
      _isConnecting = false;
      if (!ok) _scanHit = false;
    });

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

  void _openManualIpSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ManualIpBottomSheet(
        onConnect: (String ip, String token) async {
          setState(() => _isConnecting = true);
          await _scannerController.stop();
          final bool ok = await ref
              .read(viewerSessionProvider.notifier)
              .connectManualIp(ip: ip, token: token);
          if (!mounted) return;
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
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ViewerSessionState state = ref.watch(viewerSessionProvider);
    final ViewerSessionController controller =
        ref.read(viewerSessionProvider.notifier);

    return Scaffold(
      backgroundColor: CamColors.bg,
      body: Stack(
        children: <Widget>[
          // Upper Live QR Camera Feed
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            bottom: 330,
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
                // Top & bottom cinema scrim gradient
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        Color(0xCC07090D),
                        Colors.transparent,
                        Colors.transparent,
                        CamColors.bg,
                      ],
                      stops: <double>[0.0, 0.28, 0.78, 1.0],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Foreground Header + Laser Finder + Bottom Discovery Sheet
          SafeArea(
            child: Column(
              children: <Widget>[
                // Header
                SizedBox(
                  height: 56,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6, right: 16),
                    child: Row(
                      children: <Widget>[
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(
                            Icons.chevron_left_rounded,
                            color: CamColors.text,
                            size: 28,
                          ),
                        ),
                        const Expanded(
                          child: Text(
                            '连接拍摄主机',
                            style: TextStyle(
                              color: CamColors.text,
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        CamHudGlass(
                          height: 34,
                          onTap: _openManualIpSheet,
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                Icons.keyboard_alt_outlined,
                                size: 15,
                                color: CamColors.text,
                              ),
                              SizedBox(width: 6),
                              Text('手动 IP', style: CamText.label),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Amber Corner Bracket + Laser Sweep Viewfinder
                Expanded(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        SizedBox(
                          width: 224,
                          height: 224,
                          child: Stack(
                            children: <Widget>[
                              CustomPaint(
                                size: const Size(224, 224),
                                painter: _ScannerCornerPainter(
                                  color: _scanHit
                                      ? CamColors.green
                                      : CamColors.amber,
                                ),
                              ),
                              if (!_scanHit)
                                AnimatedBuilder(
                                  animation: _laserCtrl,
                                  builder: (_, _) {
                                    final double top =
                                        16 + _laserCtrl.value * 188;
                                    return Positioned(
                                      left: 14,
                                      right: 14,
                                      top: top,
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          Container(
                                            height: 2.2,
                                            decoration: BoxDecoration(
                                              color: CamColors.amber,
                                              borderRadius:
                                                  BorderRadius.circular(1),
                                              boxShadow: const <BoxShadow>[
                                                BoxShadow(
                                                  color: Color(0xB3FFD60A),
                                                  blurRadius: 12,
                                                  spreadRadius: 1,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              if (_isConnecting)
                                Container(
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    borderRadius: CamRadius.lg,
                                  ),
                                  alignment: Alignment.center,
                                  child: const CircularProgressIndicator(
                                    color: CamColors.green,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _statusLabel(state.phase),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFFC3C9D4),
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Bottom Rounded Discovery Sheet with Spinning Radar
                Container(
                  height: 360,
                  width: double.infinity,
                  decoration: const BoxDecoration(
                    color: CamColors.sheet,
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(28)),
                    border:
                        Border(top: BorderSide(color: CamColors.edgeHighlight)),
                  ),
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const CamRadarSweep(size: 52),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                const Text(
                                  '自动发现的拍摄主机',
                                  style: CamText.title,
                                ),
                                Text(
                                  state.discoveredHosts.isEmpty
                                      ? '正在搜索同一 Wi-Fi 或热点'
                                      : '已发现 ${state.discoveredHosts.length} 台附近主机，点右侧秒连',
                                  style: CamText.caption,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: '重新扫描附近主机',
                            onPressed: controller.refreshNearbyDiscovery,
                            icon: const Icon(
                              Icons.refresh_rounded,
                              color: CamColors.text2,
                              size: 20,
                            ),
                          ),
                        ],
                      ),
                      if (state.errorMessage != null) ...<Widget>[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: CamColors.red.withValues(alpha: 0.13),
                            borderRadius: CamRadius.md,
                            border: Border.all(
                              color: CamColors.red.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                state.errorMessage!,
                                style: const TextStyle(
                                  color: CamColors.text,
                                  fontSize: 12,
                                  height: 1.45,
                                ),
                              ),
                              if (state.pendingPayload != null)
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    style: TextButton.styleFrom(
                                      foregroundColor: CamColors.amber,
                                    ),
                                    onPressed: () => _handlePairingPayload(
                                      state.pendingPayload!,
                                      skipHotspotJoin: true,
                                    ),
                                    icon: const Icon(
                                      Icons.bolt_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('已连上该热点，立即重连'),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Expanded(
                        child: state.discoveredHosts.isEmpty
                            ? const Center(
                                child: Text(
                                  '没有找到？确认两台手机在同一 Wi-Fi 或主机热点下\n户外无 Wi-Fi 请直接扫描主机配对码',
                                  textAlign: TextAlign.center,
                                  style: CamText.micro,
                                ),
                              )
                            : ListView.separated(
                                itemCount: state.discoveredHosts.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 10),
                                itemBuilder: (_, int index) {
                                  final PairingPayload host =
                                      state.discoveredHosts[index];
                                  return Container(
                                    padding: const EdgeInsets.fromLTRB(
                                      14,
                                      11,
                                      11,
                                      11,
                                    ),
                                    decoration: BoxDecoration(
                                      color: CamColors.surface3,
                                      borderRadius: CamRadius.md,
                                      border: Border.all(
                                        color: CamColors.edgeStroke,
                                      ),
                                    ),
                                    child: Row(
                                      children: <Widget>[
                                        Container(
                                          width: 40,
                                          height: 40,
                                          decoration: BoxDecoration(
                                            color: CamColors.green
                                                .withValues(alpha: 0.14),
                                            borderRadius:
                                                BorderRadius.circular(11),
                                          ),
                                          child: const Icon(
                                            Icons.camera_alt_rounded,
                                            color: CamColors.green,
                                            size: 20,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: <Widget>[
                                              Text(
                                                host.hostName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: CamText.body.copyWith(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              Text(
                                                '${host.primaryIp}:${host.port}',
                                                style: CamText.mono,
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        SizedBox(
                                          height: 42,
                                          width: 76,
                                          child: FilledButton(
                                            style: FilledButton.styleFrom(
                                              backgroundColor: CamColors.amber,
                                              foregroundColor:
                                                  CamColors.onAmber,
                                              padding: EdgeInsets.zero,
                                              shape:
                                                  const RoundedRectangleBorder(
                                                borderRadius: CamRadius.sm,
                                              ),
                                            ),
                                            onPressed: () =>
                                                _handlePairingPayload(
                                              host,
                                              skipHotspotJoin: true,
                                            ),
                                            child: const Text(
                                              '秒连',
                                              style: TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _statusLabel(ViewerConnectionPhase phase) {
    return switch (phase) {
      ViewerConnectionPhase.joiningHotspot => '正在自动接入主机免流量热点...',
      ViewerConnectionPhase.probingHost => '正在并发探测最快直连通道...',
      ViewerConnectionPhase.connected => '已连接！正在进入实时监看器...',
      _ => '将主机上的配对码放入框内（户外自动连热点）',
    };
  }
}

class _ScannerCornerPainter extends CustomPainter {
  const _ScannerCornerPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;

    const double len = 36;
    const double r = 18;
    final double w = size.width;
    final double h = size.height;

    final Path path = Path()
      // Top-left
      ..moveTo(0, len)
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..lineTo(len, 0)
      // Top-right
      ..moveTo(w - len, 0)
      ..lineTo(w - r, 0)
      ..quadraticBezierTo(w, 0, w, r)
      ..lineTo(w, len)
      // Bottom-right
      ..moveTo(w, h - len)
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(w - len, h)
      // Bottom-left
      ..moveTo(len, h)
      ..lineTo(r, h)
      ..quadraticBezierTo(0, h, 0, h - r)
      ..lineTo(0, h - len);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _ScannerCornerPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _ManualIpBottomSheet extends StatefulWidget {
  const _ManualIpBottomSheet({required this.onConnect});
  final Future<void> Function(String ip, String token) onConnect;

  @override
  State<_ManualIpBottomSheet> createState() => _ManualIpBottomSheetState();
}

class _ManualIpBottomSheetState extends State<_ManualIpBottomSheet> {
  final TextEditingController _ipCtrl = TextEditingController();
  final TextEditingController _tokenCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ipCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final String ip = _ipCtrl.text.trim();
    final String token = _tokenCtrl.text.replaceAll(' ', '').trim();
    if (ip.isEmpty) {
      setState(() => _error = '请输入主机局域网 IP（如 192.168.1.23）');
      return;
    }
    Navigator.of(context).pop();
    widget.onConnect(ip, token);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: CamColors.sheet,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: CamColors.edgeHighlight)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.of(context).viewInsets.bottom + 28,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const CamSheetHandle(),
          Row(
            children: <Widget>[
              const Expanded(
                child: Text(
                  '手动输入 IP',
                  style: TextStyle(
                    color: CamColors.text,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded, color: CamColors.text2),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text('主机局域网 IP', style: CamText.label),
          const SizedBox(height: 7),
          TextField(
            controller: _ipCtrl,
            keyboardType: TextInputType.number,
            style: CamText.monoLg.copyWith(fontSize: 17),
            decoration: _inputDeco('192.168.1.23'),
          ),
          const SizedBox(height: 14),
          const Text('8 位会话验证码', style: CamText.label),
          const SizedBox(height: 7),
          TextField(
            controller: _tokenCtrl,
            style: CamText.monoLg.copyWith(fontSize: 17),
            decoration: _inputDeco('例如 a1b2c3d4'),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: const TextStyle(color: CamColors.redSoftText, fontSize: 12),
            ),
          ],
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: CamColors.amber,
                foregroundColor: CamColors.onAmber,
                shape: const RoundedRectangleBorder(borderRadius: CamRadius.md),
              ),
              onPressed: _submit,
              child: const Text('连接主机', style: CamText.button),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDeco(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: CamText.monoLg.copyWith(fontSize: 17, color: CamColors.text3),
      filled: true,
      fillColor: CamColors.recessed,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: CamRadius.md,
        borderSide: const BorderSide(color: Color(0x17FFFFFF)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: CamRadius.md,
        borderSide: const BorderSide(color: CamColors.amber, width: 1.5),
      ),
    );
  }
}
