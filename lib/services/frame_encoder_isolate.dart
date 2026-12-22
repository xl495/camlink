import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:camera/camera.dart';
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

/// Persistent background Isolate encoder that converts live `CameraImage`
/// frames (`YUV420` on Android, `BGRA8888` on iOS) directly at downsampled
/// stride into low-latency JPEG frames without blocking the UI thread.
///
/// Uses strict single-in-flight backpressure (`isBusy`) so frames never queue
/// up when wireless signal fluctuates, keeping glass-to-glass latency minimal.
class FrameEncoderIsolate {
  Isolate? _isolate;
  SendPort? _workerPort;
  ReceivePort? _receivePort;
  bool _isEncodingFrame = false;

  int targetLongSide = 720;
  int jpegQuality = 66;

  final Map<int, Completer<Object?>> _pendingJobs = <int, Completer<Object?>>{};
  int _nextJobId = 1;

  bool get isBusy => _isEncodingFrame;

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

  /// Converts and encodes [cameraImage] if the worker is currently idle.
  /// Returns `null` immediately if a frame is already in flight (zero queue lag).
  Future<Uint8List?> encodeLiveCameraFrame({
    required CameraImage cameraImage,
    required int sensorOrientation,
    required bool isFrontCamera,
  }) async {
    if (_isEncodingFrame || _workerPort == null) {
      return null;
    }
    _isEncodingFrame = true;
    try {
      final int jobId = _nextJobId++;
      final Completer<Object?> completer = Completer<Object?>();
      _pendingJobs[jobId] = completer;

      final List<TransferableTypedData> planesData = cameraImage.planes
          .map((Plane p) => TransferableTypedData.fromList(<Uint8List>[p.bytes]))
          .toList();
      final List<int> bytesPerRow =
          cameraImage.planes.map((Plane p) => p.bytesPerRow).toList();
      final List<int> bytesPerPixel =
          cameraImage.planes.map((Plane p) => p.bytesPerPixel ?? 1).toList();

      _workerPort!.send(<String, Object?>{
        'kind': 'frame',
        'id': jobId,
        'width': cameraImage.width,
        'height': cameraImage.height,
        'formatGroup': cameraImage.format.group.name,
        'planes': planesData,
        'bytesPerRow': bytesPerRow,
        'bytesPerPixel': bytesPerPixel,
        'rotation': sensorOrientation,
        'mirrorHorizontal': isFrontCamera,
        'targetLongSide': targetLongSide,
        'quality': jpegQuality,
      });

      final Object? result = await completer.future;
      if (result is TransferableTypedData) {
        return result.materialize().asUint8List();
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      _isEncodingFrame = false;
    }
  }

  /// Generates a fast ~180-250KB preview thumbnail (`maxLongSide = 1080`) in
  /// the background Isolate right after `takePicture()` completes.
  Future<ThumbnailResult?> generatePhotoThumbnail(String filePath) async {
    if (_workerPort == null) {
      await start();
    }
    final int jobId = _nextJobId++;
    final Completer<Object?> completer = Completer<Object?>();
    _pendingJobs[jobId] = completer;

    _workerPort!.send(<String, Object?>{
      'kind': 'thumb',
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

    final img.JpegEncoder encoder = img.JpegEncoder(quality: 66);

    workerReceivePort.listen((dynamic rawMsg) async {
      if (rawMsg is! Map<String, Object?>) {
        return;
      }
      final String kind = (rawMsg['kind'] as String?) ?? '';
      final int jobId = (rawMsg['id'] as int?) ?? 0;

      try {
        if (kind == 'frame') {
          final Uint8List? encoded = _processLiveFrame(rawMsg, encoder);
          mainSendPort.send(<String, Object?>{
            'id': jobId,
            'data': encoded != null
                ? TransferableTypedData.fromList(<Uint8List>[encoded])
                : null,
          });
        } else if (kind == 'thumb') {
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

          final img.JpegEncoder thumbEncoder = img.JpegEncoder(quality: 80);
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
        }
      } catch (e) {
        mainSendPort.send(<String, Object?>{
          'id': jobId,
          'error': e.toString(),
        });
      }
    });
  }

  static Uint8List? _processLiveFrame(
    Map<String, Object?> msg,
    img.JpegEncoder encoder,
  ) {
    final int srcW = msg['width']! as int;
    final int srcH = msg['height']! as int;
    final String formatGroup = msg['formatGroup']! as String;
    final List<TransferableTypedData> ttdPlanes =
        (msg['planes']! as List<Object?>).cast<TransferableTypedData>();
    final List<Uint8List> planes = ttdPlanes
        .map((TransferableTypedData t) => t.materialize().asUint8List())
        .toList();
    final List<int> bytesPerRow =
        (msg['bytesPerRow']! as List<Object?>).cast<int>();
    final List<int> bytesPerPixel =
        (msg['bytesPerPixel']! as List<Object?>).cast<int>();
    final int rotation = (msg['rotation'] as int?) ?? 0;
    final bool mirrorHorizontal = (msg['mirrorHorizontal'] as bool?) ?? false;
    final int maxSide = (msg['targetLongSide'] as int?) ?? 720;
    final int quality = (msg['quality'] as int?) ?? 66;

    if (planes.isEmpty) {
      return null;
    }

    if (formatGroup == 'jpeg') {
      return planes.first;
    }

    final int srcLong = srcW > srcH ? srcW : srcH;
    final int step = (srcLong > maxSide) ? (srcLong / maxSide).ceil() : 1;
    final int dstW = srcW ~/ step;
    final int dstH = srcH ~/ step;
    if (dstW <= 0 || dstH <= 0) {
      return null;
    }

    img.Image image = img.Image(width: dstW, height: dstH);

    if (formatGroup == 'bgra8888') {
      final Uint8List p0 = planes[0];
      final int rowStride = bytesPerRow[0];
      for (int dy = 0; dy < dstH; dy++) {
        final int sy = dy * step;
        final int rowOffset = sy * rowStride;
        for (int dx = 0; dx < dstW; dx++) {
          final int idx = rowOffset + (dx * step) * 4;
          if (idx + 2 < p0.length) {
            final int b = p0[idx];
            final int g = p0[idx + 1];
            final int r = p0[idx + 2];
            image.setPixelRgb(dx, dy, r, g, b);
          }
        }
      }
    } else if (planes.length >= 3) {
      // Android YUV_420_888 (3 planes, planar or semi-planar interleaved)
      final Uint8List yPlane = planes[0];
      final Uint8List uPlane = planes[1];
      final Uint8List vPlane = planes[2];
      final int yRowStride = bytesPerRow[0];
      final int uvRowStride = bytesPerRow[1];
      final int uvPixelStride = bytesPerPixel[1];

      for (int dy = 0; dy < dstH; dy++) {
        final int sy = dy * step;
        final int yRow = sy * yRowStride;
        final int uvRow = (sy >> 1) * uvRowStride;
        for (int dx = 0; dx < dstW; dx++) {
          final int sx = dx * step;
          final int yIdx = yRow + sx;
          final int uvIdx = uvRow + (sx >> 1) * uvPixelStride;
          if (yIdx < yPlane.length &&
              uvIdx < uPlane.length &&
              uvIdx < vPlane.length) {
            final int yVal = yPlane[yIdx];
            final int uVal = uPlane[uvIdx] - 128;
            final int vVal = vPlane[uvIdx] - 128;

            int r = (yVal + ((1436 * vVal) >> 10)).clamp(0, 255);
            int g =
                (yVal - ((352 * uVal + 731 * vVal) >> 10)).clamp(0, 255);
            int b = (yVal + ((1815 * uVal) >> 10)).clamp(0, 255);
            image.setPixelRgb(dx, dy, r, g, b);
          }
        }
      }
    } else if (planes.length == 1) {
      // NV21 single-buffer fallback
      final Uint8List buf = planes[0];
      final int uvStart = srcW * srcH;
      for (int dy = 0; dy < dstH; dy++) {
        final int sy = dy * step;
        final int yRow = sy * srcW;
        final int uvRow = uvStart + (sy >> 1) * srcW;
        for (int dx = 0; dx < dstW; dx++) {
          final int sx = dx * step;
          final int yIdx = yRow + sx;
          final int uvIdx = uvRow + (sx & ~1);
          if (yIdx < uvStart && uvIdx + 1 < buf.length) {
            final int yVal = buf[yIdx];
            final int vVal = buf[uvIdx] - 128;
            final int uVal = buf[uvIdx + 1] - 128;
            int r = (yVal + ((1436 * vVal) >> 10)).clamp(0, 255);
            int g =
                (yVal - ((352 * uVal + 731 * vVal) >> 10)).clamp(0, 255);
            int b = (yVal + ((1815 * uVal) >> 10)).clamp(0, 255);
            image.setPixelRgb(dx, dy, r, g, b);
          }
        }
      }
    } else {
      return null;
    }

    if (rotation == 90 || rotation == 180 || rotation == 270) {
      image = img.copyRotate(image, angle: rotation);
    }
    if (mirrorHorizontal) {
      image = img.flipHorizontal(image);
    }

    encoder.setQuality(quality);
    return encoder.encode(image, chroma: img.JpegChroma.yuv420);
  }
}
