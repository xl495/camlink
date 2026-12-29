import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../state/host_session_controller.dart';
import '../../theme/cam_tokens.dart';
import '../widgets/cam_widgets.dart';

class HostPairingSheet extends ConsumerWidget {
  const HostPairingSheet({super.key});

  String _formatToken(String token) {
    if (token.length == 8) {
      return '${token.substring(0, 4)} ${token.substring(4)}';
    }
    return token;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final HostSessionState state = ref.watch(hostSessionProvider);
    final HostSessionController controller =
        ref.read(hostSessionProvider.notifier);
    final String qrData = state.pairingPayload.toQrString();

    return Container(
      decoration: const BoxDecoration(
        color: CamColors.sheet,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: CamColors.edgeHighlight)),
      ),
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const CamSheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 8),
              child: Row(
                children: <Widget>[
                  const Expanded(
                    child: Text(
                      '让副机扫码连接',
                      style: TextStyle(
                        color: CamColors.text,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '刷新网卡地址',
                    onPressed: controller.refreshPermissionsAndNetwork,
                    icon: const Icon(
                      Icons.refresh_rounded,
                      color: CamColors.text2,
                      size: 20,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: CamColors.text2,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: <Widget>[
                  // Outdoor Zero-Data Hotspot Card
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: CamColors.surface3,
                      borderRadius: CamRadius.md,
                      border: Border.all(
                        color: state.isProgrammaticHotspotActive
                            ? CamColors.green.withValues(alpha: 0.45)
                            : CamColors.edgeStroke,
                      ),
                    ),
                    child: Column(
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Icon(
                              Icons.wifi_tethering_rounded,
                              color: state.isProgrammaticHotspotActive
                                  ? CamColors.green
                                  : CamColors.text,
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    '户外免流量热点',
                                    style: TextStyle(
                                      color: CamColors.text,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  Text(
                                    '没有 Wi-Fi 时开启，不消耗流量',
                                    style: CamText.caption,
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: state.isProgrammaticHotspotActive,
                              activeTrackColor: CamColors.green,
                              activeThumbColor: const Color(0xFFE9ECF1),
                              onChanged: (bool on) {
                                if (on) {
                                  controller.enableAndroidLocalHotspot();
                                } else {
                                  controller.disableAndroidLocalHotspot();
                                }
                              },
                            ),
                          ],
                        ),
                        if (state.isProgrammaticHotspotActive &&
                            state.hotspotSsid != null) ...<Widget>[
                          const SizedBox(height: 12),
                          const Divider(color: CamColors.line, height: 1),
                          const SizedBox(height: 10),
                          _kvInlineRow('热点名称', state.hotspotSsid ?? ''),
                          const SizedBox(height: 5),
                          _kvInlineRow('密码', state.hotspotPassword ?? ''),
                        ],
                      ],
                    ),
                  ),

                  // Crisp High-Contrast QR Box
                  Container(
                    width: 232,
                    height: 232,
                    margin: const EdgeInsets.symmetric(vertical: 18),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: CamRadius.lg,
                    ),
                    child: QrImageView(
                      data: qrData,
                      backgroundColor: Colors.white,
                    ),
                  ),

                  // 2-Column Recessed KV Readout Cards
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _recessedKvTile(
                          label: '局域网 IP',
                          value: state.primaryIp ?? '等待网络...',
                          valueColor: CamColors.text,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _recessedKvTile(
                          label: '会话验证码',
                          value: _formatToken(state.sessionToken),
                          valueColor: CamColors.amber,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _kvInlineRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        Text(label, style: CamText.caption),
        Text(value, style: CamText.mono.copyWith(color: CamColors.text)),
      ],
    );
  }

  Widget _recessedKvTile({
    required String label,
    required String value,
    required Color valueColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: CamColors.recessed,
        borderRadius: CamRadius.md,
        border: Border.all(color: const Color(0x0EFFFFFF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(label, style: CamText.micro),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: CamText.monoLg.copyWith(
                fontSize: 16.5,
                color: valueColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
