import 'package:camlink/models/host_screen_info.dart';
import 'package:camlink/models/protocol_message.dart';
import 'package:camlink/services/remote_touch_sender.dart';
import 'package:camlink/services/viewer_client_service.dart';
import 'package:camlink/state/viewer_session_controller.dart';
import 'package:camlink/ui/viewer/viewer_monitor_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeController extends ViewerSessionController {
  _FakeController(this.info);

  final HostScreenInfo info;
  final List<String> calls = <String>[];
  final List<Offset> points = <Offset>[];

  @override
  ViewerSessionState build() => super.build().copyWith(
        phase: ViewerConnectionPhase.connected,
        hostScreenInfo: info,
      );

  @override
  void touchDown(int pointer, Offset point) {
    calls.add('down');
    points.add(point);
  }

  @override
  void touchMove(int pointer, Offset point) {
    calls.add('move');
    points.add(point);
  }

  @override
  void touchUp(int pointer, [Offset? point]) => calls.add('up');

  @override
  void sendGlobalAction(String action) => calls.add(action);
}

void main() {
  List<List<dynamic>> eventsOf(ProtocolMessage m) =>
      (ProtocolMessage.fromJsonString(m.encode()).payload['events']
              as List<dynamic>)
          .cast<List<dynamic>>();

  testWidgets('batches moves and keeps a resting finger alive',
      (WidgetTester tester) async {
    final List<ProtocolMessage> sent = <ProtocolMessage>[];
    final RemoteTouchSender sender = RemoteTouchSender(sent.add);

    sender.down(7, const Offset(0.5, 0.5));
    expect(sent, hasLength(1), reason: 'a press must not wait for a batch');
    sender
      ..move(7, const Offset(0.51, 0.5))
      ..move(7, const Offset(0.52, 0.5));
    expect(sent, hasLength(1));
    await tester.pump(RemoteTouchSender.flushInterval);
    expect(sent, hasLength(2));
    expect(eventsOf(sent[1]).map((List<dynamic> e) => e[1]), <int>[1, 1]);
    expect(eventsOf(sent[1]).last[2], 0.52);

    await tester.pump(RemoteTouchSender.keepAliveInterval);
    expect(eventsOf(sent.last).single[1], RemoteTouchAction.keepAlive.index);

    sender
      ..move(7, const Offset(0.6, 0.5))
      ..up(7, const Offset(0.6, 0.5));
    expect(eventsOf(sent.last).map((List<dynamic> e) => e[1]), <int>[1, 2]);

    final int count = sent.length;
    await tester.pump(const Duration(seconds: 2));
    expect(sent, hasLength(count), reason: 'nothing is sent after lifting');
  });

  test('each contact gets its own id and releaseAll lifts every finger', () {
    final List<ProtocolMessage> sent = <ProtocolMessage>[];
    final RemoteTouchSender sender = RemoteTouchSender(sent.add)
      ..down(1, Offset.zero)
      ..down(2, const Offset(1, 1))
      ..releaseAll();
    final List<List<dynamic>> all =
        sent.expand<List<dynamic>>(eventsOf).toList();
    expect(all.map((List<dynamic> e) => e[1]), <int>[0, 0, 2, 2]);
    expect(all.map((List<dynamic> e) => e[0]).toSet(), hasLength(2));
    expect(sender.hasActiveFingers, isFalse);
    sender.dispose();
  });

  final HostScreenInfo casting = HostScreenInfo.initial().copyWith(
    isCasting: true,
    accessibilityEnabled: true,
    whitelistEnabled: true,
  );

  Future<_FakeController> open(WidgetTester tester, HostScreenInfo info) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final _FakeController fake = _FakeController(info);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [viewerSessionProvider.overrideWith(() => fake)],
        child: const MaterialApp(home: ViewerMonitorScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    return fake;
  }

  Future<void> close(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 4));
  }

  testWidgets('two fingers are forwarded live in normal and full screen',
      (WidgetTester tester) async {
    final _FakeController fake = await open(tester, casting);

    for (final bool full in <bool>[false, true]) {
      if (full) {
        await tester.tap(find.byIcon(Icons.fullscreen_rounded));
        await tester.pump(const Duration(milliseconds: 50));
      }
      fake.calls.clear();
      fake.points.clear();
      final Rect frame = tester.getRect(find.byType(AspectRatio).first);
      final TestGesture a = await tester.startGesture(frame.center);
      final TestGesture b = await tester
          .startGesture(frame.center - Offset(0, frame.height / 4));
      await b.moveBy(const Offset(0, -20));
      await a.up();
      await b.up();
      expect(fake.calls, <String>['down', 'down', 'move', 'up', 'up']);
      expect(fake.points[0].dx, closeTo(0.5, 0.02));
      expect(fake.points[1].dy, closeTo(0.25, 0.02));

      fake.calls.clear();
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      expect(fake.calls, <String>['back']);
      expect(find.byIcon(Icons.home_outlined), findsNothing);
    }
    await close(tester);
  });

  testWidgets('home and recents appear only when everything is shared',
      (WidgetTester tester) async {
    final _FakeController fake =
        await open(tester, casting.copyWith(whitelistEnabled: false));
    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.tap(find.byIcon(Icons.layers_outlined));
    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byIcon(Icons.home_outlined));
    expect(fake.calls, <String>['home', 'recents', 'home']);
    await close(tester);
  });

  testWidgets('no touch is forwarded while the privacy shield is up',
      (WidgetTester tester) async {
    final _FakeController fake =
        await open(tester, casting.copyWith(isPrivacyPaused: true));
    final Rect frame = tester.getRect(find.byType(AspectRatio).first);
    await tester.tapAt(frame.topCenter + const Offset(0, 30));
    expect(fake.calls, isNot(contains('down')));
    await close(tester);
  });
}
