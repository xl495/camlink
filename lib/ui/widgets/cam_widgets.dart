import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../theme/cam_tokens.dart';

/// Standard machined card with subtle 1px metallic rim lighting.
class CamCard extends StatelessWidget {
  const CamCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color = CamGlass.cardFill,
    this.borderColor = CamColors.edgeStroke,
    this.radius = CamRadius.lg,
    this.elevated = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  final Color borderColor;
  final BorderRadius radius;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: CamGlass.cardDecoration(
        color: color,
        radius: radius,
        borderColor: borderColor,
        elevated: elevated,
      ),
      child: child,
    );
  }
}

/// Frosted-glass pill used in the Viewer HUD and Cue Strip.
class CamHudGlass extends StatelessWidget {
  const CamHudGlass({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 12),
    this.height = 38,
    this.width,
    this.borderRadius = 19,
    this.fillColor = CamGlass.hudFill,
    this.borderColor = CamColors.edgeStroke,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final double height;
  final double? width;
  final double borderRadius;
  final Color fillColor;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    final Widget body = ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: CamGlass.hudBlur,
        child: Container(
          height: height,
          width: width,
          padding: padding,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: fillColor,
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(color: borderColor, width: 1.0),
          ),
          child: child,
        ),
      ),
    );

    if (onTap == null) return body;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(borderRadius),
        child: body,
      ),
    );
  }
}

/// Breathing status dot matching `@keyframes breathe` (2000ms).
class CamBreathingDot extends StatefulWidget {
  const CamBreathingDot({
    super.key,
    this.color = CamColors.green,
    this.size = 7.0,
    this.animate = true,
  });

  final Color color;
  final double size;
  final bool animate;

  @override
  State<CamBreathingDot> createState() => _CamBreathingDotState();
}

class _CamBreathingDotState extends State<CamBreathingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: CamMotion.breathe);
    if (widget.animate) {
      _ctrl.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant CamBreathingDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate && !_ctrl.isAnimating) {
      _ctrl.repeat(reverse: true);
    } else if (!widget.animate && _ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, _) {
        final double glow = widget.animate ? (1.0 - _ctrl.value) * 5.0 : 0.0;
        return Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.color,
            boxShadow: glow > 0.2
                ? <BoxShadow>[
                    BoxShadow(
                      color: widget.color.withValues(alpha: 0.55 * _ctrl.value),
                      blurRadius: glow * 1.6,
                      spreadRadius: glow * 0.5,
                    ),
                  ]
                : null,
          ),
        );
      },
    );
  }
}

/// Custom CamLink brand mark (interlocking amber/white rings + viewfinder corners).
class CamBrandMark extends StatelessWidget {
  const CamBrandMark({super.key, this.size = 36});
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _BrandMarkPainter()),
    );
  }
}

class _BrandMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.width / 36.0;
    final Paint white = Paint()
      ..color = CamColors.text
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6 * s
      ..strokeCap = StrokeCap.round;
    final Paint amber = Paint()
      ..color = CamColors.amber
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6 * s
      ..strokeCap = StrokeCap.round;

    // Top-left & bottom-right viewfinder corners
    final Path tl = Path()
      ..moveTo(11 * s, 3 * s)
      ..lineTo(7 * s, 3 * s)
      ..quadraticBezierTo(3 * s, 3 * s, 3 * s, 7 * s)
      ..lineTo(3 * s, 11 * s);
    final Path br = Path()
      ..moveTo(25 * s, 33 * s)
      ..lineTo(29 * s, 33 * s)
      ..quadraticBezierTo(33 * s, 33 * s, 33 * s, 29 * s)
      ..lineTo(33 * s, 25 * s);
    canvas.drawPath(tl, white);
    canvas.drawPath(br, white);

    // Interlocking dual rings
    canvas.drawCircle(Offset(14.5 * s, 18 * s), 6.6 * s, amber);
    canvas.drawCircle(Offset(21.5 * s, 18 * s), 6.6 * s, white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Tactile machined camera lens artwork used on the HomeScreen Host card.
class CamMachinedLensArtwork extends StatelessWidget {
  const CamMachinedLensArtwork({super.key, this.size = 224});
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _MachinedLensPainter()),
    );
  }
}

class _MachinedLensPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = Offset(size.width / 2, size.height / 2);
    final double r = size.width / 2;

    // Outer anodized aluminum barrel with sweep gradient
    final Paint outerBarrel = Paint()
      ..shader = const SweepGradient(
        startAngle: 3.6,
        colors: <Color>[
          Color(0xFF2B3039),
          Color(0xFF14171D),
          Color(0xFF363C47),
          Color(0xFF12151A),
          Color(0xFF2C313B),
          Color(0xFF101318),
          Color(0xFF2B3039),
        ],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r, outerBarrel);

    // Knurled focus ring grooves
    canvas.drawCircle(c, r * 0.94, Paint()..color = const Color(0xFF0C0E12));
    final Paint knurl = Paint()
      ..color = const Color(0xFF20252E)
      ..strokeWidth = 1.1;
    for (int i = 0; i < 90; i++) {
      final double a = (i * 4.0) * math.pi / 180.0;
      canvas.drawLine(
        Offset(c.dx + math.cos(a) * r * 0.83, c.dy + math.sin(a) * r * 0.83),
        Offset(c.dx + math.cos(a) * r * 0.93, c.dy + math.sin(a) * r * 0.93),
        knurl,
      );
    }

    // Inner step ring
    canvas.drawCircle(c, r * 0.81, Paint()..color = const Color(0xFF0B0D11));
    canvas.drawCircle(
      c,
      r * 0.81,
      Paint()
        ..color = const Color(0xFF2A2F39)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Amber Leica-style index dot
    canvas.drawCircle(
      Offset(c.dx - r * 0.72, c.dy + r * 0.14),
      3.0,
      Paint()..color = CamColors.amber,
    );

    // Multi-coated optical glass element
    final double glassR = r * 0.58;
    final Paint glass = Paint()
      ..shader = const RadialGradient(
        colors: <Color>[
          Color(0xFF05070A),
          Color(0xFF0B1A26),
          Color(0xFF12283A),
          Color(0xFF0A0F16),
        ],
        stops: <double>[0.24, 0.46, 0.68, 1.0],
      ).createShader(Rect.fromCircle(center: c, radius: glassR));
    canvas.drawCircle(c, glassR, glass);
    canvas.drawCircle(
      c,
      glassR,
      Paint()
        ..color = const Color(0xFF1D222B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    // Inner aperture core
    canvas.drawCircle(c, r * 0.27, Paint()..color = const Color(0xFF020406));
    canvas.drawCircle(
      c,
      r * 0.27,
      Paint()
        ..color = const Color(0x2264D2FF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Anti-reflective coating glints (ice blue + warm amber)
    canvas.save();
    canvas.translate(c.dx - r * 0.22, c.dy + r * 0.18);
    canvas.rotate(0.66);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: r * 0.34, height: r * 0.14),
      Paint()
        ..color = const Color(0x4596CDFF)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );
    canvas.restore();

    canvas.save();
    canvas.translate(c.dx + r * 0.24, c.dy - r * 0.26);
    canvas.rotate(0.66);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: r * 0.14, height: r * 0.08),
      Paint()
        ..color = const Color(0x55FFD60A)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Live animated 48-bar emerald green signal spectrum shown when Host is casting.
class CamLiveWaveform extends StatefulWidget {
  const CamLiveWaveform({super.key, this.height = 64});
  final double height;

  @override
  State<CamLiveWaveform> createState() => _CamLiveWaveformState();
}

class _CamLiveWaveformState extends State<CamLiveWaveform>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, _) {
          return CustomPaint(
            painter: _WaveformPainter(phase: _ctrl.value * math.pi * 2),
          );
        },
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  const _WaveformPainter({required this.phase});
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    const int count = 56;
    final double barSlot = size.width / count;
    final double barW = (barSlot - 2.6).clamp(1.5, 4.0);
    final Paint paint = Paint()..style = PaintingStyle.fill;

    for (int i = 0; i < count; i++) {
      final double t = i / count;
      final double amp = (0.32 +
              0.24 * math.sin(phase + i * 0.36) +
              0.16 * math.sin(phase * 2.1 - i * 0.72) +
              0.14 * math.cos(i * 1.15))
          .clamp(0.10, 0.96);
      final double h = size.height * amp * 0.84;
      final double x = i * barSlot + (barSlot - barW) / 2;
      final double y = (size.height - h) / 2;

      paint.color = i >= count - 3
          ? CamColors.green
          : CamColors.green.withValues(alpha: 0.12 + 0.58 * t);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, barW, h),
          const Radius.circular(2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) =>
      oldDelegate.phase != phase;
}

/// Spinning emerald radar sweep for mDNS nearby host discovery.
class CamRadarSweep extends StatefulWidget {
  const CamRadarSweep({super.key, this.size = 54});
  final double size;

  @override
  State<CamRadarSweep> createState() => _CamRadarSweepState();
}

class _CamRadarSweepState extends State<CamRadarSweep>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, _) {
          return CustomPaint(
            painter: _RadarPainter(angle: _ctrl.value * math.pi * 2),
          );
        },
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  const _RadarPainter({required this.angle});
  final double angle;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = Offset(size.width / 2, size.height / 2);
    final double r = size.width / 2;

    canvas.drawCircle(
      c,
      r - 0.5,
      Paint()
        ..color = CamColors.green.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    canvas.drawCircle(
      c,
      r * 0.62,
      Paint()
        ..color = CamColors.green.withValues(alpha: 0.16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angle);
    final Paint sweep = Paint()
      ..shader = const SweepGradient(
        colors: <Color>[
          Colors.transparent,
          Colors.transparent,
          Color(0x8C30D158),
        ],
        stops: <double>[0.0, 0.62, 1.0],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: r));
    canvas.drawCircle(Offset.zero, r, sweep);
    canvas.restore();

    canvas.drawCircle(c, 3.0, Paint()..color = CamColors.green);
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) =>
      oldDelegate.angle != angle;
}

/// Brushed-metal machined mechanical shutter button with animated press depression
/// and circular amber countdown progress ring.
class CamMechanicalShutterButton extends StatefulWidget {
  const CamMechanicalShutterButton({
    super.key,
    required this.onTap,
    this.delaySec = 0,
    this.countdownRemaining = 0,
    this.enabled = true,
  });

  final VoidCallback onTap;
  final int delaySec;
  final int countdownRemaining;
  final bool enabled;

  @override
  State<CamMechanicalShutterButton> createState() =>
      _CamMechanicalShutterButtonState();
}

class _CamMechanicalShutterButtonState
    extends State<CamMechanicalShutterButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final double progress =
        (widget.countdownRemaining > 0 && widget.delaySec > 0)
            ? (widget.countdownRemaining / widget.delaySec).clamp(0.0, 1.0)
            : 0.0;

    return GestureDetector(
      onTapDown: widget.enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: widget.enabled
          ? (_) {
              setState(() => _pressed = false);
              widget.onTap();
            }
          : null,
      onTapCancel: () => setState(() => _pressed = false),
      child: Opacity(
        opacity: widget.enabled ? 1.0 : 0.42,
        child: SizedBox(
          width: 92,
          height: 92,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              if (progress > 0)
                SizedBox(
                  width: 90,
                  height: 90,
                  child: CircularProgressIndicator(
                    value: progress,
                    strokeWidth: 3.0,
                    color: CamColors.amber,
                    backgroundColor: Colors.transparent,
                  ),
                ),
              // Brushed-metal outer knurled ring
              Container(
                width: 78,
                height: 78,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const SweepGradient(
                    startAngle: 0.35,
                    colors: <Color>[
                      Color(0xFF5A616D),
                      Color(0xFFC9CED7),
                      Color(0xFF6B727E),
                      Color(0xFF3B414B),
                      Color(0xFFA5ACB8),
                      Color(0xFF565D69),
                      Color(0xFFD6DAE1),
                      Color(0xFF5B626E),
                      Color(0xFF343A44),
                      Color(0xFF5A616D),
                    ],
                  ),
                  boxShadow: const <BoxShadow>[
                    BoxShadow(
                      color: Color(0xA6000000),
                      blurRadius: 18,
                      offset: Offset(0, 8),
                    ),
                  ],
                  border: Border.all(
                    color: widget.delaySec > 0
                        ? CamColors.amber.withValues(alpha: 0.7)
                        : const Color(0x2BFFFFFF),
                    width: 1.4,
                  ),
                ),
                padding: const EdgeInsets.all(5.5),
                child: Container(
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFF0C0E12),
                  ),
                  padding: const EdgeInsets.all(2.5),
                  child: AnimatedScale(
                    scale: _pressed ? 0.92 : 1.0,
                    duration: const Duration(milliseconds: 80),
                    curve: Curves.easeOut,
                    child: Container(
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          center: Alignment(0.0, 0.35),
                          radius: 0.95,
                          colors: <Color>[
                            Color(0xFFFDFEFE),
                            Color(0xFFD3D7DE),
                            Color(0xFFAEB4BE),
                          ],
                        ),
                      ),
                      alignment: Alignment.center,
                      child: widget.countdownRemaining > 0
                          ? const Icon(
                              Icons.close_rounded,
                              color: Color(0xFF17191E),
                              size: 26,
                            )
                          : widget.delaySec > 0
                              ? Text(
                                  '${widget.delaySec}s',
                                  style: const TextStyle(
                                    color: Color(0xFF17191E),
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    fontFamily: 'monospace',
                                  ),
                                )
                              : null,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sliding-thumb segmented control matching `.seg` from the Claude prototype.
class CamSegmentedControl<T> extends StatelessWidget {
  const CamSegmentedControl({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
  });

  final List<({T value, String prefix, String badge})> items;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final int idx = items.indexWhere((e) => e.value == selected).clamp(0, items.length - 1);

    return Container(
      height: 50,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: CamColors.recessed,
        borderRadius: CamRadius.md,
        border: Border.all(color: const Color(0x0EFFFFFF)),
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double slotW = constraints.maxWidth / items.length;
          return Stack(
            children: <Widget>[
              AnimatedPositioned(
                duration: CamMotion.base,
                curve: CamMotion.easeOut,
                left: idx * slotW,
                top: 0,
                bottom: 0,
                width: slotW,
                child: Container(
                  decoration: BoxDecoration(
                    color: CamColors.surface3,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: CamColors.edgeStroke),
                    boxShadow: const <BoxShadow>[
                      BoxShadow(
                        color: Color(0x66000000),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: items.map((item) {
                  final bool isSel = item.value == selected;
                  return Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onChanged(item.value),
                      child: Center(
                        child: RichText(
                          text: TextSpan(
                            style: CamText.label.copyWith(
                              color: isSel ? CamColors.amber : CamColors.text2,
                            ),
                            children: <InlineSpan>[
                              TextSpan(text: '${item.prefix} '),
                              TextSpan(
                                text: item.badge,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: CamText.tabular,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Consistent sheet header grabber + title row for bottom sheets.
class CamSheetHandle extends StatelessWidget {
  const CamSheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 24,
      alignment: Alignment.center,
      child: Container(
        width: 38,
        height: 4,
        decoration: BoxDecoration(
          color: const Color(0xFF3B414D),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}
