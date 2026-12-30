import 'dart:async';
import 'dart:math';
import 'dart:ui';

import '../models/protocol_message.dart';

/// Streams the Viewer's fingers to the Host while they move.
///
/// Presses and lifts go out at once; moves are batched to keep the control
/// socket light. While a finger rests, a keep-alive tells the Host that the
/// press is intentional (long press) and not a lost connection.
class RemoteTouchSender {
  RemoteTouchSender(this._send);

  static const Duration flushInterval = Duration(milliseconds: 24);
  static const Duration keepAliveInterval = Duration(milliseconds: 500);

  final void Function(ProtocolMessage message) _send;

  /// Finger ids are unique per contact, also across several connected Viewers.
  int _nextId = Random().nextInt(1 << 20) * 1024;
  final Map<int, int> _idByPointer = <int, int>{};
  final Map<int, Offset> _lastPoint = <int, Offset>{};
  final List<RemoteTouchEvent> _queue = <RemoteTouchEvent>[];
  Timer? _flushTimer;
  Timer? _keepAliveTimer;

  bool get hasActiveFingers => _idByPointer.isNotEmpty;

  void down(int pointer, Offset point) {
    if (_idByPointer.containsKey(pointer)) up(pointer, point);
    final int id = _nextId++;
    _idByPointer[pointer] = id;
    _lastPoint[pointer] = point;
    _queue.add(RemoteTouchEvent(id, RemoteTouchAction.down, point));
    _flush();
    _keepAliveTimer ??= Timer.periodic(keepAliveInterval, (_) {
      _idByPointer.forEach((int pointer, int id) {
        _queue.add(
          RemoteTouchEvent(id, RemoteTouchAction.keepAlive, _lastPoint[pointer]!),
        );
      });
      _flush();
    });
  }

  void move(int pointer, Offset point) {
    final int? id = _idByPointer[pointer];
    if (id == null) return;
    _lastPoint[pointer] = point;
    _queue.add(RemoteTouchEvent(id, RemoteTouchAction.move, point));
    _flushTimer ??= Timer(flushInterval, _flush);
  }

  void up(int pointer, [Offset? point]) {
    final int? id = _idByPointer.remove(pointer);
    final Offset? last = _lastPoint.remove(pointer);
    if (id == null) return;
    _queue.add(RemoteTouchEvent(id, RemoteTouchAction.up, point ?? last!));
    _flush();
    if (_idByPointer.isEmpty) _stopKeepAlive();
  }

  void releaseAll() {
    for (final int pointer in _idByPointer.keys.toList()) {
      up(pointer);
    }
  }

  void dispose() {
    releaseAll();
    _flushTimer?.cancel();
    _stopKeepAlive();
  }

  void _stopKeepAlive() {
    _keepAliveTimer?.cancel();
    _keepAliveTimer = null;
  }

  void _flush() {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (_queue.isEmpty) return;
    _send(ProtocolMessage.touch(_queue));
    _queue.clear();
  }
}
