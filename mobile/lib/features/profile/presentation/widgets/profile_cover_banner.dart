import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_media_image.dart';

/// Theme-adaptive tech-wave profile cover banner matching the borderless Geters
/// Light and Dark design system.
class ProfileCoverBanner extends StatelessWidget {
  final String displayName;
  final String? coverPhotoUrl;
  final String subtitle;

  const ProfileCoverBanner({
    super.key,
    required this.displayName,
    this.coverPhotoUrl,
    this.subtitle = 'Code • Build • Share • Grow',
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasCustomCover = coverPhotoUrl != null && coverPhotoUrl!.isNotEmpty;

    return Stack(
      fit: StackFit.expand,
      children: [
        if (hasCustomCover)
          AppMediaImage(
            source: coverPhotoUrl!,
            fit: BoxFit.cover,
          )
        else
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isDark
                    ? const [
                        Color(0xFF0E2927),
                        Color(0xFF0B1A1C),
                        AppColors.backgroundDark,
                      ]
                    : const [
                        Color(0xFFDFF4EE),
                        Color(0xFFF0FAF7),
                        AppColors.backgroundLight,
                      ],
              ),
            ),
          ),
        if (hasCustomCover)
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withAlpha(115),
                  Colors.black.withAlpha(45),
                  Colors.black.withAlpha(155),
                ],
              ),
            ),
          )
        else
          RepaintBoundary(
            child: CustomPaint(
              painter: _TechWavePainter(isDark: isDark),
            ),
          ),
      ],
    );
  }
}

class _TechWavePainter extends CustomPainter {
  final bool isDark;

  const _TechWavePainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final glowPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.55, -0.2),
        radius: 0.9,
        colors: [
          AppColors.primary.withAlpha(isDark ? 72 : 38),
          AppColors.primaryLight.withAlpha(isDark ? 30 : 18),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), glowPaint);

    _drawWave(
      canvas,
      size,
      yStart: size.height * 0.90,
      yMid: size.height * 0.60,
      yEnd: size.height * 0.36,
      color: (isDark ? AppColors.primaryLight : AppColors.primaryActive)
          .withAlpha(isDark ? 105 : 54),
      strokeWidth: 1.8,
    );
    _drawWave(
      canvas,
      size,
      yStart: size.height * 0.96,
      yMid: size.height * 0.78,
      yEnd: size.height * 0.20,
      color: AppColors.primary.withAlpha(isDark ? 78 : 40),
      strokeWidth: 1.2,
    );

    final dotPaint = Paint()
      ..color = (isDark ? AppColors.primaryLight : AppColors.primaryActive)
          .withAlpha(isDark ? 95 : 50);
    for (var i = 0; i < 10; i++) {
      final dx = size.width * (0.24 + ((i * 37) % 72) / 100);
      final dy = size.height * (0.22 + ((i * 53) % 68) / 100);
      final r = 0.8 + (math.sin(i.toDouble()).abs() * 1.2);
      canvas.drawCircle(Offset(dx, dy), r, dotPaint);
    }
  }

  void _drawWave(
    Canvas canvas,
    Size size, {
    required double yStart,
    required double yMid,
    required double yEnd,
    required Color color,
    required double strokeWidth,
  }) {
    final path = Path()
      ..moveTo(0, yStart)
      ..cubicTo(
        size.width * 0.34,
        yMid + 24,
        size.width * 0.68,
        yMid - 32,
        size.width,
        yEnd,
      );

    // Layered soft halo stroke instead of MaskFilter.blur to avoid first-frame
    // shader compilation stalls on low-end mobile GPUs.
    final halo = Paint()
      ..color = color.withAlpha(42)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth * 3.2;
    canvas.drawPath(path, halo);

    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth;
    canvas.drawPath(path, line);
  }

  @override
  bool shouldRepaint(_TechWavePainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}
