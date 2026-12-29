import 'package:camlink/main.dart';
import 'package:camlink/models/protocol_message.dart';
import 'package:camlink/ui/widgets/cam_widgets.dart';
import 'package:camlink/ui/widgets/composition_overlay.dart';
import 'package:camlink/ui/widgets/nudge_banner.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('HomeScreen renders Leica/Blackmagic Host & Viewer role cards and expandable 3-step outdoor guide', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: CamLinkApp(),
      ),
    );

    expect(find.text('我要拍照'), findsOneWidget);
    expect(find.text('主机投屏'), findsOneWidget);
    expect(find.text('我要监看'), findsOneWidget);
    expect(find.text('副机遥控'), findsOneWidget);
    expect(find.text('100% 原相机画质'), findsOneWidget);
    expect(find.text('白名单防泄密'), findsOneWidget);
    expect(find.text('支持电脑摄像头'), findsOneWidget);

    // Scroll to accordion and tap to expand 3-step guide
    final Finder guideFinder = find.text('户外免流量 3 步直连指引');
    await tester.scrollUntilVisible(guideFinder, 180);
    await tester.tap(guideFinder);
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('CompositionOverlay renders luminous countdown, calibration crosshair, and pose strokes cleanly', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 760,
            child: CompositionOverlay(
              showGrid: true,
              strokes: <OverlayStroke>[
                OverlayStroke(
                  id: 's1',
                  points: <Offset>[Offset(0.2, 0.2), Offset(0.8, 0.8)],
                  colorValue: 0xFF30D158,
                  isRectBox: true,
                  label: '理想人物站位框',
                ),
                OverlayStroke(
                  id: 's2',
                  points: <Offset>[
                    Offset(0.1, 0.5),
                    Offset(0.3, 0.5),
                    Offset(0.5, 0.5),
                    Offset(0.7, 0.5),
                  ],
                  colorValue: 0xFFFFD60A,
                ),
              ],
              tapFeedbackPoint: Offset(0.5, 0.4),
              pinnedShutterPoint: Offset(0.5, 0.87),
              showPinnedShutterMarker: true,
              countdownRemaining: 3,
            ),
          ),
        ),
      ),
    );

    expect(find.text('3'), findsOneWidget);
    expect(find.text('可自然收起副机防穿帮'), findsOneWidget);
  });

  testWidgets('CamMechanicalShutterButton triggers tap callback and shows delay badge', (WidgetTester tester) async {
    bool fired = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: CamMechanicalShutterButton(
              delaySec: 3,
              onTap: () => fired = true,
            ),
          ),
        ),
      ),
    );

    expect(find.text('3s'), findsOneWidget);
    await tester.tap(find.byType(CamMechanicalShutterButton));
    expect(fired, isTrue);
  });

  testWidgets('NudgeBanner animates active framing instruction capsule', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: NudgeBanner(nudge: DirectionNudge.crouchLow),
          ),
        ),
      ),
    );

    expect(find.text('⬇️ 蹲低一点仰拍'), findsOneWidget);
  });
}
