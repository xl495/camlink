import 'package:camera/camera.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/camera_capabilities.dart';
import '../../state/host_session_controller.dart';
import '../widgets/composition_overlay.dart';
import '../widgets/nudge_banner.dart';
import 'host_pairing_sheet.dart';

class HostScreen extends ConsumerStatefulWidget {
  const HostScreen({super.key});

  @override
  ConsumerState<HostScreen> createState() => _HostScreenState();
}

class _HostScreenState extends ConsumerState<HostScreen> {
  double _baseScaleZoom = 1.0;

  void _openPairingSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const HostPairingSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final HostSessionState state = ref.watch(hostSessionProvider);
    final HostSessionController controller =
        ref.read(hostSessionProvider.notifier);

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            _buildTopBar(state, controller),
            Expanded(
              child: Center(
                child: _buildViewfinderArea(state, controller),
              ),
            ),
            _buildBottomDeck(state, controller),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(
    HostSessionState state,
    HostSessionController controller,
  ) {
    final bool hasViewers = state.connectedViewers > 0;
    final bool isWebRtc =
        state.capabilities.streamMode == StreamEngineMode.webrtcHardware;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: <Widget>[
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back_ios_new_rounded),
            color: Colors.white,
          ),
          // Connection & QR Pill
          InkWell(
            onTap: _openPairingSheet,
            borderRadius: BorderRadius.circular(22),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: hasViewers
                    ? const Color(0xFF30D158).withValues(alpha: 0.2)
                    : const Color(0xFFFFD60A).withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: hasViewers
                      ? const Color(0xFF30D158)
                      : const Color(0xFFFFD60A),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    hasViewers
                        ? Icons.sensors_rounded
                        : Icons.qr_code_2_rounded,
                    size: 16,
                    color: hasViewers
                        ? const Color(0xFF30D158)
                        : const Color(0xFFFFD60A),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    hasViewers
                        ? '已连 ${state.connectedViewers} 台副机'
                        : '展示连接码',
                    style: TextStyle(
                      color: hasViewers
                          ? const Color(0xFF30D158)
                          : const Color(0xFFFFD60A),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Spacer(),
          if (state.overlayStrokes.isNotEmpty)
            IconButton(
              tooltip: '清除副机涂鸦框',
              onPressed: controller.clearOverlayStrokes,
              icon: const Icon(
                Icons.layers_clear_rounded,
                color: Color(0xFFFFD60A),
              ),
            ),
          IconButton(
            tooltip: isWebRtc ? '切换回全像素原片模式' : '切换至 WebRTC 硬件编码+语音对讲',
            onPressed: () {
              controller.setStreamEngineMode(
                isWebRtc
                    ? StreamEngineMode.proPhotoStream
                    : StreamEngineMode.webrtcHardware,
              );
            },
            icon: Icon(
              isWebRtc ? Icons.record_voice_over_rounded : Icons.hd_rounded,
              color: isWebRtc ? const Color(0xFF64D2FF) : Colors.white70,
            ),
          ),
          if (state.capabilities.hasFlash)
            IconButton(
              tooltip: '闪光灯 (${state.capabilities.flashMode.name})',
              onPressed: () {
                final List<FlashControlMode> modes = FlashControlMode.values;
                final int nextIdx =
                    (modes.indexOf(state.capabilities.flashMode) + 1) %
                        modes.length;
                controller.setFlashMode(modes[nextIdx]);
              },
              icon: Icon(
                _flashIcon(state.capabilities.flashMode),
                color: state.capabilities.flashMode == FlashControlMode.off
                    ? Colors.white70
                    : const Color(0xFFFFD60A),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildViewfinderArea(
    HostSessionState state,
    HostSessionController controller,
  ) {
    if (state.isInitializing) {
      return const Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          CircularProgressIndicator(color: Color(0xFFFFD60A)),
          SizedBox(height: 14),
          Text(
            '正在启动多摄原生相机与本地直连服务...',
            style: TextStyle(color: Colors.white70, fontSize: 13),
          ),
        ],
      );
    }

    final bool isWebRtc =
        state.capabilities.streamMode == StreamEngineMode.webrtcHardware;
    final CameraController? camCtrl = controller.cameraController;

    Widget previewContent;
    if (isWebRtc) {
      previewContent = RTCVideoView(
        controller.webrtcService.localRenderer,
        mirror: state.capabilities.isFrontCamera,
        objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
      );
    } else if (camCtrl != null && camCtrl.value.isInitialized) {
      previewContent = CameraPreview(camCtrl);
    } else {
      previewContent = Container(
        color: const Color(0xFF141821),
        padding: const EdgeInsets.all(24),
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              Icons.videocam_off_rounded,
              color: Colors.white38,
              size: 46,
            ),
            const SizedBox(height: 12),
            Text(
              state.errorMessage ?? '未检测到相机画面',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              onPressed: _openPairingSheet,
              icon: const Icon(Icons.qr_code_rounded),
              label: const Text('打开配对二维码'),
            ),
          ],
        ),
      );
    }

    final double aspect = state.capabilities.previewAspectRatio > 0
        ? state.capabilities.previewAspectRatio
        : (3 / 4);

    return AspectRatio(
      aspectRatio: aspect,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (TapUpDetails details) {
                final double nx =
                    details.localPosition.dx / constraints.maxWidth;
                final double ny =
                    details.localPosition.dy / constraints.maxHeight;
                controller.setFocusAndExposurePoint(Offset(nx, ny));
              },
              onScaleStart: (_) {
                _baseScaleZoom = state.capabilities.currentZoom;
              },
              onScaleUpdate: (ScaleUpdateDetails details) {
                if (details.pointerCount >= 2) {
                  controller.setZoom(_baseScaleZoom * details.scale);
                }
              },
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  previewContent,
                  CompositionOverlay(
                    showGrid: state.showGrid,
                    showSpiritLevel: true,
                    strokes: state.overlayStrokes,
                    rollDeg: state.rollDeg,
                    focusPoint: state.lastFocusPoint,
                    countdownRemaining: state.countdownRemaining,
                  ),
                  // Prominent Nudge Banner from Viewer
                  Positioned(
                    top: 18,
                    left: 16,
                    right: 16,
                    child: Center(
                      child: NudgeBanner(nudge: state.activeNudge),
                    ),
                  ),
                  if (state.capabilities.isRecordingVideo)
                    Positioned(
                      top: 14,
                      right: 14,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFF453A),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(Icons.fiber_manual_record,
                                color: Colors.white, size: 12),
                            SizedBox(width: 4),
                            Text(
                              'REC',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildBottomDeck(
    HostSessionState state,
    HostSessionController controller,
  ) {
    final CameraCapabilities caps = state.capabilities;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
      color: Colors.black,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          // Preset optical zoom buttons
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: caps.presetZooms.map((double z) {
              final bool selected = (caps.currentZoom - z).abs() < 0.15;
              final String label =
                  z == z.roundToDouble() ? '${z.toInt()}x' : '${z.toStringAsFixed(1)}x';
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: InkWell(
                  onTap: () => controller.setZoom(z),
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    width: 38,
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected
                          ? const Color(0xFFFFD60A)
                          : Colors.white.withValues(alpha: 0.14),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        color: selected ? Colors.black : Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          // Photo / Video mode tabs
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              _modeLabel(
                label: '拍照',
                selected: caps.captureMode == CaptureMode.photo,
                onTap: () => controller.setCaptureMode(CaptureMode.photo),
              ),
              const SizedBox(width: 24),
              _modeLabel(
                label: '录像',
                selected: caps.captureMode == CaptureMode.video,
                onTap: () => controller.setCaptureMode(CaptureMode.video),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Shutter + Thumbnail + Camera Flip Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: <Widget>[
              // Last captured thumbnail or QR shortcut
              InkWell(
                onTap: _openPairingSheet,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: Colors.white12,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white24),
                    image: state.lastCapturedThumb != null &&
                            state.lastCapturedThumb!.isNotEmpty
                        ? DecorationImage(
                            image: MemoryImage(state.lastCapturedThumb!),
                            fit: BoxFit.cover,
                          )
                        : null,
                  ),
                  child: state.lastCapturedThumb == null ||
                          state.lastCapturedThumb!.isEmpty
                      ? const Icon(Icons.qr_code_rounded, color: Colors.white70)
                      : null,
                ),
              ),
              // Main Shutter Button
              GestureDetector(
                onTap: () => controller.triggerShutter(),
                child: Container(
                  width: 74,
                  height: 74,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 3.5),
                  ),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    decoration: BoxDecoration(
                      color: caps.captureMode == CaptureMode.video
                          ? const Color(0xFFFF453A)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(
                        caps.isRecordingVideo ? 12 : 40,
                      ),
                    ),
                  ),
                ),
              ),
              // Flip Camera Button
              IconButton.filledTonal(
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white12,
                  fixedSize: const Size(50, 50),
                ),
                onPressed:
                    caps.hasFrontCamera ? controller.switchCamera : null,
                icon: const Icon(
                  Icons.cameraswitch_rounded,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _modeLabel({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Text(
        label,
        style: TextStyle(
          color: selected ? const Color(0xFFFFD60A) : Colors.white54,
          fontSize: 13.5,
          fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
          letterSpacing: 1.0,
        ),
      ),
    );
  }

  IconData _flashIcon(FlashControlMode mode) {
    return switch (mode) {
      FlashControlMode.off => Icons.flash_off_rounded,
      FlashControlMode.auto => Icons.flash_auto_rounded,
      FlashControlMode.always => Icons.flash_on_rounded,
      FlashControlMode.torch => Icons.highlight_rounded,
    };
  }
}
