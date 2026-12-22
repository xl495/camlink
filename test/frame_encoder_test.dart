import 'dart:io';
import 'dart:typed_data';

import 'package:camlink/services/frame_encoder_isolate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  group('FrameEncoderIsolate Thumbnail & Resizing Pipeline', () {
    late FrameEncoderIsolate encoder;
    late Directory tempDir;

    setUp(() async {
      encoder = FrameEncoderIsolate();
      await encoder.start();
      tempDir = await Directory.systemTemp.createTemp('camlink_enc_test_');
    });

    tearDown(() async {
      await encoder.dispose();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('generates <=1080p JPEG thumbnail while reporting original high-res dimensions', () async {
      // Create a synthetic 2400x1600 landscape photo (simulating a multi-megapixel camera capture).
      final img.Image highRes = img.Image(width: 2400, height: 1600);
      img.fill(highRes, color: img.ColorRgb8(40, 120, 210));
      final File photoFile = File('${tempDir.path}/sample_photo.jpg');
      await photoFile.writeAsBytes(img.encodeJpg(highRes, quality: 85));

      final ThumbnailResult? result =
          await encoder.generatePhotoThumbnail(photoFile.path);
      expect(result, isNotNull);
      expect(result!.width, equals(2400));
      expect(result.height, equals(1600));
      expect(result.jpegBytes, isNotEmpty);

      // Verify returned bytes decode cleanly and were resized to maxLongSide=1080.
      final img.Image? decodedThumb = img.decodeJpg(result.jpegBytes);
      expect(decodedThumb, isNotNull);
      expect(decodedThumb!.width, equals(1080));
      expect(decodedThumb.height, equals(720));
    });

    test('preserves dimensions for images already smaller than 1080px', () async {
      final img.Image small = img.Image(width: 640, height: 480);
      img.fill(small, color: img.ColorRgb8(255, 214, 10));
      final File photoFile = File('${tempDir.path}/small_photo.jpg');
      await photoFile.writeAsBytes(img.encodeJpg(small, quality: 85));

      final ThumbnailResult? result =
          await encoder.generatePhotoThumbnail(photoFile.path);
      expect(result, isNotNull);
      expect(result!.width, equals(640));
      expect(result.height, equals(480));

      final img.Image? decodedThumb = img.decodeJpg(result.jpegBytes);
      expect(decodedThumb, isNotNull);
      expect(decodedThumb!.width, equals(640));
      expect(decodedThumb.height, equals(480));
    });

    test('returns null cleanly for corrupted image files without crashing isolate', () async {
      final File corruptFile = File('${tempDir.path}/corrupt.jpg');
      await corruptFile.writeAsBytes(Uint8List.fromList(<int>[1, 2, 3, 4, 5]));

      final ThumbnailResult? result =
          await encoder.generatePhotoThumbnail(corruptFile.path);
      expect(result, isNull);
    });
  });
}
