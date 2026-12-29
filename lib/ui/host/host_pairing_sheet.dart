import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../state/host_session_controller.dart';

class HostPairingSheet extends ConsumerWidget {
  const HostPairingSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final HostSessionState state = ref.watch(hostSessionProvider);
    final HostSessionController controller =
        ref.read(hostSessionProvider.notifier);
    final String qrData = state.pairingPayload.toQrString();

    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF141821),
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      padding: EdgeInsets.only(
        left: 22,
        right: 22,
        top: 14,
        bottom: MediaQuery.of(context).viewInsets.bottom + 26,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                const Expanded(
                  child: Text(
                    '双安卓扫码直连配对',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '刷新网卡地址',
                  onPressed: controller.refreshPermissionsAndNetwork,
                  icon: const Icon(
                    Icons.refresh_rounded,
                    color: Colors.white70,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // One-tap Android Zero-Data LocalOnlyHotspot
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF1D2331),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: state.isProgrammaticHotspotActive
                      ? const Color(0xFF30D158)
                      : Colors.white12,
                ),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.wifi_tethering_rounded,
                    color: state.isProgrammaticHotspotActive
                        ? const Color(0xFF30D158)
                        : const Color(0xFFFFD60A),
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          state.isProgrammaticHotspotActive
                              ? '户外免流量本地热点已开启'
                              : '户外无 Wi-Fi？一键开启免流量热点',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          state.isProgrammaticHotspotActive
                              ? 'SSID: ${state.hotspotSsid}   密码: ${state.hotspotPassword}'
                              : '零流量消耗，另一台安卓扫码自动连网并锁定直连通道',
                          style: const TextStyle(
                            color: Color(0xFF98A0B3),
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: state.isProgrammaticHotspotActive
                          ? Colors.white12
                          : const Color(0xFFFFD60A),
                      foregroundColor: state.isProgrammaticHotspotActive
                          ? Colors.white
                          : Colors.black,
                    ),
                    onPressed: state.isProgrammaticHotspotActive
                        ? controller.disableAndroidLocalHotspot
                        : controller.enableAndroidLocalHotspot,
                    child: Text(
                      state.isProgrammaticHotspotActive ? '关闭' : '一键开启',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: QrImageView(
                data: qrData,
                size: 215,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              state.hotspotSsid != null && state.hotspotSsid!.isNotEmpty
                  ? '已内嵌热点 "${state.hotspotSsid}" — 副机扫码将自动连入热点并打开实时画面'
                  : '用另一台安卓手机打开「我要监看」扫描上方二维码即可秒连',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFFFFD60A),
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.black38,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '本机监听地址: ${state.localIps.isEmpty ? "等待连入 Wi-Fi 或开启热点..." : state.localIps.map((String ip) => "$ip:${state.serverPort}").join("  |  ")}',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      fontFamily: 'monospace',
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '会话验证码: ${state.sessionToken}   •   当前已连接副机: ${state.connectedViewers} 台',
                    style: const TextStyle(
                      color: Color(0xFF98A0B3),
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
