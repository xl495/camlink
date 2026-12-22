import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../models/protocol_message.dart';

typedef SignalingSendCallback = void Function(ProtocolMessage message);

/// Offline LAN / Hotspot WebRTC P2P engine (`iceServers: const []`).
///
/// Provides hardware-accelerated H.264 video streaming, optional two-way voice
/// intercom between shooter and subject, and an ultra-low-latency
/// `RTCDataChannel` (`camlink_ctrl`).
class WebRtcPeerService {
  RTCPeerConnection? _peerConnection;
  RTCDataChannel? _dataChannel;
  MediaStream? _localStream;

  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();
  bool _renderersInitialized = false;
  bool _intercomAudioEnabled = false;

  final StreamController<ProtocolMessage> _dataChannelMessages =
      StreamController<ProtocolMessage>.broadcast();

  Stream<ProtocolMessage> get dataChannelMessages =>
      _dataChannelMessages.stream;
  bool get isIntercomEnabled => _intercomAudioEnabled;
  bool get isConnected =>
      _peerConnection?.connectionState ==
      RTCPeerConnectionState.RTCPeerConnectionStateConnected;

  Future<void> ensureRenderersInitialized() async {
    if (_renderersInitialized) {
      return;
    }
    await localRenderer.initialize();
    await remoteRenderer.initialize();
    _renderersInitialized = true;
  }

  /// Starts local camera/microphone capture on the Host in hardware WebRTC mode.
  Future<void> startHostMedia({
    bool frontCamera = false,
    bool enableAudio = false,
  }) async {
    await ensureRenderersInitialized();
    await stopLocalMedia();

    _intercomAudioEnabled = enableAudio;
    final Map<String, dynamic> mediaConstraints = <String, dynamic>{
      'audio': enableAudio,
      'video': <String, dynamic>{
        'facingMode': frontCamera ? 'user' : 'environment',
        'mandatory': <String, dynamic>{
          'minWidth': '1280',
          'minHeight': '720',
          'minFrameRate': '30',
        },
      },
    };

    _localStream = await navigator.mediaDevices.getUserMedia(mediaConstraints);
    localRenderer.srcObject = _localStream;
  }

  /// Creates an offline LAN Offer on the Host and sends it via [sendSignaling].
  Future<void> createAndSendHostOffer({
    required SignalingSendCallback sendSignaling,
  }) async {
    await ensureRenderersInitialized();
    await _closePeerConnectionOnly();

    final RTCPeerConnection pc = await _buildOfflinePeerConnection(
      sendSignaling: sendSignaling,
    );
    _peerConnection = pc;

    if (_localStream != null) {
      for (final MediaStreamTrack track in _localStream!.getTracks()) {
        await pc.addTrack(track, _localStream!);
      }
    }

    final RTCDataChannelInit dcInit = RTCDataChannelInit()..ordered = true;
    final RTCDataChannel dc =
        await pc.createDataChannel('camlink_ctrl', dcInit);
    _bindDataChannel(dc);

    final RTCSessionDescription offer = await pc.createOffer(<String, dynamic>{
      'offerToReceiveAudio': true,
      'offerToReceiveVideo': false,
    });
    await pc.setLocalDescription(offer);

    sendSignaling(
      ProtocolMessage(
        type: ProtocolMessage.typeRtcOffer,
        payload: <String, dynamic>{
          'sdp': offer.sdp,
          'sdpType': offer.type,
        },
      ),
    );
  }

  /// Handles an incoming Host SDP Offer on the Viewer and replies with Answer.
  Future<void> handleOfferOnViewer({
    required Map<String, dynamic> payload,
    required SignalingSendCallback sendSignaling,
    bool enableViewerReturnAudio = false,
  }) async {
    await ensureRenderersInitialized();
    await _closePeerConnectionOnly();

    final RTCPeerConnection pc = await _buildOfflinePeerConnection(
      sendSignaling: sendSignaling,
    );
    _peerConnection = pc;

    pc.onDataChannel = (RTCDataChannel channel) {
      _bindDataChannel(channel);
    };

    pc.onTrack = (RTCTrackEvent event) {
      if (event.streams.isNotEmpty) {
        remoteRenderer.srcObject = event.streams.first;
      }
    };

    if (enableViewerReturnAudio) {
      try {
        _localStream = await navigator.mediaDevices.getUserMedia(
          <String, dynamic>{'audio': true, 'video': false},
        );
        for (final MediaStreamTrack t in _localStream!.getAudioTracks()) {
          await pc.addTrack(t, _localStream!);
        }
      } catch (_) {}
    }

    await pc.setRemoteDescription(
      RTCSessionDescription(
        payload['sdp'] as String?,
        payload['sdpType'] as String?,
      ),
    );

    final RTCSessionDescription answer = await pc.createAnswer();
    await pc.setLocalDescription(answer);

    sendSignaling(
      ProtocolMessage(
        type: ProtocolMessage.typeRtcAnswer,
        payload: <String, dynamic>{
          'sdp': answer.sdp,
          'sdpType': answer.type,
        },
      ),
    );
  }

  Future<void> handleAnswerOnHost(Map<String, dynamic> payload) async {
    final RTCPeerConnection? pc = _peerConnection;
    if (pc == null) {
      return;
    }
    await pc.setRemoteDescription(
      RTCSessionDescription(
        payload['sdp'] as String?,
        payload['sdpType'] as String?,
      ),
    );
  }

  Future<void> handleRemoteCandidate(Map<String, dynamic> payload) async {
    final RTCPeerConnection? pc = _peerConnection;
    if (pc == null) {
      return;
    }
    final String? candidate = payload['candidate'] as String?;
    if (candidate == null || candidate.isEmpty) {
      return;
    }
    await pc.addCandidate(
      RTCIceCandidate(
        candidate,
        payload['sdpMid'] as String?,
        (payload['sdpMLineIndex'] as num?)?.toInt(),
      ),
    );
  }

  Future<RTCPeerConnection> _buildOfflinePeerConnection({
    required SignalingSendCallback sendSignaling,
  }) async {
    final Map<String, dynamic> config = <String, dynamic>{
      // Empty iceServers enables 100% offline LAN/Hotspot Host-candidate P2P!
      'iceServers': const <Map<String, dynamic>>[],
      'sdpSemantics': 'unified-plan',
    };
    final RTCPeerConnection pc = await createPeerConnection(config);

    pc.onIceCandidate = (RTCIceCandidate candidate) {
      if (candidate.candidate == null) {
        return;
      }
      sendSignaling(
        ProtocolMessage(
          type: ProtocolMessage.typeRtcCandidate,
          payload: <String, dynamic>{
            'candidate': candidate.candidate,
            'sdpMid': candidate.sdpMid,
            'sdpMLineIndex': candidate.sdpMLineIndex,
          },
        ),
      );
    };

    return pc;
  }

  void _bindDataChannel(RTCDataChannel channel) {
    _dataChannel = channel;
    channel.onMessage = (RTCDataChannelMessage data) {
      if (!data.isBinary) {
        try {
          _dataChannelMessages.add(ProtocolMessage.fromJsonString(data.text));
        } catch (_) {}
      }
    };
  }

  bool sendOverDataChannel(ProtocolMessage msg) {
    final RTCDataChannel? dc = _dataChannel;
    if (dc == null || dc.state != RTCDataChannelState.RTCDataChannelOpen) {
      return false;
    }
    dc.send(RTCDataChannelMessage(msg.encode()));
    return true;
  }

  void setIntercomMuted(bool muted) {
    _intercomAudioEnabled = !muted;
    final List<MediaStreamTrack>? tracks = _localStream?.getAudioTracks();
    if (tracks != null) {
      for (final MediaStreamTrack t in tracks) {
        t.enabled = !muted;
      }
    }
  }

  Future<void> stopLocalMedia() async {
    localRenderer.srcObject = null;
    if (_localStream != null) {
      for (final MediaStreamTrack t in _localStream!.getTracks()) {
        await t.stop();
      }
      await _localStream!.dispose();
      _localStream = null;
    }
  }

  Future<void> _closePeerConnectionOnly() async {
    await _dataChannel?.close();
    _dataChannel = null;
    await _peerConnection?.close();
    _peerConnection = null;
    remoteRenderer.srcObject = null;
  }

  Future<void> closeAll() async {
    await _closePeerConnectionOnly();
    await stopLocalMedia();
  }

  Future<void> dispose() async {
    await closeAll();
    if (_renderersInitialized) {
      await localRenderer.dispose();
      await remoteRenderer.dispose();
      _renderersInitialized = false;
    }
    await _dataChannelMessages.close();
  }
}
