import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/host_screen_info.dart';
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
  Offset? _swipeStartNorm;
  Offset? _swipeLastNorm;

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
            _buildTopBar(state, controller),
            Expanded(
              child: Center(
                child: _buildMirroredScreenArea(state, controller),
              ),
            ),
            _buildNudgeQuickStrip(controller),
            _buildModeAndTimerToolbar(state, controller),
            _buildBottomControlDeck(state, controller),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(
    ViewerSessionState state,
    ViewerSessionController controller,
  ) {
    final HostScreenInfo info = state.hostScreenInfo;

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
          // RTT / FPS / Privacy Shield Telemetry Pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: info.isPrivacyPaused
                  ? const Color(0xFFFF453A).withValues(alpha: 0.25)
                  : Colors.white10,
              borderRadius: BorderRadius.circular(16),
              border: info.isPrivacyPaused
                  ? Border.all(color: const Color(0xFFFF453A))
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: info.isPrivacyPaused
                        ? const Color(0xFFFF453A)
                        : state.isConnected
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
                        if (info.isPrivacyPaused) {
                          return const Text(
                            '🔒 隐私暂停',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          );
                        }
                        return Text(
                          '${rtt > 0 ? "${rtt}ms" : "直连"} • ${fps}fps',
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
          // Stream Quality Preset Button (540P / 720P / 1080P)
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(52, 32),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed: controller.cycleStreamQuality,
            child: Text(
              info.qualityPreset.label,
              style: const TextStyle(
                color: Color(0xFFFFD60A),
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          IconButton(
            tooltip: '主机浮窗九宫格',
            onPressed: controller.toggleGrid,
            icon: Icon(
              Icons.grid_on_rounded,
              color: state.showGrid ? const Color(0xFFFFD60A) : Colors.white54,
              size: 20,
            ),
          ),
          IconButton(
            tooltip: state.autoSaveOriginals
                ? '已开启拍完自动保存无损原片'
                : '点击开启自动保存无损原片',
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
        ],
      ),
    );
  }

  Widget _buildMirroredScreenArea(
    ViewerSessionState state,
    ViewerSessionController controller,
  ) {
    final HostScreenInfo info = state.hostScreenInfo;
    final bool isDrawing =
        state.interactionMode == ViewerInteractionMode.poseBox ||
            state.interactionMode == ViewerInteractionMode.freehand;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: AspectRatio(
        aspectRatio: info.aspectRatio,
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

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (TapUpDetails details) {
                  if (!isDrawing) {
                    controller.handleScreenTap(normalize(details.localPosition));
                  }
                },
                onPanStart: (DragStartDetails details) {
                  final Offset pt = normalize(details.localPosition);
                  if (isDrawing) {
                    controller.startDrawingStroke(pt);
                  } else if (state.interactionMode ==
                      ViewerInteractionMode.remoteTouch) {
                    _swipeStartNorm = pt;
                    _swipeLastNorm = pt;
                  }
                },
                onPanUpdate: (DragUpdateDetails details) {
                  final Offset pt = normalize(details.localPosition);
                  if (isDrawing) {
                    controller.updateDrawingStroke(pt);
                  } else if (_swipeStartNorm != null) {
                    _swipeLastNorm = pt;
                  }
                },
                onPanEnd: (_) {
                  if (isDrawing) {
                    controller.finishDrawingStroke();
                  } else if (_swipeStartNorm != null &&
                      _swipeLastNorm != null) {
                    final double dist =
                        (_swipeLastNorm! - _swipeStartNorm!).distance;
                    if (dist >= 0.04) {
                      controller.handleRemoteSwipe(
                        _swipeStartNorm!,
                        _swipeLastNorm!,
                      );
                    }
                    _swipeStartNorm = null;
                    _swipeLastNorm = null;
                  }
                },
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    // Mirrored Native OEM Camera Screen Stream
                    RepaintBoundary(
                      child: ValueListenableBuilder<Uint8List?>(
                        valueListenable:
                            controller.clientService.liveFrameNotifier,
                        builder: (_, Uint8List? frameBytes, _) {
                          if (frameBytes == null || frameBytes.isEmpty) {
                            return Container(
                              color: const Color(0xFF141821),
                              padding: const EdgeInsets.all(20),
                              alignment: Alignment.center,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  const CircularProgressIndicator(
                                    color: Color(0xFF30D158),
                                  ),
                                  const SizedBox(height: 14),
                                  Text(
                                    info.isCasting
                                        ? '已连接主机，正在同步原相机画面...'
                                        : '已连接主机！\n请在主机点击「开启投屏并打开系统原相机」',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 13,
                                      height: 1.5,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }
                          return Image.memory(
                            frameBytes,
                            fit: BoxFit.fill,
                            gaplessPlayback: true,
                            filterQuality: FilterQuality.medium,
                          );
                        },
                      ),
                    ),

                    // Whitelist Privacy Shield Black-Out Overlay!
                    if (info.isPrivacyPaused)
                      Container(
                        color: const Color(0xF50B0E14),
                        padding: const EdgeInsets.all(24),
                        alignment: Alignment.center,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFF453A)
                                    .withValues(alpha: 0.16),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.privacy_tip_rounded,
                                color: Color(0xFFFF453A),
                                size: 42,
                              ),
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              '白名单隐私保护中',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              info.privacyReason.isNotEmpty
                                  ? info.privacyReason
                                  : '主机已切出白名单相机应用，画面与远程触控已自动暂停，切回相机后自动恢复。',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Color(0xFF98A0B3),
                                fontSize: 12.5,
                                height: 1.5,
                              ),
                            ),
                            const SizedBox(height: 16),
                            FilledButton.tonalIcon(
                              onPressed: controller.requestOpenHostCamera,
                              icon: const Icon(Icons.camera_alt_rounded, size: 18),
                              label: const Text('提醒主机打开原相机'),
                            ),
                          ],
                        ),
                      ),

                    // Synchronized Composition Overlay & Shutter Pin
                    if (!info.isPrivacyPaused)
                      CompositionOverlay(
                        showGrid: state.showGrid,
                        strokes: state.strokes,
                        tapFeedbackPoint: state.lastTapFeedbackPoint,
                        pinnedShutterPoint: state.shutterPoint,
                        showPinnedShutterMarker: state.interactionMode ==
                            ViewerInteractionMode.pinShutter,
                        countdownRemaining: state.countdownRemaining,
                      ),

                    // Status Toast Banner
                    if (state.statusBanner != null)
                      Positioned(
                        top: 12,
                        left: 12,
                        right: 12,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.78),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: Text(
                              state.statusBanner!,
                              textAlign: TextAlign.center,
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
      ),
    );
  }

  Widget _buildNudgeQuickStrip(ViewerSessionController controller) {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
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

  Widget _buildModeAndTimerToolbar(
    ViewerSessionState state,
    ViewerSessionController controller,
  ) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Row(
        children: <Widget>[
          _toolChip(
            icon: Icons.touch_app_rounded,
            label: '全触控原相机',
            active: state.interactionMode == ViewerInteractionMode.remoteTouch,
            activeColor: const Color(0xFF64D2FF),
            onTap: () => controller
                .setInteractionMode(ViewerInteractionMode.remoteTouch),
          ),
          const SizedBox(width: 6),
          _toolChip(
            icon: Icons.my_location_rounded,
            label: '标定快门',
            active: state.interactionMode == ViewerInteractionMode.pinShutter,
            activeColor: const Color(0xFFFFD60A),
            onTap: () => controller
                .setInteractionMode(ViewerInteractionMode.pinShutter),
          ),
          const SizedBox(width: 6),
          _toolChip(
            icon: Icons.crop_free_rounded,
            label: '画站位框',
            active: state.interactionMode == ViewerInteractionMode.poseBox,
            activeColor: const Color(0xFF30D158),
            onTap: () =>
                controller.setInteractionMode(ViewerInteractionMode.poseBox),
          ),
          const SizedBox(width: 6),
          _toolChip(
            icon: Icons.gesture_rounded,
            label: '画箭头',
            active: state.interactionMode == ViewerInteractionMode.freehand,
            activeColor: const Color(0xFFFFD60A),
            onTap: () =>
                controller.setInteractionMode(ViewerInteractionMode.freehand),
          ),
          if (state.strokes.isNotEmpty) ...<Widget>[
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '撤销上一笔',
              onPressed: controller.undoLastStroke,
              icon: const Icon(
                Icons.undo_rounded,
                color: Colors.white70,
                size: 18,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '清空构图标记',
              onPressed: controller.clearAllStrokes,
              icon: const Icon(
                Icons.delete_sweep_rounded,
                color: Color(0xFFFF453A),
                size: 18,
              ),
            ),
          ],
          const SizedBox(width: 8),
          // Pocket-Hide Countdown Selector
          PopupMenuButton<int>(
            color: const Color(0xFF1D2331),
            onSelected: controller.setShutterDelay,
            itemBuilder: (_) => const <PopupMenuEntry<int>>[
              PopupMenuItem<int>(
                value: 0,
                child: Text('立即拍照 (0s)', style: TextStyle(color: Colors.white)),
              ),
              PopupMenuItem<int>(
                value: 2,
                child: Text('防穿帮倒计时 2s', style: TextStyle(color: Colors.white)),
              ),
              PopupMenuItem<int>(
                value: 3,
                child: Text(
                  '防穿帮倒计时 3s (推荐收手机)',
                  style: TextStyle(color: Color(0xFFFFD60A)),
                ),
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
                    size: 14,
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
    final SyncedMediaEntry? latestShot =
        state.syncedMedia.isNotEmpty ? state.syncedMedia.first : null;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
      color: Colors.black,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: <Widget>[
          // Synced OEM Photo Tray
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

          // Pinned Remote OEM Shutter Button
          GestureDetector(
            onTap: controller.triggerPinnedShutter,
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
              child: Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: state.selectedDelaySec > 0
                    ? Text(
                        '${state.selectedDelaySec}s',
                        style: const TextStyle(
                          color: Colors.black,
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                        ),
                      )
                    : null,
              ),
            ),
          ),

          // One-tap Launch OEM Camera on Host
          IconButton.filledTonal(
            tooltip: '唤起主机系统原相机',
            style: IconButton.styleFrom(
              backgroundColor: Colors.white12,
              fixedSize: const Size(50, 50),
            ),
            onPressed: controller.requestOpenHostCamera,
            icon: const Icon(
              Icons.camera_alt_rounded,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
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
                '原相机成片同步 (${state.syncedMedia.length})',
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
                      '主机原相机每拍完一张照片，高清预览图会自动传回此处，\n可双指放大检查表情并一键拉取无损原片存入本机相册。',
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
                              ),
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                children: <Widget>[
                                  Expanded(
                                    child: Text(
                                      '${entry.item.width}×${entry.item.height} 原片 • ${sizeMb.toStringAsFixed(1)} MB\n(双指可放大预览图检查表情细节)',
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
