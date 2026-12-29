import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../models/protocol_message.dart';

/// Renders synchronized composition guides, pinned OEM shutter crosshair,
/// remote touch ripple, and pocket-hide countdown over the Viewer's mirrored screen.
class CompositionOverlay extends StatelessWidget {
  const CompositionOverlay({
    super.key,
    required this.showGrid,
    required this.strokes,
    this.tapFeedbackPoint,
    this.pinnedShutterPoint,
    this.showPinnedShutterMarker = false,
    this.countdownRemaining = 0,
  });

  final bool showGrid;
  final List<OverlayStroke> strokes;
  final Offset? tapFeedbackPoint;
  final Offset? pinnedShutterPoint;
  final bool showPinnedShutterMarker;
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
              strokes: strokes,
              tapFeedbackPoint: tapFeedbackPoint,
              pinnedShutterPoint:
                  showPinnedShutterMarker ? pinnedShutterPoint : null,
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
    required this.strokes,
    required this.tapFeedbackPoint,
    required this.pinnedShutterPoint,
  });

  final bool showGrid;
  final List<OverlayStroke> strokes;
  final Offset? tapFeedbackPoint;
  final Offset? pinnedShutterPoint;

  @override
  void paint(Canvas canvas, Size size) {
    if (showGrid) {
      _paintRuleOfThirds(canvas, size);
    }
    for (final OverlayStroke stroke in strokes) {
      _paintStroke(canvas, size, stroke);
    }
    if (pinnedShutterPoint != null) {
      _paintPinnedShutterCrosshair(canvas, size, pinnedShutterPoint!);
    }
    if (tapFeedbackPoint != null) {
      _paintTapRipple(canvas, size, tapFeedbackPoint!);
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

  void _paintPinnedShutterCrosshair(Canvas canvas, Size size, Offset normPt) {
    final Offset c = Offset(normPt.dx * size.width, normPt.dy * size.height);
    final Paint ringPaint = Paint()
      ..color = const Color(0xFFFFD60A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;

    canvas.drawCircle(c, 22, ringPaint);
    canvas.drawLine(Offset(c.dx - 28, c.dy), Offset(c.dx - 14, c.dy), ringPaint);
    canvas.drawLine(Offset(c.dx + 14, c.dy), Offset(c.dx + 28, c.dy), ringPaint);
    canvas.drawLine(Offset(c.dx, c.dy - 28), Offset(c.dx, c.dy - 14), ringPaint);
    canvas.drawLine(Offset(c.dx, c.dy + 14), Offset(c.dx, c.dy + 28), ringPaint);

    final TextPainter tp = TextPainter(
      text: const TextSpan(
        text: ' 快门点 ',
        style: TextStyle(
          color: Colors.black,
          backgroundColor: Color(0xFFFFD60A),
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(c.dx - tp.width / 2, c.dy - 42));
  }

  void _paintTapRipple(Canvas canvas, Size size, Offset normPt) {
    final Offset center = Offset(
      normPt.dx * size.width,
      normPt.dy * size.height,
    );
    final Paint outer = Paint()
      ..color = const Color(0xFFFFD60A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    final Paint inner = Paint()
      ..color = const Color(0xFFFFD60A).withValues(alpha: 0.25)
      ..style = PaintingStyle.fill;

    canvas.drawCircle(center, 22, outer);
    canvas.drawCircle(center, 9, inner);
  }

  @override
  bool shouldRepaint(covariant _CompositionPainter oldDelegate) {
    return oldDelegate.showGrid != showGrid ||
        oldDelegate.strokes != strokes ||
        oldDelegate.tapFeedbackPoint != tapFeedbackPoint ||
        oldDelegate.pinnedShutterPoint != pinnedShutterPoint;
  }
}
