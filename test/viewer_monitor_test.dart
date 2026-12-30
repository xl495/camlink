import 'package:camlink/ui/viewer/viewer_monitor_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final Size size in const <Size>[Size(360, 780), Size(412, 915)]) {
    testWidgets('monitor enters and leaves full screen at ${size.width}dp', (WidgetTester tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final List<Object?> uiModes = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall call) async {
          if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
            uiModes.add(call.arguments);
          }
          return null;
        },
      );

      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: ViewerMonitorScreen())),
      );
      await tester.pump(const Duration(milliseconds: 50));

      // Not connected: an explanation is shown, never a frozen frame.
      expect(find.text('重试连接'), findsOneWidget);
      final double normalWidth =
          tester.getSize(find.byType(AspectRatio).first).width;

      await tester.tap(find.byIcon(Icons.fullscreen_rounded));
      await tester.pump(const Duration(milliseconds: 50));
      expect(uiModes.last, 'SystemUiMode.immersiveSticky');
      final double fullWidth =
          tester.getSize(find.byType(AspectRatio).first).width;
      expect(fullWidth, greaterThan(normalWidth * 1.3));
      expect(fullWidth, greaterThan(size.width * 0.95));

      await tester.tap(find.byIcon(Icons.chevron_right_rounded));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byIcon(Icons.fullscreen_exit_rounded), findsNothing);
      await tester.tap(find.byIcon(Icons.chevron_left_rounded));
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.byIcon(Icons.fullscreen_exit_rounded));
      await tester.pump(const Duration(milliseconds: 50));
      expect(uiModes.last, 'SystemUiMode.edgeToEdge');
      expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 4));
    });
  }
}
