import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/host_screen_info.dart';
import '../../models/protocol_message.dart';
import '../../services/screen_cast_bridge.dart';
import '../../services/viewer_client_service.dart';
import '../../state/viewer_session_controller.dart';
import '../../theme/cam_tokens.dart';
import '../widgets/cam_widgets.dart';
import '../widgets/composition_overlay.dart';

class ViewerMonitorScreen extends ConsumerStatefulWidget {
  const ViewerMonitorScreen({super.key});

  @override
  ConsumerState<ViewerMonitorScreen> createState() =>
      _ViewerMonitorScreenState();
}

class _ViewerMonitorScreenState extends ConsumerState<ViewerMonitorScreen> {
  Offset? _draftShutterPoint;
  String? _sentCueName;
  bool _showDelayPopup = false;

  bool _immersive = false;
  bool _railCollapsed = false;

  /// Vertical position of the full-screen control rail (fraction of free space).
  double _railPosition = 0.4;

  final ScreenCastBridge _platform = ScreenCastBridge();

  @override
  void initState() {
    super.initState();
    unawaited(_platform.setKeepScreenOn(true));
  }

  @override
  void dispose() {
    unawaited(_platform.setKeepScreenOn(false));
    if (_immersive) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    super.dispose();
  }

  void _setImmersive(bool on) {
    setState(() {
      _immersive = on;
      _showDelayPopup = false;
      _railCollapsed = false;
    });
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      ),
    );
  }

  void _openFilmstripSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _FilmstripReviewSheet(),
    );
  }

  void _sendCueWithFeedback(
    DirectionNudge nudge,
    ViewerSessionController controller,
  ) {
    controller.sendDirectionNudge(nudge);
    setState(() => _sentCueName = nudge.name);
    Future<void>.delayed(const Duration(milliseconds: 900), () {
      if (mounted && _sentCueName == nudge.name) {
        setState(() => _sentCueName = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ViewerSessionState state = ref.watch(viewerSessionProvider);
    final ViewerSessionController controller =
        ref.read(viewerSessionProvider.notifier);

    // In full screen, the system back gesture leaves full screen first.
    return PopScope(
      canPop: !_immersive,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop && _immersive) _setImmersive(false);
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: _immersive
            ? _buildImmersiveBody(state, controller)
            : _buildStandardBody(state, controller),
      ),
    );
  }

  Widget _buildImmersiveBody(
    ViewerSessionState state,
    ViewerSessionController controller,
  ) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final bool showAppKeys = _canLeaveApp(state) && box.maxHeight >= 380;
        final double railHeight =
            _railCollapsed ? 64 : (showAppKeys ? 356 : 260);
        final double freeHeight =
            (box.maxHeight - railHeight).clamp(0.0, double.infinity);
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Center(child: _buildMirroredScreenArea(state, controller)),
            Positioned(
              right: _railCollapsed ? 0 : 6,
              top: freeHeight * _railPosition,
              child: GestureDetector(
                onVerticalDragUpdate: (DragUpdateDetails details) {
                  if (freeHeight <= 0) return;
                  setState(() {
                    _railPosition =
                        (_railPosition + details.delta.dy / freeHeight)
                            .clamp(0.0, 1.0);
                  });
                },
                child: _buildImmersiveRail(
                  state,
                  controller,
                  railHeight,
                  showAppKeys: showAppKeys,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Home and Recents leave the shared app, so they only exist when the Host
  /// shares everything instead of a whitelist.
  bool _canLeaveApp(ViewerSessionState state) =>
      state.isReceivingCast && !state.hostScreenInfo.whitelistEnabled;

  /// System navigation next to the picture: gesture-navigation phones have no
  /// visible back button to tap in the mirrored frame.
  Widget _buildSystemKeys(
    ViewerSessionState state,
    ViewerSessionController controller,
  ) {
    Widget key(IconData icon, String label, String action) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: CamHudGlass(
            width: 44,
            height: 44,
            borderRadius: 22,
            padding: EdgeInsets.zero,
            onTap: () => controller.sendGlobalAction(action),
            child: Icon(
              icon,
              size: 20,
              color: CamColors.text,
              semanticLabel: label,
            ),
          ),
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (_canLeaveApp(state)) ...<Widget>[
          key(Icons.layers_outlined, '主机最近任务', 'recents'),
          key(Icons.home_outlined, '主机回到桌面', 'home'),
        ],
        key(Icons.arrow_back_rounded, '主机返回', 'back'),
      ],
    );
  }

  /// Compact draggable rail so the mirrored picture can own the whole screen.
  Widget _buildImmersiveRail(
    ViewerSessionState state,
    ViewerSessionController controller,
    double height, {
    required bool showAppKeys,
  }) {
    final BoxDecoration decoration = BoxDecoration(
      color: const Color(0xB8141820),
      borderRadius: _railCollapsed
          ? const BorderRadius.horizontal(left: Radius.circular(16))
          : BorderRadius.circular(28),
      border: Border.all(color: CamColors.edgeStroke),
    );

    if (_railCollapsed) {
      return Semantics(
        button: true,
        label: '展开控制栏',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _railCollapsed = false),
          child: Container(
            width: 30,
            height: height,
            decoration: decoration,
            child: const Icon(
              Icons.chevron_left_rounded,
              color: CamColors.text,
              size: 22,
            ),
          ),
        ),
      );
    }

    final int shown = state.countdownRemaining > 0
        ? state.countdownRemaining
        : state.selectedDelaySec;
    return Container(
      width: 56,
      height: height,
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: decoration,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          IconButton(
            tooltip: '退出全屏',
            onPressed: () => _setImmersive(false),
            icon: const Icon(
              Icons.fullscreen_exit_rounded,
              color: CamColors.text,
            ),
          ),
          Semantics(
            button: true,
            label: '远程快门',
            child: GestureDetector(
              onTap: controller.triggerPinnedShutter,
              child: Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: state.isReceivingCast &&
                          !state.hostScreenInfo.isPrivacyPaused
                      ? Colors.white
                      : Colors.white38,
                  border: Border.all(color: const Color(0xFF7E8696), width: 3),
                ),
                child: shown > 0
                    ? Text(
                        '$shown',
                        style: CamText.monoLg.copyWith(
                          fontSize: 17,
                          color: CamColors.onAmber,
                        ),
                      )
                    : null,
              ),
            ),
          ),
          if (showAppKeys) ...<Widget>[
            IconButton(
              tooltip: '主机最近任务',
              onPressed: () => controller.sendGlobalAction('recents'),
              icon: const Icon(Icons.layers_outlined, color: CamColors.text),
            ),
            IconButton(
              tooltip: '主机回到桌面',
              onPressed: () => controller.sendGlobalAction('home'),
              icon: const Icon(Icons.home_outlined, color: CamColors.text),
            ),
          ],
          IconButton(
            tooltip: '主机返回',
            onPressed: () => controller.sendGlobalAction('back'),
            icon: const Icon(Icons.arrow_back_rounded, color: CamColors.text),
          ),
          IconButton(
            tooltip: '九宫格',
            onPressed: controller.toggleGrid,
            icon: Icon(
              Icons.grid_on_rounded,
              size: 20,
              color: state.showGrid ? CamColors.amber : CamColors.text,
            ),
          ),
          IconButton(
            tooltip: '收起控制栏',
            onPressed: () => setState(() => _railCollapsed = true),
            icon: const Icon(
              Icons.chevron_right_rounded,
              color: CamColors.text,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStandardBody(
    ViewerSessionState state,
    ViewerSessionController controller,
  ) {
    return SafeArea(
        child: Stack(
          children: <Widget>[
            Column(
              children: <Widget>[
                _buildFloatingHudBar(state, controller),
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      Center(
                        child: _buildMirroredScreenArea(state, controller),
                      ),
                      if (state.isReceivingCast)
                        Positioned(
                          right: 12,
                          bottom: 8,
                          child: _buildSystemKeys(state, controller),
                        ),
                    ],
                  ),
                ),
                _buildThreeTierDock(state, controller),
              ],
            ),

            // Floating Delay Popover matching `.dlpop`
            if (_showDelayPopup)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => setState(() => _showDelayPopup = false),
                  child: Stack(
                    children: <Widget>[
                      Positioned(
                        right: 12,
                        bottom: 146,
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: CamGlass.cardDecoration(
                            color: const Color(0xF2161A22),
                            radius: CamRadius.lg,
                            elevated: true,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const Padding(
                                padding: EdgeInsets.fromLTRB(8, 2, 8, 8),
                                child: Text(
                                  '防穿帮倒计时（按快门后收起副机）',
                                  style: CamText.micro,
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <int>[0, 2, 3, 5].map((int sec) {
                                  final bool sel =
                                      state.selectedDelaySec == sec;
                                  return GestureDetector(
                                    onTap: () {
                                      controller.setShutterDelay(sec);
                                      setState(() => _showDelayPopup = false);
                                    },
                                    child: Container(
                                      width: 54,
                                      height: 44,
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 2,
                                      ),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: sel
                                            ? CamColors.amber
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(11),
                                      ),
                                      child: Text(
                                        '${sec}s',
                                        style: CamText.monoLg.copyWith(
                                          fontSize: 15.5,
                                          color: sel
                                              ? CamColors.onAmber
                                              : CamColors.text2,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ),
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

  Widget _buildFloatingHudBar(
    ViewerSessionState state,
    ViewerSessionController controller,
  ) {
    final HostScreenInfo info = state.hostScreenInfo;

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      child: Row(
        children: <Widget>[
          CamHudGlass(
            width: 38,
            padding: EdgeInsets.zero,
            onTap: () async {
              final NavigatorState nav = Navigator.of(context);
              await controller.disconnectFromHost();
              if (mounted) nav.pop();
            },
            child: const Icon(
              Icons.close_rounded,
              color: CamColors.text,
              size: 19,
            ),
          ),
          const SizedBox(width: 6),
          // RTT / FPS / Privacy Pill (shrinks on narrow phones)
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: CamHudGlass(
            padding: const EdgeInsets.symmetric(horizontal: 11),
            borderColor: info.isPrivacyPaused
                ? CamColors.red.withValues(alpha: 0.45)
                : CamColors.edgeStroke,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                CamBreathingDot(
                  color: info.isPrivacyPaused
                      ? CamColors.red
                      : state.isConnected
                          ? CamColors.green
                          : CamColors.red,
                  animate: state.isConnected && !info.isPrivacyPaused,
                ),
                const SizedBox(width: 7),
                ValueListenableBuilder<int>(
                  valueListenable: controller.clientService.rttMsNotifier,
                  builder: (_, int rtt, _) {
                    return ValueListenableBuilder<int>(
                      valueListenable: controller.clientService.fpsNotifier,
                      builder: (_, int fps, _) {
                        if (!state.isReceivingCast) {
                          return Text(
                            state.isConnected
                                ? '未投屏'
                                : state.phase ==
                                        ViewerConnectionPhase.reconnecting
                                    ? '重连中'
                                    : '已断开',
                            style: const TextStyle(
                              color: CamColors.redSoftText,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          );
                        }
                        if (info.isPrivacyPaused) {
                          return const Text(
                            '隐私暂停',
                            style: TextStyle(
                              color: CamColors.redSoftText,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          );
                        }
                        return Text(
                          '${rtt > 0 ? "${rtt}ms" : "直连"} • ${fps}fps',
                          style: CamText.mono.copyWith(
                            color: CamColors.green,
                            fontWeight: FontWeight.w600,
                          ),
                        );
                      },
                    );
                  },
                ),
              ],
            ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          // Resolution Pill
          CamHudGlass(
            onTap: controller.cycleStreamQuality,
            child: Text(
              '${info.qualityPreset.shortSide}P',
              style: CamText.mono.copyWith(
                color: CamColors.text,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 6),
          // Grid Button
          CamHudGlass(
            width: 38,
            padding: EdgeInsets.zero,
            onTap: controller.toggleGrid,
            child: Icon(
              Icons.grid_on_rounded,
              size: 18,
              color: state.showGrid ? CamColors.amber : CamColors.text,
            ),
          ),
          const SizedBox(width: 6),
          // Auto-Save Original Button
          CamHudGlass(
            width: 38,
            padding: EdgeInsets.zero,
            onTap: controller.toggleAutoSaveOriginals,
            child: Icon(
              state.autoSaveOriginals
                  ? Icons.cloud_done_rounded
                  : Icons.save_alt_rounded,
              size: 18,
              color: state.autoSaveOriginals ? CamColors.amber : CamColors.text,
              semanticLabel: state.autoSaveOriginals ? '自动存原片：开' : '自动存原片：关',
            ),
          ),
          const SizedBox(width: 6),
          // Full Screen Button
          CamHudGlass(
            width: 38,
            padding: EdgeInsets.zero,
            onTap: () => _setImmersive(true),
            child: const Icon(
              Icons.fullscreen_rounded,
              size: 23,
              color: CamColors.text,
              semanticLabel: '全屏监看',
            ),
          ),
        ],
      ),
    );
  }

  /// Shown instead of a frozen last frame whenever no live picture is coming in.
  Widget _buildNoPicture(
    ViewerSessionState state,
    ViewerSessionController controller,
  ) {
    final bool reconnecting =
        state.phase == ViewerConnectionPhase.reconnecting ||
            state.phase == ViewerConnectionPhase.probingHost ||
            state.phase == ViewerConnectionPhase.joiningHotspot;
    final String text;
    String? action;
    VoidCallback? onAction;
    if (reconnecting) {
      text = '连接已断开，正在自动重连';
    } else if (!state.isConnected) {
      text = '无法重新连上主机\n请确认两台手机仍在同一网络';
      action = '重试连接';
      onAction = controller.retryConnection;
    } else if (!state.hostScreenInfo.isCasting) {
      text = '已连接主机，但还没有开始投屏';
      action = '请主机开启投屏';
      onAction = controller.requestOpenHostCamera;
    } else {
      text = '正在同步原相机画面';
    }

    return Container(
      color: CamColors.surface1,
      padding: const EdgeInsets.all(20),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (action == null)
            const CircularProgressIndicator(
              color: CamColors.amber,
              strokeWidth: 2.5,
            )
          else
            Icon(
              state.isConnected
                  ? Icons.cast_rounded
                  : Icons.wifi_off_rounded,
              color: CamColors.text2,
              size: 34,
            ),
          const SizedBox(height: 16),
          Text(text, textAlign: TextAlign.center, style: CamText.caption),
          if (action != null) ...<Widget>[
            const SizedBox(height: 18),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: CamColors.amber,
                foregroundColor: CamColors.onAmber,
                minimumSize: const Size(0, 46),
                padding: const EdgeInsets.symmetric(horizontal: 18),
                shape: const RoundedRectangleBorder(
                  borderRadius: CamRadius.md,
                ),
              ),
              onPressed: onAction,
              child: Text(action, style: CamText.button),
            ),
          ],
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
    final bool isCalibrating =
        state.interactionMode == ViewerInteractionMode.pinShutter;
    final Offset activePin = _draftShutterPoint ?? state.shutterPoint;

    return Padding(
      padding: _immersive
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: AspectRatio(
        aspectRatio: info.aspectRatio,
        child: Container(
          decoration: _immersive
              ? const BoxDecoration(color: Colors.black)
              : BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0x26FFFFFF)),
                  boxShadow: const <BoxShadow>[
                    BoxShadow(
                      color: Color(0x8C000000),
                      blurRadius: 40,
                      offset: Offset(0, 14),
                    ),
                  ],
                ),
          clipBehavior: Clip.antiAlias,
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              Offset normalize(Offset local) {
                return Offset(
                  (local.dx / constraints.maxWidth).clamp(0.01, 0.99),
                  (local.dy / constraints.maxHeight).clamp(0.01, 0.99),
                );
              }

              // In touch mode every finger is forwarded as it moves, so drags,
              // long presses and pinches reach the Host unchanged.
              final bool liveTouch = state.canControlHost &&
                  state.interactionMode == ViewerInteractionMode.remoteTouch;

              return Listener(
                onPointerDown: (PointerDownEvent e) {
                  if (liveTouch) {
                    controller.touchDown(e.pointer, normalize(e.localPosition));
                  }
                },
                onPointerMove: (PointerMoveEvent e) =>
                    controller.touchMove(e.pointer, normalize(e.localPosition)),
                onPointerUp: (PointerUpEvent e) =>
                    controller.touchUp(e.pointer, normalize(e.localPosition)),
                onPointerCancel: (PointerCancelEvent e) =>
                    controller.touchUp(e.pointer),
                child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (TapUpDetails details) {
                  final Offset pt = normalize(details.localPosition);
                  if (isCalibrating) {
                    setState(() => _draftShutterPoint = pt);
                  } else if (!isDrawing && !liveTouch) {
                    // Explains why remote control is unavailable right now.
                    controller.handleScreenTap(pt);
                  }
                },
                onPanStart: (DragStartDetails details) {
                  final Offset pt = normalize(details.localPosition);
                  if (isCalibrating) {
                    setState(() => _draftShutterPoint = pt);
                  } else if (isDrawing) {
                    controller.startDrawingStroke(pt);
                  }
                },
                onPanUpdate: (DragUpdateDetails details) {
                  final Offset pt = normalize(details.localPosition);
                  if (isCalibrating) {
                    setState(() => _draftShutterPoint = pt);
                  } else if (isDrawing) {
                    controller.updateDrawingStroke(pt);
                  }
                },
                onPanEnd: (_) {
                  if (isDrawing) {
                    controller.finishDrawingStroke();
                  }
                },
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    // Live Mirrored Screen Feed
                    RepaintBoundary(
                      child: ValueListenableBuilder<Uint8List?>(
                        valueListenable:
                            controller.clientService.liveFrameNotifier,
                        builder: (_, Uint8List? frameBytes, _) {
                          if (!state.isReceivingCast ||
                              frameBytes == null ||
                              frameBytes.isEmpty) {
                            return _buildNoPicture(state, controller);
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

                    // Synchronized Composition Overlay & Crosshair
                    if (state.isReceivingCast && !info.isPrivacyPaused)
                      CompositionOverlay(
                        showGrid: state.showGrid,
                        strokes: state.strokes,
                        tapFeedbackPoint: state.lastTapFeedbackPoint,
                        pinnedShutterPoint: activePin,
                        showPinnedShutterMarker: isCalibrating,
                        countdownRemaining: state.countdownRemaining,
                      ),

                    // Interactive Calibration Floating Card matching `.calib .box`
                    if (isCalibrating && !info.isPrivacyPaused)
                      Positioned(
                        left: 14,
                        right: 14,
                        top: constraints.maxHeight * 0.28,
                        child: ClipRRect(
                          borderRadius: CamRadius.lg,
                          child: BackdropFilter(
                            filter: CamGlass.hudBlur,
                            child: Container(
                              padding: const EdgeInsets.all(15),
                              decoration: BoxDecoration(
                                color: CamGlass.hudFill,
                                borderRadius: CamRadius.lg,
                                border: Border.all(color: CamColors.edgeStroke),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  const Text(
                                    '拖动或点击画面，将准星对准主机快门键',
                                    textAlign: TextAlign.center,
                                    style: CamText.label,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'X ${(activePin.dx * 100).round()}%   •   Y ${(activePin.dy * 100).round()}%',
                                    style: CamText.mono.copyWith(
                                      color: CamColors.amber,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  SizedBox(
                                    width: double.infinity,
                                    height: 44,
                                    child: FilledButton(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: CamColors.amber,
                                        foregroundColor: CamColors.onAmber,
                                        shape: const RoundedRectangleBorder(
                                          borderRadius: CamRadius.md,
                                        ),
                                      ),
                                      onPressed: () {
                                        controller.handleScreenTap(activePin);
                                        setState(
                                          () => _draftShutterPoint = null,
                                        );
                                      },
                                      child: const Text(
                                        '标定到这里',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),

                    // Frosted Privacy Shield Black-Out matching `.priv`
                    if (state.isReceivingCast && info.isPrivacyPaused)
                      ClipRect(
                        child: BackdropFilter(
                          filter: CamGlass.privacyBlur,
                          child: Container(
                            color: CamGlass.privacyFill,
                            padding: const EdgeInsets.symmetric(horizontal: 28),
                            alignment: Alignment.center,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Container(
                                  width: 88,
                                  height: 88,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.045),
                                    borderRadius: BorderRadius.circular(28),
                                    border: Border.all(
                                      color: CamColors.edgeHighlight,
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.lock_outline_rounded,
                                    color: CamColors.red,
                                    size: 38,
                                  ),
                                ),
                                const SizedBox(height: 22),
                                const Text(
                                  '白名单隐私保护中',
                                  style: TextStyle(
                                    color: CamColors.text,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  info.privacyReason.isNotEmpty
                                      ? info.privacyReason
                                      : '主机已离开白名单应用，画面自动黑屏\n回到相机后会立即恢复',
                                  textAlign: TextAlign.center,
                                  style: CamText.caption,
                                ),
                                const SizedBox(height: 24),
                                SizedBox(
                                  height: 48,
                                  child: FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: CamColors.amber,
                                      foregroundColor: CamColors.onAmber,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 22,
                                      ),
                                      shape: const RoundedRectangleBorder(
                                        borderRadius: CamRadius.md,
                                      ),
                                    ),
                                    onPressed: controller.requestOpenHostCamera,
                                    icon: const Icon(
                                      Icons.camera_alt_rounded,
                                      size: 18,
                                    ),
                                    label: const Text(
                                      '提醒主机打开原相机',
                                      style: CamText.button,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                    // Floating Toast Pill
                    if (state.statusBanner != null)
                      Positioned(
                        top: _immersive ? 48 : 12,
                        left: 14,
                        right: 14,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 15,
                              vertical: 8,
                            ),
                            decoration: CamGlass.cardDecoration(
                              color: const Color(0xF220252F),
                              radius: const BorderRadius.all(
                                Radius.circular(20),
                              ),
                              elevated: true,
                            ),
                            child: Text(
                              state.statusBanner!,
                              textAlign: TextAlign.center,
                              style: CamText.label,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildThreeTierDock(
    ViewerSessionState state,
    ViewerSessionController controller,
  ) {
    final SyncedMediaEntry? latestShot =
        state.syncedMedia.isNotEmpty ? state.syncedMedia.first : null;
    final bool hostPrivacyPaused = state.hostScreenInfo.isPrivacyPaused;

    return Container(
      padding: const EdgeInsets.only(top: 6, bottom: 10),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0x0007090D), Color(0xEB07090D)],
          stops: <double>[0.0, 0.28],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          // Tier 1: Horizontal Frosted Direction Nudge Pills
          SizedBox(
            height: 36,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              scrollDirection: Axis.horizontal,
              itemCount: DirectionNudge.values.length,
              separatorBuilder: (_, _) => const SizedBox(width: 7),
              itemBuilder: (_, int index) {
                final DirectionNudge nudge = DirectionNudge.values[index];
                final bool sent = _sentCueName == nudge.name;
                return CamHudGlass(
                  height: 34,
                  borderRadius: 17,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  fillColor: sent ? CamColors.green : CamGlass.hudFill,
                  onTap: () => _sendCueWithFeedback(nudge, controller),
                  child: Text(
                    nudge.label,
                    style: CamText.label.copyWith(
                      fontSize: 12.5,
                      color: sent ? CamColors.onGreen : CamColors.text,
                    ),
                  ),
                );
              },
            ),
          ),

          const SizedBox(height: 8),

          // Tier 2: Icon + Label Tool Rail + Delay Trigger
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: SizedBox(
              height: 50,
              child: Row(
                children: <Widget>[
                  _toolButton(
                    icon: Icons.touch_app_outlined,
                    label: '全触控',
                    active: state.interactionMode ==
                        ViewerInteractionMode.remoteTouch,
                    onTap: () {
                      setState(() => _draftShutterPoint = null);
                      controller.setInteractionMode(
                        ViewerInteractionMode.remoteTouch,
                      );
                    },
                  ),
                  _toolButton(
                    icon: Icons.my_location_rounded,
                    label: '标定快门',
                    active: state.interactionMode ==
                        ViewerInteractionMode.pinShutter,
                    onTap: () {
                      setState(() => _draftShutterPoint = state.shutterPoint);
                      controller.setInteractionMode(
                        ViewerInteractionMode.pinShutter,
                      );
                    },
                  ),
                  _toolButton(
                    icon: Icons.crop_free_rounded,
                    label: '画站位框',
                    active:
                        state.interactionMode == ViewerInteractionMode.poseBox,
                    onTap: () => controller
                        .setInteractionMode(ViewerInteractionMode.poseBox),
                  ),
                  _toolButton(
                    icon: Icons.gesture_rounded,
                    label: '画箭头',
                    active:
                        state.interactionMode == ViewerInteractionMode.freehand,
                    onTap: () => controller
                        .setInteractionMode(ViewerInteractionMode.freehand),
                  ),
                  if (state.strokes.isNotEmpty) ...<Widget>[
                    _miniIconButton(
                      icon: Icons.undo_rounded,
                      onTap: controller.undoLastStroke,
                    ),
                    _miniIconButton(
                      icon: Icons.delete_outline_rounded,
                      onTap: controller.clearAllStrokes,
                    ),
                  ],
                  Container(
                    width: 1,
                    height: 26,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    color: CamColors.line,
                  ),
                  InkWell(
                    onTap: () =>
                        setState(() => _showDelayPopup = !_showDelayPopup),
                    borderRadius: BorderRadius.circular(11),
                    child: SizedBox(
                      width: 54,
                      height: 50,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Text(
                            '${state.selectedDelaySec}s',
                            style: CamText.monoLg.copyWith(
                              fontSize: 16,
                              color: state.selectedDelaySec > 0
                                  ? CamColors.amber
                                  : CamColors.text,
                            ),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            '防穿帮',
                            style: TextStyle(
                              color: CamColors.text2,
                              fontSize: 10.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 4),

          // Tier 3: Stacked Photo Tray + Brushed-Metal Mechanical Shutter + Wake Camera
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                // Stacked Photo Tray
                GestureDetector(
                  onTap: _openFilmstripSheet,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      // Subtle stacked rear card
                      Transform.translate(
                        offset: const Offset(4, -3),
                        child: Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            color: const Color(0xFF2B303A),
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: const Color(0xFF525968),
                              width: 1,
                            ),
                          ),
                        ),
                      ),
                      Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: CamColors.surface2,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.75),
                            width: 1.5,
                          ),
                          image: latestShot?.thumbnailBytes != null
                              ? DecorationImage(
                                  image:
                                      MemoryImage(latestShot!.thumbnailBytes!),
                                  fit: BoxFit.cover,
                                )
                              : null,
                        ),
                        child: latestShot?.thumbnailBytes == null
                            ? const Icon(
                                Icons.photo_outlined,
                                color: CamColors.text2,
                              )
                            : null,
                      ),
                      if (state.syncedMedia.isNotEmpty)
                        Positioned(
                          right: -9,
                          top: -9,
                          child: Container(
                            constraints: const BoxConstraints(minWidth: 22),
                            height: 22,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: CamColors.green,
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: CamColors.bg,
                                width: 2.2,
                              ),
                            ),
                            child: Text(
                              '${state.syncedMedia.length}',
                              style: const TextStyle(
                                color: CamColors.onGreen,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

                // Brushed-Metal Machined Mechanical Shutter
                CamMechanicalShutterButton(
                  enabled: !hostPrivacyPaused,
                  delaySec: state.selectedDelaySec,
                  countdownRemaining: state.countdownRemaining,
                  onTap: controller.triggerPinnedShutter,
                ),

                // Wake Host OEM Camera Button
                GestureDetector(
                  onTap: controller.requestOpenHostCamera,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: hostPrivacyPaused
                              ? CamColors.amber
                              : CamColors.surface3,
                          border: Border.all(color: CamColors.edgeStroke),
                        ),
                        child: Icon(
                          Icons.camera_alt_outlined,
                          size: 20,
                          color: hostPrivacyPaused
                              ? CamColors.onAmber
                              : CamColors.text,
                        ),
                      ),
                      const SizedBox(height: 5),
                      const Text(
                        '唤起原相机',
                        style: TextStyle(
                          color: CamColors.text2,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolButton({
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          height: 48,
          decoration: BoxDecoration(
            color: active
                ? CamColors.amber.withValues(alpha: 0.11)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(
                icon,
                size: 19,
                color: active ? CamColors.amber : CamColors.text2,
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: active ? CamColors.amber : CamColors.text2,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniIconButton({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 34,
        height: 48,
        child: Icon(icon, size: 18, color: CamColors.text2),
      ),
    );
  }
}

/// Filmstrip Photo Review Sheet matching `#sh-film` from the Claude prototype.
class _FilmstripReviewSheet extends ConsumerStatefulWidget {
  const _FilmstripReviewSheet();

  @override
  ConsumerState<_FilmstripReviewSheet> createState() =>
      _FilmstripReviewSheetState();
}

class _FilmstripReviewSheetState extends ConsumerState<_FilmstripReviewSheet> {
  int _selectedIndex = 0;
  final TransformationController _zoomCtrl = TransformationController();
  double _zoomLevel = 1.0;

  @override
  void dispose() {
    _zoomCtrl.dispose();
    super.dispose();
  }

  void _cycleZoom() {
    final double next = _zoomLevel > 1.2 ? 1.0 : 2.5;
    setState(() => _zoomLevel = next);
    _zoomCtrl.value = Matrix4.diagonal3Values(next, next, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final ViewerSessionState state = ref.watch(viewerSessionProvider);
    final ViewerSessionController controller =
        ref.read(viewerSessionProvider.notifier);

    final List<SyncedMediaEntry> media = state.syncedMedia;
    final int safeIdx =
        media.isEmpty ? 0 : _selectedIndex.clamp(0, media.length - 1);
    final SyncedMediaEntry? current = media.isEmpty ? null : media[safeIdx];

    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: const BoxDecoration(
        color: CamColors.sheet,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: CamColors.edgeHighlight)),
      ),
      child: Column(
        children: <Widget>[
          const CamSheetHandle(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 8, 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Row(
                    children: <Widget>[
                      const Text(
                        '同步成片',
                        style: TextStyle(
                          color: CamColors.text,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        media.isEmpty ? '0' : '${safeIdx + 1}/${media.length}',
                        style: CamText.mono,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, color: CamColors.text2),
                ),
              ],
            ),
          ),

          // Main Zoomable Photo Stage
          Expanded(
            child: current == null
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(28),
                      child: Text(
                        '主机原相机每拍完一张照片，高清预览图会自动传回此处，\n可双指放大检查表情并一键保存无损原片到本机相册。',
                        textAlign: TextAlign.center,
                        style: CamText.caption,
                      ),
                    ),
                  )
                : Container(
                    margin: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: CamColors.bg,
                      borderRadius: CamRadius.lg,
                      border: Border.all(color: CamColors.edgeStroke),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        if (current.thumbnailBytes != null &&
                            current.thumbnailBytes!.isNotEmpty)
                          GestureDetector(
                            onDoubleTap: _cycleZoom,
                            child: InteractiveViewer(
                              transformationController: _zoomCtrl,
                              minScale: 1.0,
                              maxScale: 4.0,
                              onInteractionEnd: (_) {
                                setState(
                                  () => _zoomLevel =
                                      _zoomCtrl.value.getMaxScaleOnAxis(),
                                );
                              },
                              child: Image.memory(
                                current.thumbnailBytes!,
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                        Positioned(
                          right: 12,
                          bottom: 12,
                          child: CamHudGlass(
                            height: 36,
                            onTap: _cycleZoom,
                            child: Text(
                              '${_zoomLevel.toStringAsFixed(1)}×',
                              style: CamText.mono.copyWith(
                                color: CamColors.amber,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),

          if (current != null) ...<Widget>[
            // Metadata Row
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    '${current.item.width} × ${current.item.height}',
                    style: CamText.mono,
                  ),
                  Text(
                    '${(current.item.fileSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB  JPEG',
                    style: CamText.mono,
                  ),
                ],
              ),
            ),

            // Horizontal Filmstrip
            SizedBox(
              height: 82,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                scrollDirection: Axis.horizontal,
                itemCount: media.length,
                separatorBuilder: (_, _) => const SizedBox(width: 9),
                itemBuilder: (_, int idx) {
                  final SyncedMediaEntry item = media[idx];
                  final bool selected = idx == safeIdx;
                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        _selectedIndex = idx;
                        _zoomLevel = 1.0;
                        _zoomCtrl.value = Matrix4.identity();
                      });
                    },
                    child: Opacity(
                      opacity: selected ? 1.0 : 0.55,
                      child: Container(
                        width: 48,
                        height: 64,
                        decoration: BoxDecoration(
                          color: CamColors.surface2,
                          borderRadius: BorderRadius.circular(9),
                          border: selected
                              ? Border.all(color: CamColors.amber, width: 2)
                              : Border.all(color: CamColors.edgeStroke),
                          image: item.thumbnailBytes != null
                              ? DecorationImage(
                                  image: MemoryImage(item.thumbnailBytes!),
                                  fit: BoxFit.cover,
                                )
                              : null,
                        ),
                        child: item.isSavedToGallery
                            ? Align(
                                alignment: Alignment.bottomRight,
                                child: Container(
                                  width: 16,
                                  height: 16,
                                  margin: const EdgeInsets.all(3),
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: CamColors.green,
                                  ),
                                  child: const Icon(
                                    Icons.check_rounded,
                                    size: 11,
                                    color: CamColors.onGreen,
                                  ),
                                ),
                              )
                            : null,
                      ),
                    ),
                  );
                },
              ),
            ),

            // Primary Save Lossless Original CTA
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 26),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: current.isSavedToGallery
                        ? CamColors.surface3
                        : CamColors.amber,
                    foregroundColor: current.isSavedToGallery
                        ? CamColors.green
                        : CamColors.onAmber,
                    shape: const RoundedRectangleBorder(
                      borderRadius: CamRadius.md,
                    ),
                  ),
                  onPressed:
                      current.isSavingOriginal || current.isSavedToGallery
                          ? null
                          : () => controller.saveOriginalToViewerGallery(
                                current.item.id,
                              ),
                  icon: current.isSavingOriginal
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: CamColors.onAmber,
                          ),
                        )
                      : Icon(
                          current.isSavedToGallery
                              ? Icons.check_rounded
                              : Icons.download_rounded,
                          size: 19,
                        ),
                  label: Text(
                    current.isSavedToGallery
                        ? '已保存无损原片至本机相册'
                        : current.isSavingOriginal
                            ? '正在拉取无损原片...'
                            : '保存无损原片至相册',
                    style: CamText.button,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
