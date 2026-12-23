import 'package:flutter/material.dart';

/// Scaled from the Lists, Pickers & Nav full-screen cover (78 x 82).
class ManagementExitIcon extends StatelessWidget {
  const ManagementExitIcon({super.key, this.size = 24});

  final double size;

  static Color colorOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF0091FF)
          : const Color(0xFF0088FF);

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(size * 78 / 82, size),
    painter: _PortraitArrowForwardPainter(colorOf(context)),
  );
}

/// Approximates SF Symbol `rectangle.portrait.and.arrow.forward`.
class _PortraitArrowForwardPainter extends CustomPainter {
  const _PortraitArrowForwardPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.height * 5.2 / 82
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final left = size.width * 0.06;
    final top = size.height * 0.06;
    final right = size.width * 0.64;
    final bottom = size.height * 0.94;
    final r = size.width * 0.12;
    final gapTop = size.height * 0.33;
    final gapBottom = size.height * 0.67;

    final rectPath = Path()
      ..moveTo(right, gapTop)
      ..lineTo(right, top + r)
      ..arcToPoint(
        Offset(right - r, top),
        radius: Radius.circular(r),
        clockwise: false,
      )
      ..lineTo(left + r, top)
      ..arcToPoint(
        Offset(left, top + r),
        radius: Radius.circular(r),
        clockwise: false,
      )
      ..lineTo(left, bottom - r)
      ..arcToPoint(
        Offset(left + r, bottom),
        radius: Radius.circular(r),
        clockwise: false,
      )
      ..lineTo(right - r, bottom)
      ..arcToPoint(
        Offset(right, bottom - r),
        radius: Radius.circular(r),
        clockwise: false,
      )
      ..lineTo(right, gapBottom);
    canvas.drawPath(rectPath, stroke);

    final cy = size.height * 0.50;
    final arrowStart = size.width * 0.36;
    final arrowEnd = size.width * 0.94;
    final head = size.width * 0.16;
    canvas.drawLine(Offset(arrowStart, cy), Offset(arrowEnd, cy), stroke);
    final headPath = Path()
      ..moveTo(arrowEnd - head, cy - head)
      ..lineTo(arrowEnd, cy)
      ..lineTo(arrowEnd - head, cy + head);
    canvas.drawPath(headPath, stroke);
  }

  @override
  bool shouldRepaint(_PortraitArrowForwardPainter oldDelegate) =>
      oldDelegate.color != color;
}
