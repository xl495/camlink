import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/cam_tokens.dart';
import 'host/host_screen.dart';
import 'viewer/viewer_connect_screen.dart';
import 'widgets/cam_widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _guideExpanded = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CamColors.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          children: <Widget>[
            _buildBrandHeader(),
            const SizedBox(height: 16),
            _HostRoleCard(
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const HostScreen()),
                );
              },
            ),
            const SizedBox(height: 12),
            _ViewerRoleCard(
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ViewerConnectScreen(),
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            _buildOutdoorAccordion(),
          ],
        ),
      ),
    );
  }

  Widget _buildBrandHeader() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: CamColors.edgeHighlight, width: 1),
                  boxShadow: const <BoxShadow>[
                    BoxShadow(
                      color: Color(0x66000000),
                      blurRadius: 10,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Image.asset(
                  'assets/icon/camlink_logo.png',
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: RichText(
                  text: const TextSpan(
                    children: <InlineSpan>[
                      TextSpan(
                        text: 'CamLink',
                        style: TextStyle(
                          color: CamColors.text,
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                        ),
                      ),
                      TextSpan(
                        text: '  双机原相机投屏',
                        style: TextStyle(
                          color: CamColors.text2,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            '双安卓免流量直连 • 白名单隐私投屏 • 电脑无线摄像头',
            style: CamText.caption,
          ),
        ],
      ),
    );
  }

  Widget _buildOutdoorAccordion() {
    return Container(
      decoration: CamGlass.cardDecoration(
        color: CamColors.surface1,
        radius: CamRadius.lg,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: <Widget>[
          InkWell(
            onTap: () => setState(() => _guideExpanded = !_guideExpanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
              child: Row(
                children: <Widget>[
                  const Icon(
                    Icons.wifi_tethering_rounded,
                    color: CamColors.text2,
                    size: 19,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      '户外免流量 3 步直连指引',
                      style: TextStyle(
                        color: CamColors.text2,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  AnimatedRotation(
                    turns: _guideExpanded ? 0.5 : 0.0,
                    duration: CamMotion.base,
                    curve: CamMotion.easeOut,
                    child: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: CamColors.text2,
                      size: 20,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            duration: CamMotion.base,
            sizeCurve: CamMotion.easeOut,
            crossFadeState: _guideExpanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            firstChild: const SizedBox(width: double.infinity, height: 0),
            secondChild: const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Column(
                children: <Widget>[
                  _StepRow(
                    number: '1',
                    boldPrefix: '主机开启热点',
                    body: '：进入「我要拍照」，在配对码里一键打开免流量热点',
                  ),
                  SizedBox(height: 11),
                  _StepRow(
                    number: '2',
                    boldPrefix: '副机扫码',
                    body: '：进入「我要监看」，扫描主机上的二维码自动连入',
                  ),
                  SizedBox(height: 11),
                  _StepRow(
                    number: '3',
                    boldPrefix: '自动直连',
                    body: '：切入原相机即可低延迟监看遥控，全程不消耗手机流量',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HostRoleCard extends StatelessWidget {
  const _HostRoleCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: CamColors.surface1,
      borderRadius: CamRadius.xl,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 256,
          decoration: CamGlass.cardDecoration(
            color: Colors.transparent,
            radius: CamRadius.xl,
            elevated: true,
          ),
          child: Stack(
            children: <Widget>[
              // Top-right machined optical lens artwork
              const Positioned(
                right: -44,
                top: -58,
                child: CamMachinedLensArtwork(size: 238),
              ),
              // Subtle bottom-left vignette for text legibility
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                      colors: <Color>[
                        Colors.transparent,
                        CamColors.surface1.withValues(alpha: 0.72),
                        CamColors.surface1.withValues(alpha: 0.96),
                      ],
                      stops: const <double>[0.18, 0.56, 1.0],
                    ),
                  ),
                ),
              ),
              // Content block
              const Positioned(
                left: 20,
                bottom: 20,
                right: 76,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: <Widget>[
                        Text(
                          '我要拍照',
                          style: TextStyle(
                            color: CamColors.text,
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(width: 8),
                        Text(
                          '主机投屏',
                          style: TextStyle(
                            color: CamColors.text2,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 12),
                    _FeatureBullet(
                      icon: Icons.camera_rounded,
                      color: CamColors.amber,
                      text: '100% 原相机画质',
                    ),
                    SizedBox(height: 6),
                    _FeatureBullet(
                      icon: Icons.shield_outlined,
                      color: CamColors.amber,
                      text: '白名单防泄密',
                    ),
                    SizedBox(height: 6),
                    _FeatureBullet(
                      icon: Icons.laptop_mac_rounded,
                      color: CamColors.amber,
                      text: '支持电脑摄像头',
                    ),
                  ],
                ),
              ),
              // Amber action arrow badge
              Positioned(
                right: 18,
                bottom: 18,
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: CamColors.amber,
                  ),
                  child: const Icon(
                    Icons.arrow_forward_rounded,
                    color: CamColors.onAmber,
                    size: 22,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ViewerRoleCard extends StatelessWidget {
  const _ViewerRoleCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: CamColors.surface1,
      borderRadius: CamRadius.xl,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 256,
          decoration: CamGlass.cardDecoration(
            color: Colors.transparent,
            radius: CamRadius.xl,
            elevated: true,
          ),
          child: Stack(
            children: <Widget>[
              // Tilted mini live viewfinder phone mockup on the right
              Positioned(
                right: 22,
                top: 16,
                child: Transform.rotate(
                  angle: 5 * math.pi / 180,
                  child: Container(
                    width: 122,
                    height: 204,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(15),
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Color(0xFF1D3448),
                          Color(0xFF172736),
                          Color(0xFF0E161F),
                        ],
                      ),
                      border: Border.all(
                        color: const Color(0xFF343A46),
                        width: 3.5,
                      ),
                      boxShadow: const <BoxShadow>[
                        BoxShadow(
                          color: Color(0xA6000000),
                          blurRadius: 30,
                          offset: Offset(0, 14),
                        ),
                      ],
                    ),
                    child: CustomPaint(painter: _MiniViewfinderPainter()),
                  ),
                ),
              ),
              const Positioned(
                left: 20,
                bottom: 20,
                right: 158,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      '我要监看',
                      style: TextStyle(
                        color: CamColors.text,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      '副机遥控',
                      style: TextStyle(
                        color: CamColors.text2,
                        fontSize: 13.5,
                      ),
                    ),
                    SizedBox(height: 12),
                    _FeatureBullet(
                      icon: Icons.touch_app_outlined,
                      color: Color(0xFFE9ECF1),
                      text: '全触控操作原相机',
                    ),
                    SizedBox(height: 6),
                    _FeatureBullet(
                      icon: Icons.timer_outlined,
                      color: Color(0xFFE9ECF1),
                      text: '标定快门与防穿帮倒计时',
                    ),
                    SizedBox(height: 6),
                    _FeatureBullet(
                      icon: Icons.photo_outlined,
                      color: Color(0xFFE9ECF1),
                      text: '成片秒回传',
                    ),
                  ],
                ),
              ),
              Positioned(
                right: 18,
                bottom: 18,
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFFE9ECF1),
                  ),
                  child: const Icon(
                    Icons.arrow_forward_rounded,
                    color: Color(0xFF111111),
                    size: 22,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniViewfinderPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Paint grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.26)
      ..strokeWidth = 0.7;
    canvas.drawLine(
      Offset(size.width / 3, 0),
      Offset(size.width / 3, size.height),
      grid,
    );
    canvas.drawLine(
      Offset(size.width * 2 / 3, 0),
      Offset(size.width * 2 / 3, size.height),
      grid,
    );
    canvas.drawLine(
      Offset(0, size.height / 3),
      Offset(size.width, size.height / 3),
      grid,
    );
    canvas.drawLine(
      Offset(0, size.height * 2 / 3),
      Offset(size.width, size.height * 2 / 3),
      grid,
    );

    // Subtle silhouette & emerald pose box
    final RRect poseBox = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        size.width * 0.14,
        size.height * 0.42,
        size.width * 0.40,
        size.height * 0.46,
      ),
      const Radius.circular(6),
    );
    canvas.drawRRect(
      poseBox,
      Paint()..color = CamColors.green.withValues(alpha: 0.16),
    );
    canvas.drawRRect(
      poseBox,
      Paint()
        ..color = CamColors.green
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // Amber focus reticle corner glint
    canvas.drawCircle(
      Offset(size.width * 0.68, size.height * 0.26),
      8,
      Paint()
        ..color = CamColors.amber.withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _FeatureBullet extends StatelessWidget {
  const _FeatureBullet({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: Color(0xFFC3C9D4),
              fontSize: 13,
              fontWeight: FontWeight.w400,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.number,
    required this.boldPrefix,
    required this.body,
  });

  final String number;
  final String boldPrefix;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: 20,
          height: 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFF3A4150)),
          ),
          child: Text(
            number,
            style: const TextStyle(
              color: CamColors.amber,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              fontFamily: 'monospace',
            ),
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: RichText(
            text: TextSpan(
              style: CamText.caption,
              children: <InlineSpan>[
                TextSpan(
                  text: boldPrefix,
                  style: const TextStyle(
                    color: CamColors.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextSpan(text: body),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
