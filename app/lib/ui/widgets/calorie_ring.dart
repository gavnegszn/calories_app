import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../l10n/app_strings.dart';
import '../theme/sahni_theme.dart';

class CalorieRing extends StatelessWidget {
  final double consumed;
  final double goal;
  final AppStrings strings;

  const CalorieRing({
    super.key,
    required this.consumed,
    required this.goal,
    required this.strings,
  });

  @override
  Widget build(BuildContext context) {
    final p = SahniPalette.of(context);
    final progress = goal > 0 ? (consumed / goal).clamp(0.0, 1.0) : 0.0;
    final remaining = math.max(0.0, goal - consumed);
    final pctInt = goal > 0 ? ((consumed / goal) * 100).round().clamp(0, 999) : 0;

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: progress),
      duration: const Duration(milliseconds: 700),
      curve: Curves.easeOutCubic,
      builder: (context, animVal, _) {
        return SizedBox(
          width: 192,
          height: 192,
          child: CustomPaint(
            painter: _RingPainter(progress: animVal, palette: p),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: p.accentCyan.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '$pctInt%',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: p.accentCyan,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    consumed.round().toString(),
                    style: TextStyle(
                      fontSize: 38,
                      fontWeight: FontWeight.w900,
                      color: p.textPrimary,
                      height: 1.0,
                      letterSpacing: -1.0,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    strings.goalOf(goal.round()),
                    style: TextStyle(
                      fontSize: 11,
                      color: p.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: p.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${strings.remaining}: ${remaining.round()}',
                      style: TextStyle(
                        fontSize: 11,
                        color: p.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RingPainter extends CustomPainter {
  final double progress;
  final SahniPalette palette;

  _RingPainter({required this.progress, required this.palette});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = (size.width / 2) - 4;
    final radius = (size.width / 2) - 16;
    const strokeWidth = 14.0;

    // Subtle 2027 precision dial ticks around outer perimeter
    final tickPaint = Paint()
      ..color = palette.border.withValues(alpha: 0.55)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < 36; i++) {
      final angle = (i * 10) * math.pi / 180.0;
      final isMajor = i % 3 == 0;
      final inner = outerRadius - (isMajor ? 5.0 : 2.5);
      final p1 = Offset(center.dx + inner * math.cos(angle), center.dy + inner * math.sin(angle));
      final p2 = Offset(center.dx + outerRadius * math.cos(angle), center.dy + outerRadius * math.sin(angle));
      canvas.drawLine(p1, p2, tickPaint);
    }

    // Track ring
    final trackPaint = Paint()
      ..color = palette.surfaceElevated
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress <= 0) return;

    final rect = Rect.fromCircle(center: center, radius: radius);
    final gradient = SweepGradient(
      startAngle: -math.pi / 2,
      endAngle: 1.5 * math.pi,
      colors: [
        palette.primary,
        palette.accentCyan,
        palette.primary,
      ],
    );

    if (palette.isDark) {
      final glowPaint = Paint()
        ..shader = gradient.createShader(rect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth + 7
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9);
      canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * progress, false, glowPaint);
    }

    final arcPaint = Paint()
      ..shader = gradient.createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * progress, false, arcPaint);
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.palette.isDark != palette.isDark;
}
