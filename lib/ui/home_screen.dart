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
                    badgeText: '主力拍照安卓机选这个',
                    title: '📸 我要拍照（主机投屏）',
                    subtitle: '直接用你手机自带的「系统原相机」或任意相机 App，低延迟投屏给另一台手机；切出白名单应用自动黑屏防泄密。',
                    accentColor: const Color(0xFFFFD60A),
                    icon: Icons.cast_for_education_rounded,
                    features: const <String>[
                      '100% 原相机人像/滤镜/夜景',
                      '白名单应用隐私黑屏保护',
                      '悬浮构图框 & 原片自动同步',
                      '💻 电脑浏览器测试 / 无线摄像头',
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
                    badgeText: '手里监看遥控的安卓副机选这个',
                    title: '📱 我要监看（副机遥控）',
                    subtitle: '扫码自动连入主机免流量热点，超低延迟看原相机取景；直接点按/滑动屏幕遥控原相机按钮、画站位框、收起防穿帮拍照。',
                    accentColor: const Color(0xFF30D158),
                    icon: Icons.important_devices_rounded,
                    features: const <String>[
                      '全触控远程操作原相机',
                      '标定快门 & 防穿帮倒计时',
                      '秒看成片 & 存无损原图',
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
    return Row(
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
                'CamLink 双机原相机投屏',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                ),
              ),
              Text(
                '双安卓免流量直连 • 白名单隐私投屏 • 原相机全触控遥控',
                style: TextStyle(
                  color: Color(0xFF98A0B3),
                  fontSize: 12,
                ),
              ),
            ],
          ),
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
                Icons.shield_outlined,
                color: Color(0xFF30D158),
                size: 19,
              ),
              SizedBox(width: 8),
              Text(
                '3 步极速开始（户外无 Wi-Fi 零流量）',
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
            '1. 主机点「我要拍照」→ 展示配对码一键开启免流量热点（室内同 Wi-Fi 可免扫码）。\n'
            '2. 副机点「我要监看」→ 扫码自动连入主机热点。\n'
            '3. 主机点「开启投屏并打开系统原相机」→ 副机立即看到原相机并可全触控拍照；主机切去微信等非白名单 App 时副机自动黑屏保护隐私。',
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
