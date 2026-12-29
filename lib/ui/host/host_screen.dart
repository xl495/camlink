import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/host_screen_info.dart';
import '../../state/host_session_controller.dart';
import 'host_pairing_sheet.dart';
import 'host_whitelist_sheet.dart';

class HostScreen extends ConsumerStatefulWidget {
  const HostScreen({super.key});

  @override
  ConsumerState<HostScreen> createState() => _HostScreenState();
}

class _HostScreenState extends ConsumerState<HostScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(hostSessionProvider.notifier).refreshPermissionsAndNetwork();
    }
  }

  void _openPairingSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const HostPairingSheet(),
    );
  }

  void _openWhitelistSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const HostWhitelistSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final HostSessionState state = ref.watch(hostSessionProvider);
    final HostSessionController controller =
        ref.read(hostSessionProvider.notifier);
    final HostScreenInfo info = state.screenInfo;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0C10),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0C10),
        foregroundColor: Colors.white,
        title: const Text(
          '📸 拍照主机控制台',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ActionChip(
              backgroundColor: state.connectedViewers > 0
                  ? const Color(0xFF30D158).withValues(alpha: 0.2)
                  : const Color(0xFFFFD60A).withValues(alpha: 0.2),
              side: BorderSide(
                color: state.connectedViewers > 0
                    ? const Color(0xFF30D158)
                    : const Color(0xFFFFD60A),
              ),
              avatar: Icon(
                state.connectedViewers > 0
                    ? Icons.sensors_rounded
                    : Icons.qr_code_2_rounded,
                size: 16,
                color: state.connectedViewers > 0
                    ? const Color(0xFF30D158)
                    : const Color(0xFFFFD60A),
              ),
              label: Text(
                state.connectedViewers > 0
                    ? '已连 ${state.connectedViewers} 台副机'
                    : '展示配对码',
                style: TextStyle(
                  color: state.connectedViewers > 0
                      ? const Color(0xFF30D158)
                      : const Color(0xFFFFD60A),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onPressed: _openPairingSheet,
            ),
          ),
        ],
      ),
      body: state.isInitializing
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFFFFD60A)),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
              children: <Widget>[
                if (state.hasActiveVpn) ...<Widget>[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFD60A).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFFFFD60A).withValues(alpha: 0.6),
                      ),
                    ),
                    child: const Row(
                      children: <Widget>[
                        Icon(
                          Icons.vpn_key_off_rounded,
                          color: Color(0xFFFFD60A),
                          size: 20,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '检测到本机正在运行 VPN/代理软件，同 Wi-Fi 直连若受阻请暂时关闭代理，或开启「免流量本地热点」直连。',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                _buildHeroCastCard(state, info, controller),
                const SizedBox(height: 16),
                _buildWhitelistPrivacyCard(state, info, controller),
                const SizedBox(height: 16),
                _buildPcWebcamCard(state, controller),
                const SizedBox(height: 16),
                _buildPermissionsChecklistCard(info, controller),
                const SizedBox(height: 16),
                _buildQualityAndHotspotCard(state, info, controller),
                if (state.errorMessage != null) ...<Widget>[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF453A).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFFF453A)),
                    ),
                    child: Text(
                      state.errorMessage!,
                      style: const TextStyle(color: Colors.white, fontSize: 12.5),
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _buildHeroCastCard(
    HostSessionState state,
    HostScreenInfo info,
    HostSessionController controller,
  ) {
    final bool casting = info.isCasting;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: casting
              ? const <Color>[Color(0xFF132A1E), Color(0xFF101820)]
              : const <Color>[Color(0xFF1B1F2B), Color(0xFF121620)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: casting
              ? const Color(0xFF30D158).withValues(alpha: 0.6)
              : const Color(0xFFFFD60A).withValues(alpha: 0.35),
          width: 1.3,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                casting ? Icons.cast_connected_rounded : Icons.cast_rounded,
                color: casting
                    ? const Color(0xFF30D158)
                    : const Color(0xFFFFD60A),
                size: 28,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      casting ? '原相机投屏运行中' : '准备投屏系统原相机',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      casting
                          ? '已连接 ${state.connectedViewers} 台副机 • 已同步 ${state.syncedPhotoCount} 张原相机成片'
                          : '100% 保留系统原相机的人像、滤镜、夜景与多摄专业设置',
                      style: const TextStyle(
                        color: Color(0xFF98A0B3),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (!casting)
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFFD60A),
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                onPressed: () => controller.startScreenCast(openCamera: true),
                icon: const Icon(Icons.play_arrow_rounded, size: 24),
                label: const Text(
                  '开启投屏并打开系统原相机',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                ),
              ),
            )
          else
            Row(
              children: <Widget>[
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF30D158),
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: controller.openSystemCamera,
                      icon: const Icon(Icons.camera_alt_rounded),
                      label: const Text(
                        '切回原相机',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  height: 48,
                  child: FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFFF453A).withValues(alpha: 0.2),
                      foregroundColor: const Color(0xFFFF453A),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: controller.stopScreenCast,
                    icon: const Icon(Icons.stop_rounded),
                    label: const Text(
                      '停止投屏',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white24),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _openPairingSheet,
                  icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                  label: Text(
                    state.isProgrammaticHotspotActive
                        ? '免流量热点已开 (查看二维码)'
                        : '配对二维码 / 户外热点',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWhitelistPrivacyCard(
    HostSessionState state,
    HostScreenInfo info,
    HostSessionController controller,
  ) {
    final List<String> allowedNames = state.installedApps
        .where((a) => state.whitelistedPackages.contains(a.packageName))
        .map((a) => a.label)
        .take(5)
        .toList();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF141821),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: info.whitelistEnabled
              ? const Color(0xFF30D158).withValues(alpha: 0.4)
              : Colors.white12,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.shield_rounded,
                color: Color(0xFF30D158),
                size: 22,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  '白名单应用隐私保护',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Switch(
                value: info.whitelistEnabled,
                activeThumbColor: const Color(0xFF30D158),
                onChanged: controller.setWhitelistEnabled,
              ),
            ],
          ),
          const Text(
            '开启后，只有下方白名单内的相机 App 才会投屏；切到微信、相册或桌面时副机自动黑屏并锁定远程触控，防止隐私外泄。',
            style: TextStyle(
              color: Color(0xFF98A0B3),
              fontSize: 12,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: <Widget>[
              for (final String name in allowedNames)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF30D158).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '✓ $name',
                    style: const TextStyle(
                      color: Color(0xFF30D158),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              if (state.whitelistedPackages.length > allowedNames.length)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white10,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '+${state.whitelistedPackages.length - allowedNames.length} 个应用',
                    style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF1E2636),
                foregroundColor: Colors.white,
              ),
              onPressed: _openWhitelistSheet,
              icon: const Icon(Icons.checklist_rounded, size: 18),
              label: Text(
                '管理白名单应用（已选 ${state.whitelistedPackages.length} 个）',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionsChecklistCard(
    HostScreenInfo info,
    HostSessionController controller,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF141821),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            '推荐系统权限自检（一次授权长期生效）',
            style: TextStyle(
              color: Colors.white,
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          _permRow(
            title: '无障碍服务（远程触控原相机 + 白名单监测）',
            subtitle: info.accessibilityEnabled
                ? '已开启：副机可直接点按原相机，且切出白名单自动黑屏'
                : '未开启：请去无障碍列表开启「CamLink 原相机遥控与白名单保护」',
            granted: info.accessibilityEnabled,
            onTap: controller.openAccessibilitySettings,
          ),
          const Divider(color: Colors.white10, height: 18),
          _permRow(
            title: '悬浮窗权限（构图框 & 机位提示浮在原相机上方）',
            subtitle: info.overlayEnabled
                ? '已开启：副机画的站位框、箭头和倒计时会直接浮在原相机上'
                : '未开启：点击授权悬浮显示在其它应用上层',
            granted: info.overlayEnabled,
            onTap: controller.openOverlaySettings,
          ),
          const Divider(color: Colors.white10, height: 18),
          _permRow(
            title: '系统相册权限（原相机拍完自动同步给副机）',
            subtitle: info.gallerySyncEnabled
                ? '已开启：原相机刚出片即刻传预览图到副机检查表情'
                : '未开启：点击授权读取系统新拍摄照片',
            granted: info.gallerySyncEnabled,
            onTap: controller.requestGalleryPermission,
          ),
        ],
      ),
    );
  }

  Widget _permRow({
    required String title,
    required String subtitle,
    required bool granted,
    required VoidCallback onTap,
  }) {
    return Row(
      children: <Widget>[
        Icon(
          granted ? Icons.check_circle_rounded : Icons.error_outline_rounded,
          color: granted ? const Color(0xFF30D158) : const Color(0xFFFFD60A),
          size: 22,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  color: Color(0xFF98A0B3),
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        TextButton(
          onPressed: onTap,
          child: Text(
            granted ? '已就绪' : '去开启',
            style: TextStyle(
              color: granted ? const Color(0xFF30D158) : const Color(0xFFFFD60A),
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildQualityAndHotspotCard(
    HostSessionState state,
    HostScreenInfo info,
    HostSessionController controller,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF141821),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            '投屏清晰度档位',
            style: TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          SegmentedButton<StreamQualityPreset>(
            segments: StreamQualityPreset.values
                .map(
                  (StreamQualityPreset p) => ButtonSegment<StreamQualityPreset>(
                    value: p,
                    label: Text(
                      p.label,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                )
                .toList(),
            selected: <StreamQualityPreset>{info.qualityPreset},
            onSelectionChanged: (Set<StreamQualityPreset> set) {
              if (set.isNotEmpty) {
                controller.setQualityPreset(set.first);
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildPcWebcamCard(
    HostSessionState state,
    HostSessionController controller,
  ) {
    final String pcUrl = state.pcMonitorUrl;
    final String obsUrl = state.obsMjpegUrl;

    void copyUrl(String url, String label) {
      if (url.isEmpty) return;
      Clipboard.setData(ClipboardData(text: url));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已复制 $label：$url'),
          duration: const Duration(seconds: 2),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF141821),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFF64D2FF).withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.computer_rounded,
                color: Color(0xFF64D2FF),
                size: 22,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  '💻 电脑网页测试 / 无线摄像头模式',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '刷新电脑访问地址',
                onPressed: controller.refreshPermissionsAndNetwork,
                icon: const Icon(
                  Icons.refresh_rounded,
                  color: Colors.white60,
                  size: 18,
                ),
              ),
            ],
          ),
          const Text(
            '电脑与手机连同一 Wi-Fi（或电脑连手机热点），免装软件直接用浏览器打开下方地址即可测试投屏与鼠标遥控；或接入 OBS 虚拟摄像头供腾讯会议 / Zoom / 微信视频使用。',
            style: TextStyle(
              color: Color(0xFF98A0B3),
              fontSize: 12,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 10),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: state.cleanWebcamMode,
            activeThumbColor: const Color(0xFF64D2FF),
            title: const Text(
              '纯净摄像头模式（隐藏浮窗状态条 + 切 1080P）',
              style: TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            onChanged: controller.setCleanWebcamMode,
          ),
          const SizedBox(height: 6),
          if (pcUrl.isEmpty)
            const Text(
              '暂未检测到 Wi-Fi 或热点 IP，请连接 Wi-Fi 或开启上方热点后点击刷新。',
              style: TextStyle(color: Color(0xFFFFD60A), fontSize: 12),
            )
          else ...<Widget>[
            _urlCopyRow(
              label: '电脑浏览器监看 / 遥控测试地址',
              url: pcUrl,
              onCopy: () => copyUrl(pcUrl, '电脑网页地址'),
            ),
            const SizedBox(height: 8),
            _urlCopyRow(
              label: 'OBS 虚拟摄像头 MJPEG 流地址',
              url: obsUrl,
              onCopy: () => copyUrl(obsUrl, 'OBS MJPEG 流地址'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _urlCopyRow({
    required String label,
    required String url,
    required VoidCallback onCopy,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: Colors.black38,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white60,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  url,
                  style: const TextStyle(
                    color: Color(0xFF64D2FF),
                    fontSize: 12,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '复制地址',
            onPressed: onCopy,
            icon: const Icon(
              Icons.copy_rounded,
              color: Colors.white70,
              size: 18,
            ),
          ),
        ],
      ),
    );
  }
}
