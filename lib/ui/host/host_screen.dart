import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/host_screen_info.dart';
import '../../state/host_session_controller.dart';
import '../../theme/cam_tokens.dart';
import '../widgets/cam_widgets.dart';
import 'host_pairing_sheet.dart';
import 'host_whitelist_sheet.dart';

class HostScreen extends ConsumerStatefulWidget {
  const HostScreen({super.key});

  @override
  ConsumerState<HostScreen> createState() => _HostScreenState();
}

class _HostScreenState extends ConsumerState<HostScreen>
    with WidgetsBindingObserver {
  Timer? _elapsedTimer;
  DateTime? _castStartedAt;
  String _elapsedText = '00:00:00';
  String? _copiedUrlKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final bool casting = ref.read(hostSessionProvider).screenInfo.isCasting;
      if (casting) {
        _castStartedAt ??= DateTime.now();
        final int sec = DateTime.now().difference(_castStartedAt!).inSeconds;
        final String formatted = <int>[
          sec ~/ 3600,
          (sec ~/ 60) % 60,
          sec % 60,
        ].map((int n) => n.toString().padLeft(2, '0')).join(':');
        if (mounted && formatted != _elapsedText) {
          setState(() => _elapsedText = formatted);
        }
      } else if (_castStartedAt != null) {
        _castStartedAt = null;
        if (mounted) {
          setState(() => _elapsedText = '00:00:00');
        }
      }
    });
  }

  @override
  void dispose() {
    _elapsedTimer?.cancel();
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

  /// The whitelist can only see which app is open through accessibility, so
  /// casting without it must be a deliberate choice.
  Future<void> _startCast(
    HostScreenInfo info,
    HostSessionController controller,
  ) async {
    if (!info.whitelistEnabled || info.accessibilityEnabled) {
      await controller.startScreenCast(allowUnprotected: false);
      return;
    }
    final bool? castAnyway = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: CamColors.surface2,
        title: const Text('白名单还没有生效', style: CamText.title),
        content: const Text(
          '没有开启无障碍服务，CamLink 看不到你切换到了哪个应用。\n\n'
          '现在投屏的话，微信、通知等所有内容副机都能看到，副机也不能操控屏幕。',
          style: CamText.caption,
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: CamColors.text2),
            child: const Text('仍然投屏'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(false),
            style: FilledButton.styleFrom(
              backgroundColor: CamColors.amber,
              foregroundColor: CamColors.onAmber,
            ),
            child: const Text('去开启'),
          ),
        ],
      ),
    );
    if (castAnyway == null) return;
    if (castAnyway) {
      await controller.startScreenCast(allowUnprotected: true);
    } else {
      await controller.openAccessibilitySettings();
    }
  }

  Future<void> _copyWithFeedback(String key, String url) async {
    if (url.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: url));
    HapticFeedback.lightImpact();
    setState(() => _copiedUrlKey = key);
    Future<void>.delayed(const Duration(milliseconds: 1600), () {
      if (mounted && _copiedUrlKey == key) {
        setState(() => _copiedUrlKey = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final HostSessionState state = ref.watch(hostSessionProvider);
    final HostSessionController controller =
        ref.read(hostSessionProvider.notifier);
    final HostScreenInfo info = state.screenInfo;
    final bool hasViewers = state.connectedViewers > 0;

    return Scaffold(
      backgroundColor: CamColors.bg,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            // Top bar matching prototype `.hdr`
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
                        '拍照主机控制台',
                        style: TextStyle(
                          color: CamColors.text,
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: _openPairingSheet,
                      borderRadius: BorderRadius.circular(17),
                      child: Container(
                        height: 34,
                        padding: const EdgeInsets.symmetric(horizontal: 13),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(17),
                          color: hasViewers
                              ? CamColors.green.withValues(alpha: 0.10)
                              : CamColors.amber.withValues(alpha: 0.09),
                          border: Border.all(
                            color: hasViewers
                                ? CamColors.green.withValues(alpha: 0.28)
                                : CamColors.amber.withValues(alpha: 0.32),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            if (hasViewers)
                              const CamBreathingDot(color: CamColors.green)
                            else
                              const Icon(
                                Icons.qr_code_2_rounded,
                                size: 16,
                                color: CamColors.amber,
                              ),
                            const SizedBox(width: 7),
                            Text(
                              hasViewers
                                  ? '已连 ${state.connectedViewers} 台副机'
                                  : '展示配对码',
                              style: CamText.label.copyWith(
                                color: hasViewers
                                    ? CamColors.green
                                    : CamColors.amber,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Scrollable Cards
            Expanded(
              child: state.isInitializing
                  ? const Center(
                      child: CircularProgressIndicator(color: CamColors.amber),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                      children: <Widget>[
                        if (state.hasActiveVpn) ...<Widget>[
                          _buildVpnNotice(),
                          const SizedBox(height: 12),
                        ],
                        _buildCastCard(state, info, controller),
                        const SizedBox(height: 12),
                        _buildWhitelistCard(state, info, controller),
                        const SizedBox(height: 12),
                        _buildPcWebcamCard(state, controller),
                        const SizedBox(height: 12),
                        _buildPermissionsCard(info, controller),
                        const SizedBox(height: 12),
                        _buildQualityCard(info, controller),
                        if (state.errorMessage != null) ...<Widget>[
                          const SizedBox(height: 12),
                          CamCard(
                            color: CamColors.red.withValues(alpha: 0.12),
                            borderColor: CamColors.red.withValues(alpha: 0.35),
                            padding: const EdgeInsets.all(14),
                            child: Text(
                              state.errorMessage!,
                              style: CamText.caption
                                  .copyWith(color: CamColors.redSoftText),
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVpnNotice() {
    return CamCard(
      color: CamColors.amber.withValues(alpha: 0.09),
      borderColor: CamColors.amber.withValues(alpha: 0.32),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: const Row(
        children: <Widget>[
          Icon(Icons.vpn_key_off_rounded, color: CamColors.amber, size: 18),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              '检测到本机正在运行 VPN/代理，同 Wi-Fi 直连若受阻请关闭代理或改用「免流量本地热点」。',
              style: TextStyle(
                color: CamColors.text,
                fontSize: 12,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCastCard(
    HostSessionState state,
    HostScreenInfo info,
    HostSessionController controller,
  ) {
    final bool casting = info.isCasting;

    return CamCard(
      color: CamColors.surface2,
      padding: const EdgeInsets.all(18),
      child: !casting
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text('投屏未开启', style: CamText.title),
                const SizedBox(height: 4),
                const Text(
                  '开启后自动打开系统原相机，副机能看到并操控这块屏幕。'
                  '弹出的消息横幅也会被看到，建议先开勿扰模式。',
                  style: CamText.caption,
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 58,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: CamColors.amber,
                      foregroundColor: CamColors.onAmber,
                      shape: const RoundedRectangleBorder(
                        borderRadius: CamRadius.md,
                      ),
                    ),
                    onPressed: () => unawaited(_startCast(info, controller)),
                    icon: const Icon(Icons.play_arrow_rounded, size: 22),
                    label: const Text(
                      '开启投屏并打开系统原相机',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    const Row(
                      children: <Widget>[
                        CamBreathingDot(color: CamColors.green),
                        SizedBox(width: 9),
                        Text('正在投屏', style: CamText.title),
                      ],
                    ),
                    Text(_elapsedText, style: CamText.mono),
                  ],
                ),
                const SizedBox(height: 10),
                const CamLiveWaveform(height: 62),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            info.isPrivacyPaused ? '已暂停' : '直连中',
                            style: CamText.monoLg.copyWith(
                              color: info.isPrivacyPaused
                                  ? CamColors.redSoftText
                                  : CamColors.green,
                            ),
                          ),
                          const Text('状态', style: CamText.micro),
                        ],
                      ),
                    ),
                    _statDivider(),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '${info.qualityPreset.shortSide}P',
                            style: CamText.monoLg,
                          ),
                          Text(
                            '${info.qualityPreset.targetFps}fps',
                            style: CamText.micro,
                          ),
                        ],
                      ),
                    ),
                    _statDivider(),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '${state.syncedPhotoCount}',
                            style: CamText.monoLg,
                          ),
                          const Text('已同步照片', style: CamText.micro),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: <Widget>[
                    Expanded(
                      flex: 13,
                      child: SizedBox(
                        height: 50,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: CamColors.amber,
                            foregroundColor: CamColors.onAmber,
                            shape: const RoundedRectangleBorder(
                              borderRadius: CamRadius.md,
                            ),
                          ),
                          onPressed: controller.openSystemCamera,
                          icon: const Icon(Icons.camera_alt_rounded, size: 19),
                          label: const Text(
                            '切回原相机',
                            style: CamText.button,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 10,
                      child: SizedBox(
                        height: 50,
                        child: FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            backgroundColor:
                                CamColors.red.withValues(alpha: 0.13),
                            foregroundColor: CamColors.redSoftText,
                            side: BorderSide(
                              color: CamColors.red.withValues(alpha: 0.28),
                            ),
                            shape: const RoundedRectangleBorder(
                              borderRadius: CamRadius.md,
                            ),
                          ),
                          onPressed: controller.stopScreenCast,
                          icon: const Icon(Icons.stop_rounded, size: 20),
                          label: const Text('停止投屏', style: CamText.button),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _statDivider() {
    return Container(
      width: 1,
      height: 36,
      margin: const EdgeInsets.only(right: 12),
      color: CamColors.line,
    );
  }

  Widget _buildWhitelistCard(
    HostSessionState state,
    HostScreenInfo info,
    HostSessionController controller,
  ) {
    final List<String> allowedNames = state.installedApps
        .where((a) => state.whitelistedPackages.contains(a.packageName))
        .map((a) => a.label)
        .take(5)
        .toList();
    final bool notWorking = info.whitelistEnabled && !info.accessibilityEnabled;

    return CamCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              _iconTile(
                Icons.shield_outlined,
                color: notWorking
                    ? CamColors.amber
                    : info.whitelistEnabled
                        ? CamColors.green
                        : CamColors.text3,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text('仅白名单应用允许投屏', style: CamText.title),
                    Text(
                      notWorking
                          ? '未生效：需要开启无障碍服务'
                          : info.whitelistEnabled
                              ? '切到其他应用时自动隐藏画面'
                              : '已关闭：副机能看到并操控所有内容',
                      style: notWorking
                          ? CamText.caption.copyWith(color: CamColors.amber)
                          : CamText.caption,
                    ),
                  ],
                ),
              ),
              Switch(
                value: info.whitelistEnabled,
                activeTrackColor: CamColors.green,
                activeThumbColor: const Color(0xFFE9ECF1),
                onChanged: controller.setWhitelistEnabled,
              ),
            ],
          ),
          if (notWorking) ...<Widget>[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: CamColors.amber,
                  side: BorderSide(
                    color: CamColors.amber.withValues(alpha: 0.45),
                  ),
                  shape: const RoundedRectangleBorder(
                    borderRadius: CamRadius.md,
                  ),
                ),
                onPressed: controller.openAccessibilitySettings,
                child: const Text('去开启无障碍服务'),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              '如果开关是灰色的：打开系统设置里的 CamLink 应用信息，'
              '点右上角菜单，选「允许受限制的设置」。',
              style: CamText.caption,
            ),
          ],
          AnimatedOpacity(
            opacity: info.whitelistEnabled ? 1.0 : 0.38,
            duration: CamMotion.base,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (allowedNames.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final String name in allowedNames)
                        Container(
                          height: 32,
                          padding: const EdgeInsets.symmetric(horizontal: 11),
                          decoration: BoxDecoration(
                            color: CamColors.surface3,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: CamColors.edgeStroke),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const Icon(
                                Icons.check_rounded,
                                size: 14,
                                color: CamColors.green,
                              ),
                              const SizedBox(width: 5),
                              Text(name, style: CamText.label),
                            ],
                          ),
                        ),
                      if (state.whitelistedPackages.length > allowedNames.length)
                        Container(
                          height: 32,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: CamColors.surface3,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: CamColors.edgeStroke),
                          ),
                          child: Text(
                            '+${state.whitelistedPackages.length - allowedNames.length}',
                            style: CamText.mono,
                          ),
                        ),
                    ],
                  ),
                ],
                if (info.whitelistEnabled &&
                    state.whitelistedPackages.isEmpty) ...<Widget>[
                  const SizedBox(height: 12),
                  const Row(
                    children: <Widget>[
                      Icon(
                        Icons.error_outline_rounded,
                        size: 15,
                        color: CamColors.redSoftText,
                      ),
                      SizedBox(width: 6),
                      Text(
                        '未勾选任何应用，投屏将一直黑屏',
                        style: TextStyle(
                          color: CamColors.redSoftText,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                '已允许 ${state.whitelistedPackages.length} 个应用',
                style: CamText.caption,
              ),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: CamColors.amber,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: _openWhitelistSheet,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text('管理白名单', style: TextStyle(fontSize: 13.5)),
                    Icon(Icons.chevron_right_rounded, size: 17),
                  ],
                ),
              ),
            ],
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

    return CamCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              _iconTile(Icons.laptop_mac_rounded, color: CamColors.ice),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('电脑无线摄像头', style: CamText.title),
                    Text('浏览器测试画面，或接入 OBS', style: CamText.caption),
                  ],
                ),
              ),
              IconButton(
                tooltip: '刷新电脑访问地址',
                onPressed: controller.refreshPermissionsAndNetwork,
                icon: const Icon(
                  Icons.refresh_rounded,
                  color: CamColors.text3,
                  size: 19,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '纯净摄像头模式',
                      style: TextStyle(
                        color: CamColors.text,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text('隐藏浮窗 + 1080P', style: CamText.caption),
                  ],
                ),
              ),
              Switch(
                value: state.cleanWebcamMode,
                activeTrackColor: CamColors.ice,
                activeThumbColor: const Color(0xFFE9ECF1),
                onChanged: controller.setCleanWebcamMode,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (pcUrl.isEmpty)
            Text(
              '连接 Wi-Fi 或开启热点后即可显示电脑访问地址',
              style: CamText.caption.copyWith(color: CamColors.amber),
            )
          else ...<Widget>[
            _buildRecessedUrlBox(
              urlKey: 'pc',
              label: '电脑浏览器监看地址',
              url: pcUrl,
            ),
            const SizedBox(height: 10),
            _buildRecessedUrlBox(
              urlKey: 'obs',
              label: 'OBS MJPEG 流地址',
              url: obsUrl,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRecessedUrlBox({
    required String urlKey,
    required String label,
    required String url,
  }) {
    final bool copied = _copiedUrlKey == urlKey;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
      decoration: BoxDecoration(
        color: CamColors.recessed,
        borderRadius: CamRadius.sm,
        border: Border.all(color: const Color(0x0EFFFFFF)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(label, style: CamText.micro),
                const SizedBox(height: 2),
                Text(
                  url,
                  style: CamText.mono.copyWith(color: CamColors.ice),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: copied ? CamColors.green : CamColors.text2,
              minimumSize: const Size(64, 42),
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            onPressed: () => _copyWithFeedback(urlKey, url),
            icon: Icon(
              copied ? Icons.check_rounded : Icons.copy_rounded,
              size: 15,
            ),
            label: Text(
              copied ? '已复制' : '复制',
              style: const TextStyle(fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionsCard(
    HostScreenInfo info,
    HostSessionController controller,
  ) {
    final int readyCount = (info.accessibilityEnabled ? 1 : 0) +
        (info.overlayEnabled ? 1 : 0) +
        (info.gallerySyncEnabled ? 1 : 0);

    return CamCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      child: Column(
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              const Text('系统权限自检', style: CamText.title),
              Text('$readyCount / 3', style: CamText.mono),
            ],
          ),
          const SizedBox(height: 8),
          _permRow(
            icon: Icons.touch_app_outlined,
            title: '无障碍远程触控与白名单监测',
            subtitle: '副机遥控原相机与切出黑屏保护',
            granted: info.accessibilityEnabled,
            onTap: controller.openAccessibilitySettings,
          ),
          const Divider(color: CamColors.line, height: 1),
          _permRow(
            icon: Icons.layers_outlined,
            title: '悬浮构图窗',
            subtitle: '在原相机上方浮现构图框与口令',
            granted: info.overlayEnabled,
            onTap: controller.openOverlaySettings,
          ),
          const Divider(color: CamColors.line, height: 1),
          _permRow(
            icon: Icons.photo_library_outlined,
            title: '系统相册同步',
            subtitle: '原相机拍完自动推送至副机',
            granted: info.gallerySyncEnabled,
            onTap: controller.requestGalleryPermission,
          ),
        ],
      ),
    );
  }

  Widget _permRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool granted,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      height: 58,
      child: Row(
        children: <Widget>[
          Icon(icon, size: 20, color: CamColors.text2),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: CamColors.text,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: CamText.micro,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (granted)
            const Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(Icons.check_rounded, size: 14, color: CamColors.green),
                SizedBox(width: 4),
                Text(
                  '已就绪',
                  style: TextStyle(
                    color: CamColors.green,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            )
          else
            InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: CamColors.amber.withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: CamColors.amber.withValues(alpha: 0.28),
                  ),
                ),
                child: const Text(
                  '去开启',
                  style: TextStyle(
                    color: CamColors.amber,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildQualityCard(
    HostScreenInfo info,
    HostSessionController controller,
  ) {
    return CamCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text('画质档位', style: CamText.title),
          const SizedBox(height: 12),
          CamSegmentedControl<StreamQualityPreset>(
            selected: info.qualityPreset,
            onChanged: controller.setQualityPreset,
            items: const <({
              StreamQualityPreset value,
              String prefix,
              String badge,
            })>[
              (
                value: StreamQualityPreset.fast540p,
                prefix: '极速',
                badge: '540P',
              ),
              (
                value: StreamQualityPreset.balanced720p,
                prefix: '高清',
                badge: '720P',
              ),
              (
                value: StreamQualityPreset.sharp1080p,
                prefix: '超清',
                badge: '1080P',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _iconTile(IconData icon, {required Color color}) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: CamColors.surface3,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: CamColors.edgeStroke),
      ),
      child: Icon(icon, size: 19, color: color),
    );
  }
}
