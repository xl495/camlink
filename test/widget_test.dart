import 'package:camlink/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('HomeScreen renders dual-role Host and Viewer cards', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: CamLinkApp(),
      ),
    );

    expect(find.text('CamLink 双机实时取景'), findsOneWidget);
    expect(find.text('📸 我要拍摄（主机）'), findsOneWidget);
    expect(find.text('📱 我要监看（副机）'), findsOneWidget);
  });
}
