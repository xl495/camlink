import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/camera_capabilities.dart';
import '../../models/protocol_message.dart';
import '../../state/viewer_session_controller.dart';
import '../widgets/composition_overlay.dart';

class ViewerMonitorScreen extends ConsumerStatefulWidget {
  const ViewerMonitorScreen({super.key});

  @override
  ConsumerState<ViewerMonitorScreen> createState() =>
      _ViewerMonitorScreenState();
}

class _ViewerMonitorScreenState extends ConsumerState<ViewerMonitorScreen> {
  double _baseScaleZoom = 1.0;
  bool _showExposureSlider = false;

  void _openSyncedGallerySheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _SyncedPhotosReviewSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ViewerSessionState state = ref.watch(viewerSessionProvider);
    final ViewerSessionController controller =
        ref.read(viewerSessionProvider.notifier);

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            _buildTopStatusAndSettingsBar(state, controller),
            Expanded(
              child: Center(
                child: _buildRemoteViewfinder(state, controller),
              ),
            ),
            _buildNudgeQuickStrip(controller),
            _buildDrawingAndTimerToolbar(state, controller),
            _buildBottomControlDeck(state, controller),
          ],
        ),
      ),
    );
  }

  Widget _buildTopStatusAndSettingsBar(
    ViewerSessionState state,
    ViewerSessionController controller,
  ) {
    final bool isWebRtc =
        state.hostCapabilities.streamMode == StreamEngineMode.webrtcHardware;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: <Widget>[
          IconButton(
            onPressed: () async {
              final NavigatorState nav = Navigator.of(context);
              await controller.disconnectFromHost();
              if (mounted) {
                nav.pop();
              }
            },
            icon: const Icon(Icons.close_rounded, color: Colors.white),
          ),
          // Live RTT & FPS Telemetry Pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.white10,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: state.isConnected
                        ? const Color(0xFF30D158)
                        : const Color(0xFFFF453A),
                  ),
                ),
                const SizedBox(width: 6),
                ValueListenableBuilder<int>(
                  valueListenable: controller.clientService.rttMsNotifier,
                  builder: (_, int rtt, _) {
                    return ValueListenableBuilder<int>(
                      valueListenable: controller.clientService.fpsNotifier,
                      builder: (_, int fps, _) {
                        final String fpsText =
                            isWebRtc ? 'H.264' : '${fps}fps';
                        return Text(
                          '${rtt > 0 ? "${rtt}ms" : "直连"} • $fpsText',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            fontFamily: 'monospace',
                          ),
                        );
                      },
                    );
                  },
                ),
              ],
            ),
          ),
          const Spacer(),
          // Stream Quality (720p vs 540p)
          if (!isWebRtc)
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 32),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: controller.toggleStreamQuality,
              child: Text(
                state.isHighQualityStream ? '720P' : '540P',
                style: const TextStyle(
                  color: Color(0xFFFFD60A),
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          // WebRTC Intercom Toggle
          IconButton(
            tooltip: isWebRtc ? '切回全像素原片模式' : '开启 WebRTC 语音对讲模式',
            onPressed: controller.toggleStreamEngine,
            icon: Icon(
              isWebRtc ? Icons.record_voice_over_rounded : Icons.mic_none_rounded,
              color: isWebRtc ? const Color(0xFF64D2FF) : Colors.white70,
              size: 21,
            ),
          ),
          if (isWebRtc)
            IconButton(
              tooltip: state.isIntercomMuted ? '取消静音' : '静音本机麦克风',
              onPressed: controller.toggleIntercomMute,
              icon: Icon(
                state.isIntercomMuted
                    ? Icons.mic_off_rounded
                    : Icons.mic_rounded,
                color: state.isIntercomMuted
                    ? const Color(0xFFFF453A)
                    : const Color(0xFF30D158),
                size: 20,
              ),
            ),
          // Grid Toggle
          IconButton(
            tooltip: '九宫格构图线',
            onPressed: controller.toggleGrid,
            icon: Icon(
              Icons.grid_on_rounded,
              color: state.showGrid ? const Color(0xFFFFD60A) : Colors.white54,
              size: 20,
            ),
          ),
          // Auto-save lossless original toggle
          IconButton(
            tooltip: state.autoSaveOriginals
                ? '已开启自动保存原片到本机'
                : '点击开启拍完自动存无损原片',
            onPressed: controller.toggleAutoSaveOriginals,
            icon: Icon(
              state.autoSaveOriginals
                  ? Icons.cloud_done_rounded
                  : Icons.save_alt_rounded,
              color: state.autoSaveOriginals
                  ? const Color(0xFF30D158)
                  : Colors.white70,
              size: 20,
            ),
          ),
          // Flash Cycle
          if (state.hostCapabilities.hasFlash)
            IconButton(
              tooltip: '远程闪光灯',
              onPressed: controller.cycleFlashMode,
              icon: Icon(
                _flashIcon(state.hostCapabilities.flashMode),
                color: state.hostCapabilities.flashMode == FlashControlMode.off
                    ? Colors.white70
                    : const Color(0xFFFFD60A),
                size: 20,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRemoteViewfinder(
    ViewerSessionState state,
    ViewerSessionController controller,
  ) {
    final bool isWebRtc =
        state.hostCapabilities.streamMode == StreamEngineMode.webrtcHardware;
    final double aspect = state.hostCapabilities.previewAspectRatio > 0
        ? state.hostCapabilities.previewAspectRatio
        : (3 / 4);

    return AspectRatio(
      aspectRatio: aspect,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            Offset normalize(Offset local) {
              return Offset(
                (local.dx / constraints.maxWidth).clamp(0.0, 1.0),
                (local.dy / constraints.maxHeight).clamp(0.0, 1.0),
              );
            }

            final bool isDrawing =
                state.drawingMode != DrawingToolMode.focusAndZoom;

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (TapUpDetails details) {
                if (!isDrawing) {
                  controller.tapToFocus(normalize(details.localPosition));
                  setState(() => _showExposureSlider = true);
                }
              },
              onPanStart: isDrawing
                  ? (DragStartDetails d) =>
                      controller.startDrawingStroke(normalize(d.localPosition))
                  : null,
              onPanUpdate: isDrawing
                  ? (DragUpdateDetails d) =>
                      controller.updateDrawingStroke(normalize(d.localPosition))
                  : null,
              onPanEnd:
                  isDrawing ? (_) => controller.finishDrawingStroke() : null,
              onScaleStart: !isDrawing
                  ? (_) => _baseScaleZoom = state.hostCapabilities.currentZoom
                  : null,
              onScaleUpdate: !isDrawing
                  ? (ScaleUpdateDetails d) {
                      if (d.pointerCount >= 2) {
                        controller.setRemoteZoom(_baseScaleZoom * d.scale);
                      }
                    }
                  : null,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  // Live Video Feed Layer
                  RepaintBoundary(
                    child: isWebRtc
                        ? RTCVideoView(
                            controller.webrtcService.remoteRenderer,
                            objectFit: RTCVideoViewObjectFit
                                .RTCVideoViewObjectFitCover,
                          )
                        : ValueListenableBuilder<Uint8List?>(
                            valueListenable:
                                controller.clientService.liveFrameNotifier,
                            builder: (_, Uint8List? frameBytes, _) {
                              if (frameBytes == null || frameBytes.isEmpty) {
                                return Container(
                                  color: const Color(0xFF141821),
                                  alignment: Alignment.center,
                                  child: const Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      CircularProgressIndicator(
                                        color: Color(0xFF30D158),
                                      ),
                                      SizedBox(height: 12),
                                      Text(
                                        '已连接主机，正在等待首帧实时画面...',
                                        style: TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }
                              return Image.memory(
                                frameBytes,
                                fit: BoxFit.cover,
                                gaplessPlayback: true,
                                filterQuality: FilterQuality.medium,
                              );
                            },
                          ),
                  ),
                  // Synchronized Composition Overlay
                  CompositionOverlay(
                    showGrid: state.showGrid,
                    showSpiritLevel: state.showSpiritLevel,
                    strokes: state.strokes,
                    rollDeg: state.hostRollDeg,
                    focusPoint: state.lastFocusPoint,
                    countdownRemaining: state.countdownRemaining,
                  ),
                  // Right-side Exposure Compensation (EV) Slider
                  if (_showExposureSlider)
                    Positioned(
                      right: 10,
                      top: 60,
                      bottom: 60,
                      child: Container(
                        width: 38,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Column(
                          children: <Widget>[
                            const Icon(
                              Icons.wb_sunny_rounded,
                              color: Color(0xFFFFD60A),
                              size: 16,
                            ),
                            Expanded(
                              child: RotatedBox(
                                quarterTurns: 3,
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 2.5,
                                    thumbShape: const RoundSliderThumbShape(
                                      enabledThumbRadius: 6,
                                    ),
                                  ),
                                  child: Slider(
                                    value: state
                                        .hostCapabilities.currentExposureOffset
                                        .clamp(
                                      state.hostCapabilities.minExposureOffset,
                                      state.hostCapabilities.maxExposureOffset,
                                    ),
                                    min: state
                                        .hostCapabilities.minExposureOffset,
                                    max: state
                                        .hostCapabilities.maxExposureOffset,
                                    activeColor: const Color(0xFFFFD60A),
                                    onChanged: controller.setRemoteExposure,
                                  ),
                                ),
                              ),
                            ),
                            GestureDetector(
                              onTap: () => controller.setRemoteExposure(0.0),
                              child: Text(
                                '${state.hostCapabilities.currentExposureOffset >= 0 ? "+" : ""}${state.hostCapabilities.currentExposureOffset.toStringAsFixed(1)}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  // Toast status banner
                  if (state.statusBanner != null)
                    Positioned(
                      top: 14,
                      left: 16,
                      right: 16,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: Colors.white24),
                          ),
                          child: Text(
                            state.statusBanner!,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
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

  Widget _buildNudgeQuickStrip(ViewerSessionController controller) {
    return SizedBox(
      height: 38,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        scrollDirection: Axis.horizontal,
        itemCount: DirectionNudge.values.length,
        separatorBuilder: (_, _) => const SizedBox(width: 7),
        itemBuilder: (_, int index) {
          final DirectionNudge nudge = DirectionNudge.values[index];
          return ActionChip(
            backgroundColor: const Color(0xFF1A1F2B),
            side: const BorderSide(color: Colors.white12),
            visualDensity: VisualDensity.compact,
            label: Text(
              nudge.label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            onPressed: () => controller.sendDirectionNudge(nudge),
          );
        },
      ),
    );
  }

  Widget _buildDrawingAndTimerToolbar(
    ViewerSessionState state,
    ViewerSessionController controller,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: <Widget>[
          _toolChip(
            icon: Icons.center_focus_strong_rounded,
            label: '点按对焦',
            active: state.drawingMode == DrawingToolMode.focusAndZoom,
            activeColor: const Color(0xFFFFD60A),
            onTap: () =>
                controller.setDrawingToolMode(DrawingToolMode.focusAndZoom),
          ),
          const SizedBox(width: 6),
          _toolChip(
            icon: Icons.crop_free_rounded,
            label: '画站位框',
            active: state.drawingMode == DrawingToolMode.poseBox,
            activeColor: const Color(0xFF30D158),
            onTap: () => controller.setDrawingToolMode(DrawingToolMode.poseBox),
          ),
          const SizedBox(width: 6),
          _toolChip(
            icon: Icons.gesture_rounded,
            label: '画箭头',
            active: state.drawingMode == DrawingToolMode.freehand,
            activeColor: const Color(0xFFFFD60A),
            onTap: () =>
                controller.setDrawingToolMode(DrawingToolMode.freehand),
          ),
          if (state.strokes.isNotEmpty) ...<Widget>[
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '撤销上一笔',
              onPressed: controller.undoLastStroke,
              icon: const Icon(Icons.undo_rounded,
                  color: Colors.white70, size: 19),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '清空构图标记',
              onPressed: controller.clearAllStrokes,
              icon: const Icon(Icons.delete_sweep_rounded,
                  color: Color(0xFFFF453A), size: 19),
            ),
          ],
          const Spacer(),
          // Pocket-Hide Countdown Selector (0s / 2s / 3s / 5s)
          PopupMenuButton<int>(
            color: const Color(0xFF1D2331),
            onSelected: controller.setShutterDelay,
            itemBuilder: (_) => const <PopupMenuEntry<int>>[
              PopupMenuItem<int>(
                value: 0,
                child: Text('立即抓拍 (0s)', style: TextStyle(color: Colors.white)),
              ),
              PopupMenuItem<int>(
                value: 2,
                child: Text('防穿帮倒计时 2s', style: TextStyle(color: Colors.white)),
              ),
              PopupMenuItem<int>(
                value: 3,
                child: Text('防穿帮倒计时 3s (推荐收手机)',
                    style: TextStyle(color: Color(0xFFFFD60A))),
              ),
              PopupMenuItem<int>(
                value: 5,
                child: Text('防穿帮倒计时 5s', style: TextStyle(color: Colors.white)),
              ),
            ],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: state.selectedDelaySec > 0
                    ? const Color(0xFFFFD60A).withValues(alpha: 0.2)
                    : Colors.white10,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: state.selectedDelaySec > 0
                      ? const Color(0xFFFFD60A)
                      : Colors.white24,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Icons.timer_outlined,
                    size: 15,
                    color: state.selectedDelaySec > 0
                        ? const Color(0xFFFFD60A)
                        : Colors.white70,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    state.selectedDelaySec > 0
                        ? '防穿帮 ${state.selectedDelaySec}s'
                        : '延时 0s',
                    style: TextStyle(
                      color: state.selectedDelaySec > 0
                          ? const Color(0xFFFFD60A)
                          : Colors.white70,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolChip({
    required IconData icon,
    required String label,
    required bool active,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: active ? activeColor : Colors.white10,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 14, color: active ? Colors.black : Colors.white70),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.black : Colors.white70,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomControlDeck(
    ViewerSessionState state,
    ViewerSessionController controller,
  ) {
    final CameraCapabilities caps = state.hostCapabilities;
    final SyncedMediaEntry? latestShot =
        state.syncedMedia.isNotEmpty ? state.syncedMedia.first : null;

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 12),
      color: Colors.black,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          // Preset optical zoom pills
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: caps.presetZooms.map((double z) {
              final bool selected = (caps.currentZoom - z).abs() < 0.15;
              final String label = z == z.roundToDouble()
                  ? '${z.toInt()}x'
                  : '${z.toStringAsFixed(1)}x';
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: InkWell(
                  onTap: () => controller.setRemoteZoom(z),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    width: 34,
                    height: 34,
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
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          // Photo / Video Mode Switch
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              GestureDetector(
                onTap: () => controller.setRemoteCaptureMode(CaptureMode.photo),
                child: Text(
                  '远程拍照',
                  style: TextStyle(
                    color: caps.captureMode == CaptureMode.photo
                        ? const Color(0xFFFFD60A)
                        : Colors.white54,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 24),
              GestureDetector(
                onTap: () => controller.setRemoteCaptureMode(CaptureMode.video),
                child: Text(
                  '远程录像',
                  style: TextStyle(
                    color: caps.captureMode == CaptureMode.video
                        ? const Color(0xFFFF453A)
                        : Colors.white54,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Synced Gallery Tray + Remote Shutter + Lens Switch
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: <Widget>[
              // Synced Photo Tray Button
              InkWell(
                onTap: _openSyncedGallerySheet,
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: Colors.white12,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white24),
                        image: latestShot?.thumbnailBytes != null
                            ? DecorationImage(
                                image: MemoryImage(latestShot!.thumbnailBytes!),
                                fit: BoxFit.cover,
                              )
                            : null,
                      ),
                      child: latestShot?.thumbnailBytes == null
                          ? const Icon(
                              Icons.photo_library_outlined,
                              color: Colors.white70,
                            )
                          : null,
                    ),
                    if (state.syncedMedia.isNotEmpty)
                      Positioned(
                        right: -6,
                        top: -6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF30D158),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${state.syncedMedia.length}',
                            style: const TextStyle(
                              color: Colors.black,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              // Remote Shutter Button
              GestureDetector(
                onTap: controller.triggerRemoteShutter,
                child: Container(
                  width: 72,
                  height: 72,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: state.selectedDelaySec > 0
                          ? const Color(0xFFFFD60A)
                          : Colors.white,
                      width: 3.5,
                    ),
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
              // Remote Front / Back Camera Switch
              IconButton.filledTonal(
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white12,
                  fixedSize: const Size(50, 50),
                ),
                onPressed: caps.hasFrontCamera
                    ? controller.switchRemoteCamera
                    : null,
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

  IconData _flashIcon(FlashControlMode mode) {
    return switch (mode) {
      FlashControlMode.off => Icons.flash_off_rounded,
      FlashControlMode.auto => Icons.flash_auto_rounded,
      FlashControlMode.always => Icons.flash_on_rounded,
      FlashControlMode.torch => Icons.highlight_rounded,
    };
  }
}

class _SyncedPhotosReviewSheet extends ConsumerWidget {
  const _SyncedPhotosReviewSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ViewerSessionState state = ref.watch(viewerSessionProvider);
    final ViewerSessionController controller =
        ref.read(viewerSessionProvider.notifier);

    return Container(
      height: MediaQuery.of(context).size.height * 0.78,
      decoration: const BoxDecoration(
        color: Color(0xFF141821),
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Center(
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Text(
                '同步成片预览 (${state.syncedMedia.length})',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              FilterChip(
                selected: state.autoSaveOriginals,
                selectedColor: const Color(0xFF30D158).withValues(alpha: 0.25),
                checkmarkColor: const Color(0xFF30D158),
                label: const Text(
                  '自动存原片',
                  style: TextStyle(color: Colors.white, fontSize: 12),
                ),
                onSelected: (_) => controller.toggleAutoSaveOriginals(),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: state.syncedMedia.isEmpty
                ? const Center(
                    child: Text(
                      '按下快门后，高清预览图将在 0.3 秒内传回此处供放大检查表情，\n并可一键拉取 12MP/48MP 无损原片存入本机相册。',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white54,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: state.syncedMedia.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 14),
                    itemBuilder: (_, int index) {
                      final SyncedMediaEntry entry = state.syncedMedia[index];
                      final double sizeMb =
                          entry.item.fileSizeBytes / (1024 * 1024);

                      return Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF1D2331),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            if (entry.thumbnailBytes != null &&
                                entry.thumbnailBytes!.isNotEmpty)
                              SizedBox(
                                height: 250,
                                child: InteractiveViewer(
                                  maxScale: 4.0,
                                  child: Image.memory(
                                    entry.thumbnailBytes!,
                                    fit: BoxFit.contain,
                                  ),
                                ),
                              )
                            else
                              Container(
                                height: 120,
                                alignment: Alignment.center,
                                color: Colors.black26,
                                child: Icon(
                                  entry.item.isVideo
                                      ? Icons.movie_creation_rounded
                                      : Icons.image_rounded,
                                  color: Colors.white54,
                                  size: 42,
                                ),
                              ),
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                children: <Widget>[
                                  Expanded(
                                    child: Text(
                                      entry.item.isVideo
                                          ? '高清视频 • ${sizeMb.toStringAsFixed(1)} MB'
                                          : '${entry.item.width}×${entry.item.height} 原片 • ${sizeMb.toStringAsFixed(1)} MB\n(双指可放大上方预览图检查表情细节)',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                        height: 1.4,
                                      ),
                                    ),
                                  ),
                                  FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: entry.isSavedToGallery
                                          ? Colors.white12
                                          : const Color(0xFF30D158),
                                      foregroundColor: entry.isSavedToGallery
                                          ? Colors.white70
                                          : Colors.black,
                                    ),
                                    onPressed: entry.isSavingOriginal ||
                                            entry.isSavedToGallery
                                        ? null
                                        : () => controller
                                            .saveOriginalToViewerGallery(
                                              entry.item.id,
                                            ),
                                    icon: entry.isSavingOriginal
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : Icon(
                                            entry.isSavedToGallery
                                                ? Icons.check_rounded
                                                : Icons.download_rounded,
                                            size: 17,
                                          ),
                                    label: Text(
                                      entry.isSavedToGallery
                                          ? '已存相册'
                                          : entry.isSavingOriginal
                                              ? '拉取中...'
                                              : '保存原片',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
