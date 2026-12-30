import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:camlink/models/host_screen_info.dart';
import 'package:camlink/models/pairing_payload.dart';
import 'package:camlink/models/protocol_message.dart';
import 'package:camlink/services/host_local_server.dart';
import 'package:camlink/services/mdns_discovery_service.dart';
import 'package:camlink/services/viewer_client_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  group('PairingPayload QR & Screen-Cast Protocol Serialization', () {
    test('round-trips multi-IP and outdoor hotspot credentials via camlink:// QR URI', () {
      const PairingPayload original = PairingPayload(
        hostName: 'Xiaomi 15 Ultra',
        platform: 'Android',
        ips: <String>['192.168.43.1', '192.168.1.25'],
        port: 8765,
        token: 'a1b2c3d4',
        hotspotSsid: 'AndroidShare_4821',
        hotspotPassword: 'secretPassword99',
      );

      final String qrUri = original.toQrString();
      expect(qrUri, startsWith('camlink://pair?d='));

      final PairingPayload? parsed = PairingPayload.tryParseQr(qrUri);
      expect(parsed, isNotNull);
      expect(parsed!.hostName, equals('Xiaomi 15 Ultra'));
      expect(parsed.ips, equals(<String>['192.168.43.1', '192.168.1.25']));
      expect(parsed.hasHotspotCredentials, isTrue);
      expect(parsed.hotspotSsid, equals('AndroidShare_4821'));
    });

    test('round-trips HostScreenInfo whitelist privacy shield state', () {
      final HostScreenInfo original = HostScreenInfo.initial().copyWith(
        deviceName: 'Vivo X200 Ultra',
        screenWidth: 1260,
        screenHeight: 2800,
        isCasting: true,
        accessibilityEnabled: true,
        overlayEnabled: true,
        gallerySyncEnabled: true,
        whitelistEnabled: true,
        isPrivacyPaused: true,
        privacyReason: '主机已切出白名单应用，画面与远程触控已自动隐私锁定',
        qualityPreset: StreamQualityPreset.sharp1080p,
      );

      final ProtocolMessage msg = ProtocolMessage.hostScreenInfo(original);
      final ProtocolMessage decoded =
          ProtocolMessage.fromJsonString(msg.encode());
      final HostScreenInfo restored = HostScreenInfo.fromJson(decoded.payload);

      expect(restored.deviceName, equals('Vivo X200 Ultra'));
      expect(restored.isCasting, isTrue);
      expect(restored.accessibilityEnabled, isTrue);
      expect(restored.whitelistEnabled, isTrue);
      expect(restored.isPrivacyPaused, isTrue);
      expect(restored.privacyReason, contains('白名单'));
      expect(restored.qualityPreset, equals(StreamQualityPreset.sharp1080p));
      expect(restored.aspectRatio, closeTo(1260 / 2800, 0.001));
    });

    test('serializes normalized overlay pose boxes and remote touch gestures accurately', () {
      const OverlayStroke box = OverlayStroke(
        id: 'box1',
        points: <Offset>[Offset(0.2, 0.25), Offset(0.8, 0.9)],
        colorValue: 0xFF30D158,
        isRectBox: true,
        label: '理想人物站位框',
      );

      final ProtocolMessage overlayMsg = ProtocolMessage.overlaySync(
        showGrid: true,
        strokes: <OverlayStroke>[box],
      );
      final ProtocolMessage decodedOverlay =
          ProtocolMessage.fromJsonString(overlayMsg.encode());
      expect(decodedOverlay.type, equals(ProtocolMessage.typeOverlaySync));
      final List<dynamic> rawStrokes =
          decodedOverlay.payload['strokes'] as List<dynamic>;
      final OverlayStroke restored =
          OverlayStroke.fromJson(rawStrokes.first as Map<String, dynamic>);
      expect(restored.isRectBox, isTrue);
      expect(restored.label, equals('理想人物站位框'));

      final ProtocolMessage swipeMsg = ProtocolMessage.remoteSwipe(
        x1: 0.2,
        y1: 0.8,
        x2: 0.8,
        y2: 0.8,
        durationMs: 300,
      );
      final ProtocolMessage decodedSwipe =
          ProtocolMessage.fromJsonString(swipeMsg.encode());
      expect(decodedSwipe.type, equals(ProtocolMessage.typeRemoteSwipe));
      expect((decodedSwipe.payload['x2'] as num).toDouble(), closeTo(0.8, 0.001));
      expect(decodedSwipe.payload['durationMs'], equals(300));
    });
  });

  group('End-to-End HostLocalServer <-> ViewerClientService Screen-Cast Socket Flow', () {
    late HostLocalServer server;
    late ViewerClientService viewer;
    late Directory tempDir;

    setUp(() async {
      HttpOverrides.global = null;
      server = HostLocalServer();
      viewer = ViewerClientService();
      tempDir = await Directory.systemTemp.createTemp('camlink_cast_test_');
    });

    tearDown(() async {
      await viewer.dispose();
      await server.dispose();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('enforces session token auth and exposes /health endpoint', () async {
      final int port = await server.start(
        sessionToken: 'secret99',
        hostName: 'Secure Cast Host',
        preferredPort: 0,
      );

      final http.Response healthResp =
          await http.get(Uri.parse('http://127.0.0.1:$port/health'));
      expect(healthResp.statusCode, equals(200));
      final Map<String, dynamic> healthJson =
          jsonDecode(healthResp.body) as Map<String, dynamic>;
      expect(healthJson['ok'], isTrue);
      expect(healthJson['app'], equals('camlink'));

      final http.Response unauthMedia = await http.get(
        Uri.parse('http://127.0.0.1:$port/media/thumb/shot001?token=wrong'),
      );
      expect(unauthMedia.statusCode, equals(403));
    });

    test('streams screen frames, relays remote OEM tap/swipe/shutter/privacy updates, and syncs lossless OEM photos', () async {
      final int port = await server.start(
        sessionToken: 'tok12345',
        hostName: 'Test Android Cast Host',
        preferredPort: 0,
      );

      final List<ProtocolMessage> hostReceived = <ProtocolMessage>[];
      final List<ProtocolMessage> viewerReceived = <ProtocolMessage>[];
      final StreamSubscription<ProtocolMessage> hostSub =
          server.incomingMessages.listen(hostReceived.add);
      final StreamSubscription<ProtocolMessage> viewerSub =
          viewer.incomingMessages.listen(viewerReceived.add);

      final PairingPayload payload = PairingPayload(
        hostName: 'Test Android Cast Host',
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

      // 1. Viewer -> Host remote OEM touch, swipe, pinned shutter with 3s delay, open camera & nudge
      viewer.send(ProtocolMessage.remoteTap(0.45, 0.38));
      viewer.send(
        ProtocolMessage.remoteSwipe(x1: 0.7, y1: 0.82, x2: 0.3, y2: 0.82),
      );
      viewer.send(
        ProtocolMessage.remoteShutter(normX: 0.50, normY: 0.87, delaySec: 3),
      );
      viewer.send(ProtocolMessage.openCamera());
      viewer.send(ProtocolMessage.directionNudge(DirectionNudge.crouchLow));
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(
        hostReceived.any((ProtocolMessage m) =>
            m.type == ProtocolMessage.typeRemoteTap &&
            (m.payload['x'] as num).toDouble() == 0.45),
        isTrue,
      );
      expect(
        hostReceived.any(
          (ProtocolMessage m) => m.type == ProtocolMessage.typeRemoteSwipe,
        ),
        isTrue,
      );
      expect(
        hostReceived.any((ProtocolMessage m) =>
            m.type == ProtocolMessage.typeRemoteShutter &&
            m.payload['delaySec'] == 3),
        isTrue,
      );
      expect(
        hostReceived.any(
          (ProtocolMessage m) => m.type == ProtocolMessage.typeOpenCamera,
        ),
        isTrue,
      );

      // 2. Host -> Viewer screen info (including whitelist privacy toggle) & binary mirrored frame
      server.broadcastControl(
        ProtocolMessage.hostScreenInfo(
          HostScreenInfo.initial().copyWith(
            isCasting: true,
            whitelistEnabled: true,
            isPrivacyPaused: true,
          ),
        ),
      );
      final Uint8List fakeScreenFrame =
          Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 7, 8, 9, 0xFF, 0xD9]);
      server.broadcastVideoFrame(fakeScreenFrame);
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(viewer.liveFrameNotifier.value, equals(fakeScreenFrame));
      expect(
        viewerReceived.any((ProtocolMessage m) =>
            m.type == ProtocolMessage.typeHostScreenInfo &&
            m.payload['isPrivacyPaused'] == true),
        isTrue,
      );

      // 3. Host -> Viewer OEM gallery auto-sync photo registration & byte-exact HTTP download
      final File fullPhotoFile = File('${tempDir.path}/oem_50mp.jpg');
      final Uint8List fullBytes =
          Uint8List.fromList(List<int>.generate(65536, (int i) => i % 256));
      await fullPhotoFile.writeAsBytes(fullBytes);
      final Uint8List thumbBytes =
          Uint8List.fromList(List<int>.generate(512, (int i) => 255 - (i % 256)));

      const CapturedMediaItem item = CapturedMediaItem(
        id: 'oem001',
        timestampMs: 1700000000000,
        thumbPath: '/media/thumb/oem001',
        fullPath: '/media/full/oem001',
        isVideo: false,
        width: 4096,
        height: 3072,
        fileSizeBytes: 65536,
      );

      server.registerCapturedMedia(
        RegisteredMediaFile(
          item: item,
          fullFilePath: fullPhotoFile.path,
          thumbnailBytes: thumbBytes,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));

      final Uint8List? fetchedThumb = await viewer.fetchThumbnailBytes(item);
      expect(fetchedThumb, equals(thumbBytes));

      final http.Response fullResp =
          await http.get(viewer.buildMediaUri(item.fullPath));
      expect(fullResp.statusCode, equals(200));
      expect(fullResp.bodyBytes, equals(fullBytes));

      await hostSub.cancel();
      await viewerSub.cancel();
    });

    test('viewer clears the stale picture and reconnects by itself after the host comes back', () async {
      final int port = await server.start(
        sessionToken: 'tok12345',
        hostName: 'Host',
        preferredPort: 0,
      );
      final List<ViewerConnectionPhase> phases = <ViewerConnectionPhase>[];
      final StreamSubscription<ViewerConnectionPhase> sub =
          viewer.phaseStream.listen(phases.add);
      await viewer.connect(
        PairingPayload(
          hostName: 'Host',
          platform: 'Android',
          ips: const <String>['127.0.0.1'],
          port: port,
          token: 'tok12345',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));
      server.broadcastVideoFrame(Uint8List.fromList(<int>[1, 2, 3]));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(viewer.liveFrameNotifier.value, isNotNull);

      await server.stop();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(viewer.liveFrameNotifier.value, isNull);
      expect(phases.last, ViewerConnectionPhase.reconnecting);

      final int samePort = await server.start(
        sessionToken: 'tok12345',
        hostName: 'Host',
        preferredPort: port,
      );
      expect(samePort, port);
      for (int i = 0;
          i < 80 && phases.last != ViewerConnectionPhase.connected;
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(phases.last, ViewerConnectionPhase.connected);
      expect(server.connectedViewerCount, 1);

      server.broadcastVideoFrame(Uint8List.fromList(<int>[4, 5, 6]));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(viewer.liveFrameNotifier.value, <int>[4, 5, 6]);
      await sub.cancel();
    });

    test('leaving on purpose never triggers a reconnect', () async {
      final int port = await server.start(
        sessionToken: 'tok12345',
        hostName: 'Host',
        preferredPort: 0,
      );
      await viewer.connect(
        PairingPayload(
          hostName: 'Host',
          platform: 'Android',
          ips: const <String>['127.0.0.1'],
          port: port,
          token: 'tok12345',
        ),
      );
      await viewer.disconnect();
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      expect(server.connectedViewerCount, 0);
    });

    test('explains a wrong session token instead of a raw socket error', () async {
      final int port = await server.start(
        sessionToken: 'tok12345',
        hostName: 'Host',
        preferredPort: 0,
      );
      await expectLater(
        () => viewer.connect(
          PairingPayload(
            hostName: 'Host',
            platform: 'Android',
            ips: const <String>['127.0.0.1'],
            port: port,
            token: 'wrong',
          ),
        ),
        throwsA(
          isA<SocketException>().having(
            (SocketException e) => e.message,
            'message',
            contains('验证码'),
          ),
        ),
      );
    });

    test('serves PC Web Monitor (/), Clean Webcam (/webcam), and live OBS multipart /mjpeg stream', () async {
      final int port = await server.start(
        sessionToken: 'pc8888',
        hostName: 'PC Webcam Host',
        preferredPort: 0,
      );

      // 1. PC Web Monitor dashboard HTML
      final http.Response monitorResp = await http.get(
        Uri.parse('http://127.0.0.1:$port/?token=pc8888'),
      );
      expect(monitorResp.statusCode, equals(200));
      expect(monitorResp.headers['content-type'], contains('text/html'));
      expect(monitorResp.body, contains('CamLink 电脑控制台'));
      expect(monitorResp.body, contains('OBS Studio'));

      // 2. Clean fullscreen webcam page HTML
      final http.Response webcamResp = await http.get(
        Uri.parse('http://127.0.0.1:$port/webcam?token=pc8888'),
      );
      expect(webcamResp.statusCode, equals(200));
      expect(webcamResp.body, contains('/mjpeg?token='));

      // 3. Unauthorized /mjpeg rejected with 403
      final http.Response badMjpeg = await http.get(
        Uri.parse('http://127.0.0.1:$port/mjpeg?token=wrong'),
      );
      expect(badMjpeg.statusCode, equals(403));

      // 4. Authorized /mjpeg wakes up viewer count and streams valid multipart JPEG frame
      final http.Client client = http.Client();
      try {
        final http.StreamedResponse mjpegResp = await client.send(
          http.Request(
            'GET',
            Uri.parse('http://127.0.0.1:$port/mjpeg?token=pc8888'),
          ),
        );
        expect(mjpegResp.statusCode, equals(200));
        expect(
          mjpegResp.headers['content-type'],
          contains('multipart/x-mixed-replace; boundary=camlinkframe'),
        );

        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(server.connectedViewerCount, equals(1));
        expect(server.hasStreamSubscribers, isTrue);

        final Completer<List<int>> chunkCompleter = Completer<List<int>>();
        final List<int> collected = <int>[];
        final StreamSubscription<List<int>> sub = mjpegResp.stream.listen(
          (List<int> chunk) {
            collected.addAll(chunk);
            if (collected.length >= 60 && !chunkCompleter.isCompleted) {
              chunkCompleter.complete(collected);
            }
          },
        );

        final Uint8List fakeFrame = Uint8List.fromList(
          <int>[0xFF, 0xD8, 0xFF, 0xE0, 10, 20, 30, 40, 0xFF, 0xD9],
        );
        server.broadcastVideoFrame(fakeFrame);

        final List<int> received =
            await chunkCompleter.future.timeout(const Duration(seconds: 3));
        final String asAscii = latin1.decode(received);
        expect(asAscii, contains('--camlinkframe'));
        expect(asAscii, contains('Content-Type: image/jpeg'));
        expect(asAscii, contains('Content-Length: ${fakeFrame.length}'));

        await sub.cancel();
      } finally {
        client.close();
      }
    });

    test('reports smart AP-isolation diagnostic message when all candidate IPs fail', () async {
      const PairingPayload unreachable = PairingPayload(
        hostName: 'Offline Host',
        platform: 'Android',
        ips: <String>['127.0.0.1'],
        port: 1, // Unused port
        token: 'tok',
      );

      await expectLater(
        () => viewer.connect(unreachable),
        throwsA(
          isA<SocketException>().having(
            (SocketException e) => e.message,
            'message',
            contains('AP 设备隔离'),
          ),
        ),
      );
    });
  });

  group('MdnsDiscoveryService Self-Exclusion & Deduplication', () {
    test('filters out the device itself when all resolved IPs belong to selfIps', () {
      final PairingPayload? result =
          MdnsDiscoveryService.buildNormalizedPayload(
        rawServiceName: 'CamLink-Xiaomi 25098PN5AC (2)',
        port: 8765,
        attributes: const <String, String>{
          'name': 'Xiaomi 25098PN5AC',
          'ips': '192.168.1.13',
          'tok': 'abc12345',
        },
        hostAddresses: const <String>['192.168.1.13'],
        selfIps: const <String>{'192.168.1.13'},
      );

      expect(result, isNull);
    });

    test('keeps remote peer hosts and strips IPv6 literals cleanly', () {
      final PairingPayload? result =
          MdnsDiscoveryService.buildNormalizedPayload(
        rawServiceName: 'CamLink-Xiaomi 25098PN5AC (1)',
        port: 8765,
        attributes: const <String, String>{
          'name': 'Xiaomi 25098PN5AC',
          'ips': '192.168.1.13',
          'tok': 'abc12345',
        },
        hostAddresses: const <String>['fe80::1', '192.168.1.13'],
        selfIps: const <String>{'192.168.1.88'},
      );

      expect(result, isNotNull);
      expect(result!.hostName, equals('Xiaomi 25098PN5AC'));
      expect(result.ips, equals(<String>['192.168.1.13']));
      expect(result.primaryIp, equals('192.168.1.13'));
    });
  });
}
