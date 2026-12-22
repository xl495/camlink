import 'package:camlink/main.dart';
import 'package:camlink/models/protocol_message.dart';
import 'package:camlink/ui/widgets/composition_overlay.dart';
import 'package:camlink/ui/widgets/nudge_banner.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('HomeScreen renders dual-role Host and Viewer cards and outdoor guide', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: CamLinkApp(),
      ),
    );

    expect(find.text('CamLink 双机实时取景'), findsOneWidget);
    expect(find.text('📸 我要拍摄（主机）'), findsOneWidget);
    expect(find.text('📱 我要监看（副机）'), findsOneWidget);
    expect(find.text('户外无 Wi-Fi 直连指南（零流量消耗）'), findsOneWidget);
  });

  testWidgets('CompositionOverlay renders countdown overlay and pose strokes cleanly', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 480,
            child: CompositionOverlay(
              showGrid: true,
              showSpiritLevel: true,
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
              rollDeg: 0.5,
              focusPoint: Offset(0.5, 0.5),
              countdownRemaining: 3,
            ),
          ),
        ),
      ),
    );

    expect(find.text('3'), findsOneWidget);
    expect(find.text('可自然收起副机防穿帮'), findsOneWidget);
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

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: NudgeBanner(nudge: null),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('⬇️ 蹲低一点仰拍'), findsNothing);
  });
}
