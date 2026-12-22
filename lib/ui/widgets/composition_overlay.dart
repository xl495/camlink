import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../models/protocol_message.dart';

/// Renders synchronized photography composition aids over both the Host and
/// Viewer viewfinders:
/// - Rule-of-thirds composition grid
/// - Dual-axis electronic spirit level (turns green when level within ±1.5°)
/// - Normalized `[0..1] x [0..1]` pose target boxes & freehand guide arrows
/// - Animated tap-to-focus reticle
class CompositionOverlay extends StatelessWidget {
  const CompositionOverlay({
    super.key,
    required this.showGrid,
    required this.showSpiritLevel,
    required this.strokes,
    required this.rollDeg,
    this.focusPoint,
    this.countdownRemaining = 0,
  });

  final bool showGrid;
  final bool showSpiritLevel;
  final List<OverlayStroke> strokes;
  final double rollDeg;
  final Offset? focusPoint;
  final int countdownRemaining;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          CustomPaint(
            painter: _CompositionPainter(
              showGrid: showGrid,
              showSpiritLevel: showSpiritLevel,
              strokes: strokes,
              rollDeg: rollDeg,
              focusPoint: focusPoint,
            ),
          ),
          if (countdownRemaining > 0)
            Container(
              color: Colors.black26,
              alignment: Alignment.center,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '$countdownRemaining',
                    style: const TextStyle(
                      color: Color(0xFFFFD60A),
                      fontSize: 96,
                      fontWeight: FontWeight.w800,
                      shadows: <Shadow>[
                        Shadow(
                          color: Colors.black87,
                          blurRadius: 20,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      '可自然收起副机防穿帮',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _CompositionPainter extends CustomPainter {
  _CompositionPainter({
    required this.showGrid,
    required this.showSpiritLevel,
    required this.strokes,
    required this.rollDeg,
    required this.focusPoint,
  });

  final bool showGrid;
  final bool showSpiritLevel;
  final List<OverlayStroke> strokes;
  final double rollDeg;
  final Offset? focusPoint;

  @override
  void paint(Canvas canvas, Size size) {
    if (showGrid) {
      _paintRuleOfThirds(canvas, size);
    }
    if (showSpiritLevel) {
      _paintSpiritLevel(canvas, size);
    }
    for (final OverlayStroke stroke in strokes) {
      _paintStroke(canvas, size, stroke);
    }
    if (focusPoint != null) {
      _paintFocusReticle(canvas, size, focusPoint!);
    }
  }

  void _paintRuleOfThirds(Canvas canvas, Size size) {
    final Paint gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.28)
      ..strokeWidth = 0.9;

    final double w3 = size.width / 3.0;
    final double h3 = size.height / 3.0;

    canvas.drawLine(Offset(w3, 0), Offset(w3, size.height), gridPaint);
    canvas.drawLine(Offset(w3 * 2, 0), Offset(w3 * 2, size.height), gridPaint);
    canvas.drawLine(Offset(0, h3), Offset(size.width, h3), gridPaint);
    canvas.drawLine(Offset(0, h3 * 2), Offset(size.width, h3 * 2), gridPaint);
  }

  void _paintSpiritLevel(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    // Deviation from nearest cardinal 0° / ±90° orientation.
    final double nearestCardinal = (rollDeg / 90.0).round() * 90.0;
    final double tiltDeg = rollDeg - nearestCardinal;
    final bool isLevel = tiltDeg.abs() <= 1.6;

    final Color levelColor = isLevel
        ? const Color(0xFF30D158)
        : Colors.white.withValues(alpha: 0.55);

    final Paint tickPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    // Stationary outer reference ticks
    canvas.drawLine(
      Offset(center.dx - 58, center.dy),
      Offset(center.dx - 42, center.dy),
      tickPaint,
    );
    canvas.drawLine(
      Offset(center.dx + 42, center.dy),
      Offset(center.dx + 58, center.dy),
      tickPaint,
    );

    // Tilting horizon bar
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-tiltDeg * math.pi / 180.0);
    final Paint barPaint = Paint()
      ..color = levelColor
      ..strokeWidth = isLevel ? 2.4 : 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(-36, 0), const Offset(36, 0), barPaint);
    canvas.restore();
  }

  void _paintStroke(Canvas canvas, Size size, OverlayStroke stroke) {
    if (stroke.points.isEmpty) {
      return;
    }
    final Color strokeColor = Color(stroke.colorValue);
    final Paint paint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (stroke.isRectBox && stroke.points.length >= 2) {
      final Offset p1 = Offset(
        stroke.points.first.dx * size.width,
        stroke.points.first.dy * size.height,
      );
      final Offset p2 = Offset(
        stroke.points.last.dx * size.width,
        stroke.points.last.dy * size.height,
      );
      final Rect rect = Rect.fromPoints(p1, p2);

      // Subtle shaded target fill
      final Paint fillPaint = Paint()
        ..color = strokeColor.withValues(alpha: 0.12)
        ..style = PaintingStyle.fill;
      final RRect rrect =
          RRect.fromRectAndRadius(rect, const Radius.circular(10));
      canvas.drawRRect(rrect, fillPaint);
      canvas.drawRRect(rrect, paint);

      if (stroke.label != null && rect.width > 54 && rect.height > 28) {
        final TextPainter tp = TextPainter(
          text: TextSpan(
            text: ' ${stroke.label!} ',
            style: TextStyle(
              color: Colors.black,
              backgroundColor: strokeColor,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(rect.left + 6, rect.top + 6));
      }
      return;
    }

    final Path path = Path();
    final Offset start = Offset(
      stroke.points.first.dx * size.width,
      stroke.points.first.dy * size.height,
    );
    path.moveTo(start.dx, start.dy);
    for (int i = 1; i < stroke.points.length; i++) {
      path.lineTo(
        stroke.points[i].dx * size.width,
        stroke.points[i].dy * size.height,
      );
    }
    canvas.drawPath(path, paint);

    // Draw arrowhead at the tip of freehand strokes to indicate direction!
    if (stroke.points.length >= 3) {
      final Offset tip = Offset(
        stroke.points.last.dx * size.width,
        stroke.points.last.dy * size.height,
      );
      final int anchorIdx = math.max(0, stroke.points.length - 4);
      final Offset prev = Offset(
        stroke.points[anchorIdx].dx * size.width,
        stroke.points[anchorIdx].dy * size.height,
      );
      if ((tip - prev).distance > 8) {
        final double angle = math.atan2(tip.dy - prev.dy, tip.dx - prev.dx);
        const double headLen = 13.0;
        const double headAngle = 0.55;
        final Path headPath = Path()
          ..moveTo(
            tip.dx - headLen * math.cos(angle - headAngle),
            tip.dy - headLen * math.sin(angle - headAngle),
          )
          ..lineTo(tip.dx, tip.dy)
          ..lineTo(
            tip.dx - headLen * math.cos(angle + headAngle),
            tip.dy - headLen * math.sin(angle + headAngle),
          );
        canvas.drawPath(headPath, paint);
      }
    }
  }

  void _paintFocusReticle(Canvas canvas, Size size, Offset normPt) {
    final Offset center = Offset(
      normPt.dx * size.width,
      normPt.dy * size.height,
    );
    const double boxHalf = 28.0;
    final Rect rect = Rect.fromCenter(
      center: center,
      width: boxHalf * 2,
      height: boxHalf * 2,
    );

    final Paint reticlePaint = Paint()
      ..color = const Color(0xFFFFD60A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;

    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(6)),
      reticlePaint,
    );

    // Inner focus cross ticks
    canvas.drawLine(
      Offset(center.dx, rect.top),
      Offset(center.dx, rect.top + 7),
      reticlePaint,
    );
    canvas.drawLine(
      Offset(center.dx, rect.bottom - 7),
      Offset(center.dx, rect.bottom),
      reticlePaint,
    );
    canvas.drawLine(
      Offset(rect.left, center.dy),
      Offset(rect.left + 7, center.dy),
      reticlePaint,
    );
    canvas.drawLine(
      Offset(rect.right - 7, center.dy),
      Offset(rect.right, center.dy),
      reticlePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CompositionPainter oldDelegate) {
    return oldDelegate.showGrid != showGrid ||
        oldDelegate.showSpiritLevel != showSpiritLevel ||
        oldDelegate.strokes != strokes ||
        (oldDelegate.rollDeg - rollDeg).abs() > 0.15 ||
        oldDelegate.focusPoint != focusPoint;
  }
}
