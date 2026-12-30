import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/pairing_payload.dart';
import '../models/protocol_message.dart';
import 'network_utils.dart';

enum ViewerConnectionPhase {
  disconnected,
  joiningHotspot,
  probingHost,
  connected,
  reconnecting,
  error,
}

/// Client engine running on the Remote Viewer phone.
///
/// Features:
/// - Parallel multi-IP `/health` probing so multi-interface QR payloads connect
///   immediately regardless of which IP interface is active
/// - Dual WebSocket channels (`/ws/control` + `/ws/stream`)
/// - `ValueNotifier<Uint8List?>` zero-tree-rebuild 30fps live frame delivery
/// - Automatic RTT ping telemetry & two-tier photo fetch (instant thumb + full original)
class ViewerClientService {
  WebSocketChannel? _controlChannel;
  WebSocketChannel? _streamChannel;
  Timer? _pingTimer;
  Timer? _fpsTimer;

  String? _activeHostIp;
  int _activePort = 8765;
  String _activeToken = '';
  int _framesInLastSecond = 0;

  /// Bumped whenever the current connection is replaced, closed or lost, so
  /// late callbacks from an old socket can never affect the new one.
  int _generation = 0;
  bool _disposed = false;
  Timer? _reconnectTimer;
  static const int _maxReconnectAttempts = 20;

  /// Updated directly as binary JPEG frames arrive so only the viewfinder leaf
  /// widget repaints at 30fps without rebuilding surrounding UI controls.
  final ValueNotifier<Uint8List?> liveFrameNotifier =
      ValueNotifier<Uint8List?>(null);

  final ValueNotifier<int> rttMsNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> fpsNotifier = ValueNotifier<int>(0);

  final StreamController<ProtocolMessage> _incomingMessagesController =
      StreamController<ProtocolMessage>.broadcast();
  final StreamController<ViewerConnectionPhase> _phaseController =
      StreamController<ViewerConnectionPhase>.broadcast();

  Stream<ProtocolMessage> get incomingMessages =>
      _incomingMessagesController.stream;
  Stream<ViewerConnectionPhase> get phaseStream => _phaseController.stream;

  String? get activeHostIp => _activeHostIp;
  int get activePort => _activePort;

  /// Probes all candidate IPs in [payload] concurrently and opens control +
  /// live video stream channels to the fastest reachable IP.
  Future<String> connect(PairingPayload payload) async {
    await disconnect();
    final int generation = _generation;
    _emitPhase(ViewerConnectionPhase.probingHost);
    try {
      return await _open(payload, generation);
    } catch (_) {
      if (generation == _generation) {
        _emitPhase(ViewerConnectionPhase.error);
      }
      rethrow;
    }
  }

  Future<String> _open(PairingPayload payload, int generation) async {
    final List<String> candidates =
        payload.ips.isNotEmpty ? payload.ips : <String>['172.20.10.1'];
    final String? reachableIp = await _probeFastestIp(
      candidates,
      payload.port,
    );

    if (reachableIp == null) {
      final bool vpnActive = await NetworkUtils.hasActiveVpnInterface();
      final StringBuffer reason = StringBuffer(
        '无法连接到拍摄端 (${candidates.join(", ")}:${payload.port})。\n',
      );
      if (vpnActive) {
        reason.write('⚠️ 检测到本机正在运行 VPN/代理软件，可能会拦截局域网直连，请先暂时关闭代理后重试。\n');
      }
      reason.write(
        '💡 若两台手机在酒店/公司/商场等公共 Wi-Fi 下，路由器可能开启了「AP 设备隔离」禁止互访，请改用主机「一键开启免流量本地热点」扫码直连。',
      );
      throw SocketException(reason.toString());
    }

    _activeHostIp = reachableIp;
    _activePort = payload.port;
    _activeToken = payload.token;

    final String encodedToken = Uri.encodeQueryComponent(_activeToken);
    final Uri controlUri = Uri.parse(
      'ws://$reachableIp:${payload.port}/ws/control?token=$encodedToken',
    );
    final Uri streamUri = Uri.parse(
      'ws://$reachableIp:${payload.port}/ws/stream?token=$encodedToken',
    );

    final WebSocketChannel control = IOWebSocketChannel.connect(
      controlUri,
      pingInterval: const Duration(seconds: 4),
      connectTimeout: const Duration(seconds: 4),
    );
    try {
      await control.ready;
    } catch (_) {
      throw const SocketException('主机拒绝了连接，请核对 8 位会话验证码，或重新扫描主机上的二维码');
    }

    final WebSocketChannel stream = IOWebSocketChannel.connect(
      streamUri,
      pingInterval: const Duration(seconds: 4),
      connectTimeout: const Duration(seconds: 4),
    );
    try {
      await stream.ready;
    } catch (_) {
      unawaited(control.sink.close());
      throw const SocketException('画面通道连接失败，请重试');
    }

    if (generation != _generation) {
      unawaited(control.sink.close());
      unawaited(stream.sink.close());
      throw const SocketException('连接已取消');
    }
    _controlChannel = control;
    _streamChannel = stream;

    _listenChannels(control, stream, payload, generation);
    _startTelemetryTimers();

    send(
      const ProtocolMessage(
        type: ProtocolMessage.typeHello,
        payload: <String, dynamic>{'role': 'viewer'},
      ),
    );

    _emitPhase(ViewerConnectionPhase.connected);
    return reachableIp;
  }

  void _emitPhase(ViewerConnectionPhase phase) {
    if (!_disposed) _phaseController.add(phase);
  }

  /// Clears the picture so a dead or stopped cast never looks like a live one.
  void clearLiveFrame() {
    if (!_disposed) liveFrameNotifier.value = null;
  }

  void _handleConnectionLost(PairingPayload payload, int generation) {
    if (_disposed || generation != _generation) return;
    final WebSocketChannel? control = _controlChannel;
    final WebSocketChannel? stream = _streamChannel;
    final int next = _resetConnection();
    unawaited(control?.sink.close());
    unawaited(stream?.sink.close());
    _emitPhase(ViewerConnectionPhase.reconnecting);
    _scheduleReconnect(payload, next, 1);
  }

  void _scheduleReconnect(PairingPayload payload, int generation, int attempt) {
    if (attempt > _maxReconnectAttempts) {
      _emitPhase(ViewerConnectionPhase.error);
      return;
    }
    _reconnectTimer = Timer(Duration(seconds: attempt.clamp(1, 4)), () async {
      if (_disposed || generation != _generation) return;
      try {
        await _open(payload, generation);
      } catch (_) {
        if (!_disposed && generation == _generation) {
          _scheduleReconnect(payload, generation, attempt + 1);
        }
      }
    });
  }

  /// Detaches the current sockets, timers and picture; returns the new generation.
  int _resetConnection() {
    _generation += 1;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    _fpsTimer?.cancel();
    _fpsTimer = null;
    _controlChannel = null;
    _streamChannel = null;
    _framesInLastSecond = 0;
    if (!_disposed) {
      fpsNotifier.value = 0;
      rttMsNotifier.value = 0;
      liveFrameNotifier.value = null;
    }
    return _generation;
  }

  Future<String?> _probeFastestIp(List<String> ips, int port) async {
    final Completer<String?> completer = Completer<String?>();
    int remaining = ips.length;

    for (final String ip in ips) {
      unawaited(() async {
        try {
          final Uri uri = Uri.parse('http://$ip:$port/health');
          final http.Response resp =
              await http.get(uri).timeout(const Duration(milliseconds: 2200));
          if (resp.statusCode == 200) {
            final Map<String, dynamic> body =
                jsonDecode(resp.body) as Map<String, dynamic>;
            if (body['app'] == 'camlink' && !completer.isCompleted) {
              completer.complete(ip);
              return;
            }
          }
        } catch (_) {
          // Probe failed on this interface; wait for others.
        } finally {
          remaining -= 1;
          if (remaining == 0 && !completer.isCompleted) {
            completer.complete(null);
          }
        }
      }());
    }

    return completer.future;
  }

  void _listenChannels(
    WebSocketChannel control,
    WebSocketChannel stream,
    PairingPayload payload,
    int generation,
  ) {
    control.stream.listen(
      (dynamic data) {
        if (data is! String || _disposed || generation != _generation) {
          return;
        }
        try {
          final ProtocolMessage msg = ProtocolMessage.fromJsonString(data);
          if (msg.type == ProtocolMessage.typePong) {
            final int? sentAt = (msg.payload['t'] as num?)?.toInt();
            if (sentAt != null) {
              final int rtt =
                  DateTime.now().millisecondsSinceEpoch - sentAt;
              rttMsNotifier.value = rtt.clamp(1, 9999);
            }
            return;
          }
          _incomingMessagesController.add(msg);
        } catch (_) {}
      },
      onDone: () => _handleConnectionLost(payload, generation),
      onError: (_) => _handleConnectionLost(payload, generation),
    );

    stream.stream.listen(
      (dynamic data) {
        if (_disposed || generation != _generation) return;
        // Acknowledge so the Host can skip frames when this link is slow.
        stream.sink.add('a');
        if (data is Uint8List) {
          _framesInLastSecond += 1;
          liveFrameNotifier.value = data;
        } else if (data is List<int>) {
          _framesInLastSecond += 1;
          liveFrameNotifier.value = Uint8List.fromList(data);
        }
      },
      onDone: () => _handleConnectionLost(payload, generation),
      onError: (_) => _handleConnectionLost(payload, generation),
    );
  }

  void _startTelemetryTimers() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      send(
        ProtocolMessage(
          type: ProtocolMessage.typePing,
          payload: <String, dynamic>{
            't': DateTime.now().millisecondsSinceEpoch,
          },
        ),
      );
    });

    _fpsTimer?.cancel();
    _fpsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      fpsNotifier.value = _framesInLastSecond;
      _framesInLastSecond = 0;
    });
  }

  void send(ProtocolMessage message) {
    try {
      _controlChannel?.sink.add(message.encode());
    } catch (_) {}
  }

  Uri buildMediaUri(String relativePath) {
    final String cleanPath =
        relativePath.startsWith('/') ? relativePath : '/$relativePath';
    final String encodedToken = Uri.encodeQueryComponent(_activeToken);
    return Uri.parse(
      'http://$_activeHostIp:$_activePort$cleanPath?token=$encodedToken',
    );
  }

  Future<Uint8List?> fetchThumbnailBytes(CapturedMediaItem item) async {
    if (_activeHostIp == null) {
      return null;
    }
    try {
      final http.Response resp = await http
          .get(buildMediaUri(item.thumbPath))
          .timeout(const Duration(seconds: 5));
      if (resp.statusCode == 200) {
        return resp.bodyBytes;
      }
    } catch (_) {}
    return null;
  }

  /// Streams the lossless full-resolution photo/video from Host to a local
  /// temporary file so it can be written straight into the Viewer's Photos / MediaStore.
  Future<File> downloadFullOriginalToTempFile(CapturedMediaItem item) async {
    if (_activeHostIp == null) {
      throw StateError('尚未连接到拍摄端');
    }
    final http.Client client = http.Client();
    try {
      final http.Request req = http.Request('GET', buildMediaUri(item.fullPath));
      final http.StreamedResponse resp =
          await client.send(req).timeout(const Duration(seconds: 25));
      if (resp.statusCode != 200) {
        throw HttpException('拉取原图失败 (HTTP ${resp.statusCode})');
      }
      final Directory tempDir = await getTemporaryDirectory();
      final String ext = item.isVideo ? 'mp4' : 'jpg';
      final File outFile = File('${tempDir.path}/camlink_${item.id}.$ext');
      final IOSink sink = outFile.openWrite();
      await resp.stream.pipe(sink);
      await sink.close();
      return outFile;
    } finally {
      client.close();
    }
  }

  Future<void> disconnect() async {
    final WebSocketChannel? control = _controlChannel;
    final WebSocketChannel? stream = _streamChannel;
    _resetConnection();
    _activeHostIp = null;
    await control?.sink.close();
    await stream?.sink.close();
  }

  Future<void> dispose() async {
    final Future<void> closing = disconnect();
    _disposed = true;
    await closing;
    liveFrameNotifier.dispose();
    rttMsNotifier.dispose();
    fpsNotifier.dispose();
    await _incomingMessagesController.close();
    await _phaseController.close();
  }
}
