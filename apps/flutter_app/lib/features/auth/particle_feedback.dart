import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A brief, non-blocking success burst for a small number of completed actions.
void showParticleFeedback(BuildContext context) {
  if (!context.mounted || MediaQuery.disableAnimationsOf(context)) return;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => Positioned.fill(
      child: IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: 1),
          duration: const Duration(milliseconds: 520),
          curve: Curves.easeOutCubic,
          onEnd: entry.remove,
          builder: (context, progress, _) => CustomPaint(
            painter: _ParticleBurstPainter(progress),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
}

class _ParticleBurstPainter extends CustomPainter {
  const _ParticleBurstPainter(this.progress);
  final double progress;

  static const _colors = <Color>[
    Color(0xFF78DEAF),
    Color(0xFF66DFE8),
    Color(0xFFA995FF),
    Color(0xFFB6F5D6),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final paint = Paint()..style = PaintingStyle.fill;
    const count = 18;
    final distance = 76 * progress;
    for (var i = 0; i < count; i++) {
      final angle = (math.pi * 2 * i / count) - math.pi / 2;
      final offset = Offset(
        math.cos(angle) * distance,
        math.sin(angle) * distance,
      );
      paint.color = _colors[i % _colors.length].withValues(
        alpha: (1 - progress).clamp(0.0, 1.0),
      );
      final radius = 3.2 * (1 - progress * 0.72);
      canvas.drawCircle(center + offset, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ParticleBurstPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
