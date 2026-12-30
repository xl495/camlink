import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/protocol_message.dart';
import 'pc_web_portal.dart';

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

/// Phone-embedded HTTP + dual WebSocket + MJPEG server running on the Camera Host.
///
/// Endpoints:
/// - `GET /`                    -> Zero-install PC Web Monitor & Mouse Remote Control
/// - `GET /webcam`              -> Zero-UI edge-to-edge wireless webcam page (OBS Browser Source)
/// - `GET /mjpeg?token=..`      -> Standard multipart MJPEG stream (OBS Virtual Camera / VLC)
/// - `GET /health`              -> Fast reachability probe for multi-IP QR codes
/// - `GET /ws/control?token=..` -> JSON control commands & whitelist privacy telemetry
/// - `GET /ws/stream?token=..`  -> Low-latency binary JPEG frame broadcast
/// - `GET /media/thumb/<id>`    -> Instant ~200KB preview thumbnail
/// - `GET /media/full/<id>`     -> Streaming download of full-res OEM original
class HostLocalServer {
  static const String _mjpegBoundary = 'camlinkframe';

  HttpServer? _server;
  String _sessionToken = '';
  String _hostName = 'CamLink Host';

  final Set<WebSocketChannel> _controlClients = <WebSocketChannel>{};
  final Set<WebSocketChannel> _streamClients = <WebSocketChannel>{};

  /// Frames sent but not yet acknowledged, per stream client. Clients answer
  /// each frame with a tiny message; slow ones skip frames instead of building
  /// up an ever-growing delay. Clients that never answer are not throttled.
  final Map<WebSocketChannel, int> _unackedFrames = <WebSocketChannel, int>{};
  final Set<WebSocketChannel> _ackingClients = <WebSocketChannel>{};
  static const int _maxUnackedFrames = 4;
  static const Duration _socketPing = Duration(seconds: 5);
  final Set<StreamController<List<int>>> _mjpegClients =
      <StreamController<List<int>>>{};
  final Map<String, RegisteredMediaFile> _mediaRegistry =
      <String, RegisteredMediaFile>{};

  final StreamController<ProtocolMessage> _incomingMessagesController =
      StreamController<ProtocolMessage>.broadcast();
  final StreamController<int> _clientCountController =
      StreamController<int>.broadcast();

  Stream<ProtocolMessage> get incomingMessages =>
      _incomingMessagesController.stream;
  Stream<int> get clientCountStream => _clientCountController.stream;

  int get connectedViewerCount =>
      _controlClients.length + _mjpegClients.length;
  bool get hasStreamSubscribers =>
      _streamClients.isNotEmpty || _mjpegClients.isNotEmpty;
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
      pingInterval: _socketPing,
    );

    final Handler streamWsHandler = webSocketHandler(
      (WebSocketChannel channel, String? subprotocol) {
        _handleStreamConnection(channel);
      },
      pingInterval: _socketPing,
    );

    FutureOr<Response> router(Request request) async {
      final List<String> segments = request.url.pathSegments;

      // 1. Zero-install PC Browser Monitor & Mouse Remote Control
      if (request.method == 'GET' &&
          (request.url.path.isEmpty || request.url.path == 'pc')) {
        final String providedToken =
            request.url.queryParameters['token'] ?? '';
        return Response.ok(
          PcWebPortal.buildMonitorHtml(
            hostName: _hostName,
            initialToken: providedToken,
          ),
          headers: const <String, String>{
            'content-type': 'text/html; charset=utf-8',
            'cache-control': 'no-store',
          },
        );
      }

      // 2. Clean Fullscreen Wireless Webcam Page (for OBS Browser Source / Chrome Tab)
      if (request.method == 'GET' && request.url.path == 'webcam') {
        final String providedToken =
            request.url.queryParameters['token'] ?? '';
        return Response.ok(
          PcWebPortal.buildCleanWebcamHtml(initialToken: providedToken),
          headers: const <String, String>{
            'content-type': 'text/html; charset=utf-8',
            'cache-control': 'no-store',
          },
        );
      }

      // 3. Standard HTTP Multipart MJPEG Video Stream (for OBS Media Source / Virtual Cam / VLC)
      if (request.method == 'GET' && request.url.path == 'mjpeg') {
        if (!_verifyToken(request)) {
          return Response.forbidden('Invalid session token');
        }
        return _handleMjpegConnection();
      }

      // 4. Health & Fast Multi-IP Probe
      if (request.method == 'GET' && request.url.path == 'health') {
        return Response.ok(
          jsonEncode(<String, dynamic>{
            'ok': true,
            'app': 'camlink',
            'hostName': _hostName,
            'viewers': connectedViewerCount,
          }),
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
            'access-control-allow-origin': '*',
          },
        );
      }

      // 5. Control & Binary Stream WebSockets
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

      // 6. Two-Tier OEM Photo Sync (Instant Thumbnail + Lossless Original)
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

  Uint8List? _lastVideoFrame;

  Response _handleMjpegConnection() {
    late final StreamController<List<int>> controller;
    controller = StreamController<List<int>>(
      onCancel: () {
        if (_mjpegClients.remove(controller)) {
          _notifyViewerCount();
        }
      },
    );
    _mjpegClients.add(controller);
    _notifyViewerCount();

    // Immediately push either the latest cached frame or a CRLF preamble so
    // shelf_io flushes the 200 OK multipart headers onto the wire right away
    // (critical for OBS Studio / browser <img> immediate connection).
    final Uint8List? cached = _lastVideoFrame;
    if (cached != null && cached.isNotEmpty) {
      _writeMjpegFrame(controller, cached);
    } else {
      controller.add(const <int>[13, 10]);
    }

    return Response.ok(
      controller.stream,
      headers: const <String, String>{
        'content-type':
            'multipart/x-mixed-replace; boundary=$_mjpegBoundary',
        'cache-control': 'no-cache, no-store, must-revalidate',
        'pragma': 'no-cache',
        'connection': 'keep-alive',
        'access-control-allow-origin': '*',
      },
      context: const <String, Object>{
        'shelf.io.buffer_output': false,
      },
    );
  }

  void _writeMjpegFrame(
    StreamController<List<int>> client,
    Uint8List jpegBytes,
  ) {
    final Uint8List header = utf8.encode(
      '--$_mjpegBoundary\r\n'
      'Content-Type: image/jpeg\r\n'
      'Content-Length: ${jpegBytes.length}\r\n\r\n',
    );
    client.add(header);
    client.add(jpegBytes);
    client.add(const <int>[13, 10]);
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
    _notifyViewerCount();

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
        } catch (_) {}
      },
      onDone: () => _removeControlClient(channel),
      onError: (_) => _removeControlClient(channel),
    );
  }

  void _removeControlClient(WebSocketChannel channel) {
    if (_controlClients.remove(channel)) {
      _notifyViewerCount();
    }
  }

  void _handleStreamConnection(WebSocketChannel channel) {
    _streamClients.add(channel);
    channel.stream.listen(
      (_) {
        _ackingClients.add(channel);
        final int pending = _unackedFrames[channel] ?? 0;
        _unackedFrames[channel] = pending > 0 ? pending - 1 : 0;
      },
      onDone: () => _removeStreamClient(channel),
      onError: (_) => _removeStreamClient(channel),
    );
  }

  void _removeStreamClient(WebSocketChannel channel) {
    _streamClients.remove(channel);
    _unackedFrames.remove(channel);
    _ackingClients.remove(channel);
  }

  /// Drops the cached frame so new clients never see a picture from before the
  /// cast stopped or the privacy shield kicked in.
  void clearLastFrame() => _lastVideoFrame = null;

  void _notifyViewerCount() {
    if (!_clientCountController.isClosed) {
      _clientCountController.add(connectedViewerCount);
    }
  }

  /// Sends a control message to all connected Viewers (Android app + PC browser).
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

  /// Broadcasts an encoded live JPEG frame to WebSocket stream clients AND
  /// HTTP multipart MJPEG clients (OBS Studio / Virtual Camera / Browser).
  void broadcastVideoFrame(Uint8List jpegBytes) {
    _lastVideoFrame = jpegBytes;

    if (_streamClients.isNotEmpty) {
      for (final WebSocketChannel client
          in List<WebSocketChannel>.from(_streamClients)) {
        final int pending = _unackedFrames[client] ?? 0;
        if (_ackingClients.contains(client) && pending >= _maxUnackedFrames) {
          continue;
        }
        try {
          client.sink.add(jpegBytes);
          _unackedFrames[client] = pending + 1;
        } catch (_) {
          _removeStreamClient(client);
        }
      }
    }

    if (_mjpegClients.isNotEmpty) {
      for (final StreamController<List<int>> client
          in List<StreamController<List<int>>>.from(_mjpegClients)) {
        if (client.isClosed || client.isPaused) {
          continue;
        }
        try {
          _writeMjpegFrame(client, jpegBytes);
        } catch (_) {
          _mjpegClients.remove(client);
          _notifyViewerCount();
        }
      }
    }
  }

  /// Registers a newly captured OEM photo so Android & PC Viewers can preview
  /// and pull the lossless original file over HTTP.
  void registerCapturedMedia(RegisteredMediaFile media) {
    _mediaRegistry[media.item.id] = media;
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
    for (final StreamController<List<int>> m
        in List<StreamController<List<int>>>.from(_mjpegClients)) {
      await m.close();
    }
    _controlClients.clear();
    _streamClients.clear();
    _unackedFrames.clear();
    _ackingClients.clear();
    _lastVideoFrame = null;
    _mjpegClients.clear();
    await _server?.close(force: true);
    _server = null;
  }

  Future<void> dispose() async {
    await stop();
    await _incomingMessagesController.close();
    await _clientCountController.close();
  }
}
