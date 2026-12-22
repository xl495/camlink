import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/protocol_message.dart';

class RegisteredMediaFile {
  const RegisteredMediaFile({
    required this.item,
    required this.fullFilePath,
    required this.thumbnailBytes,
  });

  final CapturedMediaItem item;
  final String fullFilePath;
  final Uint8List thumbnailBytes;
}

/// Phone-embedded HTTP + dual WebSocket server running on the Camera Host.
///
/// Endpoints:
/// - `GET /health`              -> Fast reachability probe for multi-IP QR codes
/// - `GET /ws/control?token=..` -> JSON control commands & offline WebRTC signaling
/// - `GET /ws/stream?token=..`  -> Low-latency binary JPEG frame broadcast
/// - `GET /media/thumb/<id>`    -> Instant ~200KB preview thumbnail
/// - `GET /media/full/<id>`     -> Streaming download of 12MP/48MP lossless original
class HostLocalServer {
  HttpServer? _server;
  String _sessionToken = '';
  String _hostName = 'CamLink Host';

  final Set<WebSocketChannel> _controlClients = <WebSocketChannel>{};
  final Set<WebSocketChannel> _streamClients = <WebSocketChannel>{};
  final Map<String, RegisteredMediaFile> _mediaRegistry =
      <String, RegisteredMediaFile>{};

  final StreamController<ProtocolMessage> _incomingMessagesController =
      StreamController<ProtocolMessage>.broadcast();
  final StreamController<int> _clientCountController =
      StreamController<int>.broadcast();

  Stream<ProtocolMessage> get incomingMessages =>
      _incomingMessagesController.stream;
  Stream<int> get clientCountStream => _clientCountController.stream;

  int get connectedViewerCount => _controlClients.length;
  bool get hasStreamSubscribers => _streamClients.isNotEmpty;
  int get boundPort => _server?.port ?? 0;
  bool get isRunning => _server != null;

  Future<int> start({
    required String sessionToken,
    required String hostName,
    int preferredPort = 8765,
  }) async {
    await stop();
    _sessionToken = sessionToken;
    _hostName = hostName;

    final Handler controlWsHandler = webSocketHandler(
      (WebSocketChannel channel, String? subprotocol) {
        _handleControlConnection(channel);
      },
    );

    final Handler streamWsHandler = webSocketHandler(
      (WebSocketChannel channel, String? subprotocol) {
        _handleStreamConnection(channel);
      },
    );

    FutureOr<Response> router(Request request) async {
      final List<String> segments = request.url.pathSegments;

      if (request.method == 'GET' && request.url.path == 'health') {
        return Response.ok(
          jsonEncode(<String, dynamic>{
            'ok': true,
            'app': 'camlink',
            'hostName': _hostName,
            'viewers': _controlClients.length,
          }),
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
            'access-control-allow-origin': '*',
          },
        );
      }

      if (request.url.path == 'ws/control') {
        if (!_verifyToken(request)) {
          return Response.forbidden('Invalid session token');
        }
        return controlWsHandler(request);
      }

      if (request.url.path == 'ws/stream') {
        if (!_verifyToken(request)) {
          return Response.forbidden('Invalid session token');
        }
        return streamWsHandler(request);
      }

      if (request.method == 'GET' &&
          segments.length == 3 &&
          segments[0] == 'media') {
        if (!_verifyToken(request)) {
          return Response.forbidden('Invalid session token');
        }
        final String variant = segments[1];
        final String mediaId = segments[2];
        final RegisteredMediaFile? entry = _mediaRegistry[mediaId];
        if (entry == null) {
          return Response.notFound('Media not found');
        }

        if (variant == 'thumb') {
          return Response.ok(
            entry.thumbnailBytes,
            headers: const <String, String>{
              'content-type': 'image/jpeg',
              'cache-control': 'public, max-age=3600',
            },
          );
        }

        if (variant == 'full') {
          final File file = File(entry.fullFilePath);
          if (!await file.exists()) {
            return Response.notFound('Original file missing on host');
          }
          final int length = await file.length();
          final String contentType =
              entry.item.isVideo ? 'video/mp4' : 'image/jpeg';
          return Response.ok(
            file.openRead(),
            headers: <String, String>{
              'content-type': contentType,
              'content-length': '$length',
            },
          );
        }
      }

      return Response.notFound('CamLink local endpoint not found');
    }

    try {
      _server = await shelf_io.serve(
        router,
        InternetAddress.anyIPv4,
        preferredPort,
      );
    } on SocketException {
      _server = await shelf_io.serve(
        router,
        InternetAddress.anyIPv4,
        0,
      );
    }
    return _server!.port;
  }

  bool _verifyToken(Request request) {
    if (_sessionToken.isEmpty) {
      return true;
    }
    final String? queryToken = request.url.queryParameters['token'];
    final String? headerToken = request.headers['x-camlink-token'];
    return queryToken == _sessionToken || headerToken == _sessionToken;
  }

  void _handleControlConnection(WebSocketChannel channel) {
    _controlClients.add(channel);
    _clientCountController.add(_controlClients.length);

    channel.stream.listen(
      (dynamic data) {
        if (data is! String) {
          return;
        }
        try {
          final ProtocolMessage msg = ProtocolMessage.fromJsonString(data);
          if (msg.type == ProtocolMessage.typePing) {
            channel.sink.add(
              ProtocolMessage(
                type: ProtocolMessage.typePong,
                payload: msg.payload,
              ).encode(),
            );
            return;
          }
          _incomingMessagesController.add(msg);
        } catch (_) {
          // Ignore malformed JSON frames.
        }
      },
      onDone: () => _removeControlClient(channel),
      onError: (_) => _removeControlClient(channel),
    );
  }

  void _removeControlClient(WebSocketChannel channel) {
    if (_controlClients.remove(channel)) {
      _clientCountController.add(_controlClients.length);
    }
  }

  void _handleStreamConnection(WebSocketChannel channel) {
    _streamClients.add(channel);
    channel.stream.listen(
      (_) {},
      onDone: () => _streamClients.remove(channel),
      onError: (_) => _streamClients.remove(channel),
    );
  }

  /// Sends a control message to all connected Viewers.
  void broadcastControl(ProtocolMessage message) {
    if (_controlClients.isEmpty) {
      return;
    }
    final String encoded = message.encode();
    for (final WebSocketChannel client
        in List<WebSocketChannel>.from(_controlClients)) {
      try {
        client.sink.add(encoded);
      } catch (_) {
        _removeControlClient(client);
      }
    }
  }

  /// Broadcasts an encoded live viewfinder JPEG frame to subscribed Viewers.
  void broadcastVideoFrame(Uint8List jpegBytes) {
    if (_streamClients.isEmpty) {
      return;
    }
    for (final WebSocketChannel client
        in List<WebSocketChannel>.from(_streamClients)) {
      try {
        client.sink.add(jpegBytes);
      } catch (_) {
        _streamClients.remove(client);
      }
    }
  }

  /// Registers a newly captured photo or video so Viewers can fetch its
  /// instant thumbnail and lossless original file over HTTP.
  void registerCapturedMedia(RegisteredMediaFile media) {
    _mediaRegistry[media.item.id] = media;
    // Cap in-memory thumbnail cache to the 40 most recent shots.
    if (_mediaRegistry.length > 40) {
      final String oldestKey = _mediaRegistry.keys.first;
      _mediaRegistry.remove(oldestKey);
    }
    broadcastControl(ProtocolMessage.mediaReady(media.item));
  }

  Future<void> stop() async {
    for (final WebSocketChannel c
        in List<WebSocketChannel>.from(_controlClients)) {
      await c.sink.close();
    }
    for (final WebSocketChannel c
        in List<WebSocketChannel>.from(_streamClients)) {
      await c.sink.close();
    }
    _controlClients.clear();
    _streamClients.clear();
    await _server?.close(force: true);
    _server = null;
  }

  Future<void> dispose() async {
    await stop();
    await _incomingMessagesController.close();
    await _clientCountController.close();
  }
}
