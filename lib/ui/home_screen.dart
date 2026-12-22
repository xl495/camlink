import 'package:material_ui/material_ui.dart';

import 'host/host_screen.dart';
import 'viewer/viewer_connect_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0C10),
      body: SafeArea(
        child: CustomScrollView(
          slivers: <Widget>[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 28),
              sliver: SliverList(
                delegate: SliverChildListDelegate(<Widget>[
                  _buildHeader(),
                  const SizedBox(height: 28),
                  _RoleCard(
                    badgeText: '主力拍照手机选这个',
                    title: '📸 我要拍摄（主机）',
                    subtitle: '调用多摄原生相机采集高清画质，开启免流量热点或局域网服务，将实时取景投射给另一台手机。',
                    accentColor: const Color(0xFFFFD60A),
                    icon: Icons.camera_enhance_rounded,
                    features: const <String>[
                      '12MP/48MP 原片拍照',
                      '户外免流量热点二维码',
                      '实时显示构图引导框',
                    ],
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const HostScreen(),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 18),
                  _RoleCard(
                    badgeText: '手里的第二台手机选这个',
                    title: '📱 我要监看（副机）',
                    subtitle: '扫码一键连入主机热点，超低延迟查看实时取景画面，远程调焦对焦、画框指导构图、防穿帮倒计时拍照。',
                    accentColor: const Color(0xFF30D158),
                    icon: Icons.important_devices_rounded,
                    features: const <String>[
                      '远程快门/变焦/点按对焦',
                      '画站位框 & 机位口令提示',
                      '秒看预览 & 存无损原片',
                    ],
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const ViewerConnectScreen(),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 26),
                  _buildOutdoorGuideCard(),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: <Color>[Color(0xFFFFD60A), Color(0xFFFF9F0A)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(13),
              ),
              child: const Icon(
                Icons.linked_camera_rounded,
                color: Colors.black,
                size: 26,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'CamLink 双机实时取景',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                    ),
                  ),
                  Text(
                    'iPhone × Android 跨平台无线监视器与帮拍神器',
                    style: TextStyle(
                      color: Color(0xFF98A0B3),
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildOutdoorGuideCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF141821),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.wifi_tethering_rounded,
                color: Color(0xFF64D2FF),
                size: 19,
              ),
              SizedBox(width: 8),
              Text(
                '户外无 Wi-Fi 直连指南（零流量消耗）',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          SizedBox(height: 10),
          Text(
            '1. Android 做主机：进入「我要拍摄」点右上角配对码 → 一键开启免流量本地热点，iPhone 扫码即可弹窗自动连入。\n'
            '2. iPhone 做主机：开启系统「个人热点」并在配对面板填入密码生成一码直连二维码，Android 扫码自动连网并绑定离线路由。\n'
            '3. 室内同 Wi-Fi：两台手机连同一 Wi-Fi 时，副机无需扫码即可在列表自动发现主机秒连。',
            style: TextStyle(
              color: Color(0xFF98A0B3),
              fontSize: 12.5,
              height: 1.55,
            ),
          ),
        ],
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.badgeText,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.icon,
    required this.features,
    required this.onTap,
  });

  final String badgeText;
  final String title;
  final String subtitle;
  final Color accentColor;
  final IconData icon;
  final List<String> features;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF151923),
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: accentColor.withValues(alpha: 0.35),
              width: 1.2,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      badgeText,
                      style: TextStyle(
                        color: accentColor,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    Icons.arrow_forward_ios_rounded,
                    color: accentColor,
                    size: 16,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Icon(icon, color: accentColor, size: 30),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                style: const TextStyle(
                  color: Color(0xFFB0B7C6),
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: features
                    .map(
                      (String f) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          f,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
