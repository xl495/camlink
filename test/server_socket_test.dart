import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:camlink/models/camera_capabilities.dart';
import 'package:camlink/models/pairing_payload.dart';
import 'package:camlink/models/protocol_message.dart';
import 'package:camlink/services/host_local_server.dart';
import 'package:camlink/services/viewer_client_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PairingPayload QR & Protocol Serialization', () {
    test('round-trips multi-IP and outdoor hotspot credentials via camlink:// QR URI', () {
      const PairingPayload original = PairingPayload(
        hostName: 'iPhone 16 Pro',
        platform: 'iOS',
        ips: <String>['172.20.10.1', '192.168.1.25'],
        port: 8765,
        token: 'a1b2c3d4',
        hotspotSsid: 'AndroidShare_4821',
        hotspotPassword: 'secretPassword99',
      );

      final String qrUri = original.toQrString();
      expect(qrUri, startsWith('camlink://pair?d='));

      final PairingPayload? parsed = PairingPayload.tryParseQr(qrUri);
      expect(parsed, isNotNull);
      expect(parsed!.hostName, equals('iPhone 16 Pro'));
      expect(parsed.platform, equals('iOS'));
      expect(parsed.ips, equals(<String>['172.20.10.1', '192.168.1.25']));
      expect(parsed.port, equals(8765));
      expect(parsed.token, equals('a1b2c3d4'));
      expect(parsed.hasHotspotCredentials, isTrue);
      expect(parsed.hotspotSsid, equals('AndroidShare_4821'));
      expect(parsed.hotspotPassword, equals('secretPassword99'));
    });

    test('serializes normalized overlay pose boxes and capabilities accurately', () {
      const OverlayStroke box = OverlayStroke(
        id: 'box1',
        points: <Offset>[Offset(0.2, 0.25), Offset(0.8, 0.9)],
        colorValue: 0xFF30D158,
        isRectBox: true,
        label: '理想人物站位框',
      );

      final ProtocolMessage msg = ProtocolMessage.overlaySync(
        showGrid: true,
        strokes: <OverlayStroke>[box],
      );
      final ProtocolMessage decoded =
          ProtocolMessage.fromJsonString(msg.encode());

      expect(decoded.type, equals(ProtocolMessage.typeOverlaySync));
      expect(decoded.payload['showGrid'], isTrue);
      final List<dynamic> rawStrokes =
          decoded.payload['strokes'] as List<dynamic>;
      final OverlayStroke restored =
          OverlayStroke.fromJson(rawStrokes.first as Map<String, dynamic>);
      expect(restored.isRectBox, isTrue);
      expect(restored.label, equals('理想人物站位框'));
      expect(restored.points.first.dx, closeTo(0.2, 0.001));
      expect(restored.points.last.dy, closeTo(0.9, 0.001));
    });
  });

  group('End-to-End HostLocalServer <-> ViewerClientService Live Socket Flow', () {
    late HostLocalServer server;
    late ViewerClientService viewer;
    late Directory tempDir;

    setUp(() async {
      HttpOverrides.global = null;
      server = HostLocalServer();
      viewer = ViewerClientService();
      tempDir = await Directory.systemTemp.createTemp('camlink_test_');
    });

    tearDown(() async {
      await viewer.dispose();
      await server.dispose();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('probes fastest IP, streams binary viewfinder frames, exchanges shutter/nudge commands, and syncs photos', () async {
      final int port = await server.start(
        sessionToken: 'tok12345',
        hostName: 'Test Camera Host',
        preferredPort: 0,
      );

      final List<ProtocolMessage> hostReceived = <ProtocolMessage>[];
      final List<ProtocolMessage> viewerReceived = <ProtocolMessage>[];
      final StreamSubscription<ProtocolMessage> hostSub =
          server.incomingMessages.listen(hostReceived.add);
      final StreamSubscription<ProtocolMessage> viewerSub =
          viewer.incomingMessages.listen(viewerReceived.add);

      final PairingPayload payload = PairingPayload(
        hostName: 'Test Camera Host',
        platform: 'Android',
        ips: <String>['127.0.0.1'],
        port: port,
        token: 'tok12345',
      );

      final String connectedIp = await viewer.connect(payload);
      expect(connectedIp, equals('127.0.0.1'));

      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(server.connectedViewerCount, equals(1));
      expect(server.hasStreamSubscribers, isTrue);

      // 1. Viewer -> Host remote shutter with 3s pocket-hide delay & nudge
      viewer.send(ProtocolMessage.shutter(delaySec: 3));
      viewer.send(ProtocolMessage.directionNudge(DirectionNudge.crouchLow));
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(
        hostReceived.any((ProtocolMessage m) =>
            m.type == ProtocolMessage.typeShutter &&
            m.payload['delaySec'] == 3),
        isTrue,
      );
      expect(
        hostReceived.any((ProtocolMessage m) =>
            m.type == ProtocolMessage.typeDirectionNudge &&
            m.payload['nudge'] == DirectionNudge.crouchLow.name),
        isTrue,
      );

      // 2. Host -> Viewer capabilities & binary video frame broadcast
      server.broadcastControl(
        ProtocolMessage.capabilities(
          CameraCapabilities.initial().copyWith(currentZoom: 2.0),
        ),
      );
      final Uint8List fakeJpegFrame =
          Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 0xFF, 0xD9]);
      server.broadcastVideoFrame(fakeJpegFrame);
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(viewer.liveFrameNotifier.value, equals(fakeJpegFrame));
      expect(
        viewerReceived.any(
          (ProtocolMessage m) => m.type == ProtocolMessage.typeCapabilities,
        ),
        isTrue,
      );

      // 3. Host -> Viewer two-tier photo registration & lossless HTTP pull
      final File fullPhotoFile = File('${tempDir.path}/full_48mp.jpg');
      final Uint8List fullBytes =
          Uint8List.fromList(List<int>.generate(4096, (int i) => i % 256));
      await fullPhotoFile.writeAsBytes(fullBytes);
      final Uint8List thumbBytes =
          Uint8List.fromList(List<int>.generate(256, (int i) => 255 - i));

      const CapturedMediaItem item = CapturedMediaItem(
        id: 'shot001',
        timestampMs: 1700000000000,
        thumbPath: '/media/thumb/shot001',
        fullPath: '/media/full/shot001',
        isVideo: false,
        width: 4032,
        height: 3024,
        fileSizeBytes: 4096,
      );

      server.registerCapturedMedia(
        RegisteredMediaFile(
          item: item,
          fullFilePath: fullPhotoFile.path,
          thumbnailBytes: thumbBytes,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(
        viewerReceived.any(
          (ProtocolMessage m) => m.type == ProtocolMessage.typeMediaReady,
        ),
        isTrue,
      );

      final Uint8List? fetchedThumb = await viewer.fetchThumbnailBytes(item);
      expect(fetchedThumb, equals(thumbBytes));

      await hostSub.cancel();
      await viewerSub.cancel();
    });
  });
}
