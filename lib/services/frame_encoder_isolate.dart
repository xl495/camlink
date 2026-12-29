import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

class ThumbnailResult {
  const ThumbnailResult({
    required this.jpegBytes,
    required this.width,
    required this.height,
  });

  final Uint8List jpegBytes;
  final int width;
  final int height;
}

/// Persistent background Isolate that generates fast ~1080p JPEG preview
/// thumbnails from full-resolution OEM Camera photos without blocking the UI
/// or the live screen-cast socket stream.
class FrameEncoderIsolate {
  Isolate? _isolate;
  SendPort? _workerPort;
  ReceivePort? _receivePort;

  final Map<int, Completer<Object?>> _pendingJobs = <int, Completer<Object?>>{};
  int _nextJobId = 1;

  Future<void> start() async {
    if (_isolate != null) {
      return;
    }
    final ReceivePort receivePort = ReceivePort();
    _receivePort = receivePort;
    final Completer<SendPort> readyCompleter = Completer<SendPort>();

    receivePort.listen((dynamic message) {
      if (message is SendPort) {
        if (!readyCompleter.isCompleted) {
          readyCompleter.complete(message);
        }
        return;
      }
      if (message is Map<String, Object?>) {
        final int jobId = (message['id'] as int?) ?? 0;
        final Completer<Object?>? completer = _pendingJobs.remove(jobId);
        if (completer != null && !completer.isCompleted) {
          final Object? err = message['error'];
          if (err != null) {
            completer.completeError(err);
          } else {
            completer.complete(message['data']);
          }
        }
      }
    });

    _isolate = await Isolate.spawn(_isolateMain, receivePort.sendPort);
    _workerPort = await readyCompleter.future;
  }

  /// Generates a fast ~200KB preview thumbnail (`maxLongSide = 1080`) in the
  /// background Isolate while reporting the original high-res photo dimensions.
  Future<ThumbnailResult?> generatePhotoThumbnail(String filePath) async {
    if (_workerPort == null) {
      await start();
    }
    final int jobId = _nextJobId++;
    final Completer<Object?> completer = Completer<Object?>();
    _pendingJobs[jobId] = completer;

    _workerPort!.send(<String, Object?>{
      'id': jobId,
      'path': filePath,
    });

    try {
      final Object? res = await completer.future;
      if (res is Map<String, Object?>) {
        final TransferableTypedData ttd =
            res['bytes']! as TransferableTypedData;
        return ThumbnailResult(
          jpegBytes: ttd.materialize().asUint8List(),
          width: (res['width'] as int?) ?? 0,
          height: (res['height'] as int?) ?? 0,
        );
      }
    } catch (_) {}
    return null;
  }

  Future<void> dispose() async {
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _workerPort = null;
    _receivePort?.close();
    _receivePort = null;
    _pendingJobs.clear();
  }

  static void _isolateMain(SendPort mainSendPort) {
    final ReceivePort workerReceivePort = ReceivePort();
    mainSendPort.send(workerReceivePort.sendPort);

    final img.JpegEncoder thumbEncoder = img.JpegEncoder(quality: 80);

    workerReceivePort.listen((dynamic rawMsg) async {
      if (rawMsg is! Map<String, Object?>) {
        return;
      }
      final int jobId = (rawMsg['id'] as int?) ?? 0;

      try {
        final String path = rawMsg['path']! as String;
        final Uint8List rawBytes = await File(path).readAsBytes();
        final img.Image? decoded = img.decodeImage(rawBytes);
        if (decoded == null) {
          mainSendPort.send(<String, Object?>{'id': jobId, 'data': null});
          return;
        }
        final img.Image oriented = img.bakeOrientation(decoded);
        final int origW = oriented.width;
        final int origH = oriented.height;
        final img.Image resized = (origW >= origH && origW > 1080)
            ? img.copyResize(oriented, width: 1080)
            : (origH > origW && origH > 1080)
                ? img.copyResize(oriented, height: 1080)
                : oriented;

        final Uint8List thumbBytes =
            thumbEncoder.encode(resized, chroma: img.JpegChroma.yuv420);

        mainSendPort.send(<String, Object?>{
          'id': jobId,
          'data': <String, Object?>{
            'bytes': TransferableTypedData.fromList(<Uint8List>[thumbBytes]),
            'width': origW,
            'height': origH,
          },
        });
      } catch (e) {
        mainSendPort.send(<String, Object?>{
          'id': jobId,
          'error': e.toString(),
        });
      }
    });
  }
}
