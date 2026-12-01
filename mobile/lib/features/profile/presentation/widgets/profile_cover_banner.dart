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
    final useLightInk = hasCustomCover || isDark;
    final primaryTextColor =
        useLightInk ? Colors.white : AppColors.textPrimaryLight;
    final secondaryTextColor = useLightInk
        ? Colors.white.withAlpha(165)
        : AppColors.textSecondaryLight;
    final eyebrowColor =
        useLightInk ? Colors.white.withAlpha(140) : AppColors.accent(false);
    final accentColor = AppColors.accent(isDark);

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
                        Color(0xFF0E2524),
                        Color(0xFF0A1618),
                        AppColors.backgroundDark,
                      ]
                    : const [
                        Color(0xFFE2F5F0),
                        Color(0xFFF3FAF8),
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
                  Colors.black.withAlpha(110),
                  Colors.black.withAlpha(185),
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

        if (!hasCustomCover)
          Positioned(
            right: 26,
            bottom: 30,
            child: Transform.rotate(
              angle: -0.18,
              child: Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: AppColors.accentSurface(isDark)
                      .withValues(alpha: isDark ? 0.85 : 0.92),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Center(
                  child: Text(
                    '</>',
                    style: TextStyle(
                      color: accentColor,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ),
            ),
          ),

        Positioned(
          left: 22,
          right: 112,
          bottom: 56,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'GETERS',
                style: TextStyle(
                  color: eyebrowColor,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2.6,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: primaryTextColor,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: secondaryTextColor,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                width: 24,
                height: 2.5,
                decoration: BoxDecoration(
                  color: accentColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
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
        center: const Alignment(0.55, -0.15),
        radius: 0.95,
        colors: [
          AppColors.primary.withAlpha(isDark ? 80 : 42),
          AppColors.primaryLight.withAlpha(isDark ? 36 : 20),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), glowPaint);

    _drawWave(
      canvas,
      size,
      yStart: size.height * 0.92,
      yMid: size.height * 0.62,
      yEnd: size.height * 0.45,
      color: (isDark ? AppColors.primaryLight : AppColors.primaryActive)
          .withAlpha(isDark ? 120 : 65),
      strokeWidth: 2.0,
      blur: 5,
    );
    _drawWave(
      canvas,
      size,
      yStart: size.height * 0.96,
      yMid: size.height * 0.78,
      yEnd: size.height * 0.25,
      color: (isDark ? AppColors.primary : AppColors.primary)
          .withAlpha(isDark ? 95 : 48),
      strokeWidth: 1.4,
      blur: 3,
    );

    final dotPaint = Paint()
      ..color = (isDark ? AppColors.primaryLight : AppColors.primaryActive)
          .withAlpha(isDark ? 110 : 60);
    for (var i = 0; i < 12; i++) {
      final dx = size.width * (0.28 + ((i * 37) % 70) / 100);
      final dy = size.height * (0.2 + ((i * 53) % 72) / 100);
      final r = 0.8 + (math.sin(i.toDouble()).abs() * 1.4);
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
    required double blur,
  }) {
    final path = Path()
      ..moveTo(0, yStart)
      ..cubicTo(
        size.width * 0.35,
        yMid + 26,
        size.width * 0.68,
        yMid - 34,
        size.width,
        yEnd,
      );

    final glow = Paint()
      ..color = color.withAlpha(75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth * 2.8
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
    canvas.drawPath(path, glow);

    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawPath(path, line);
  }

  @override
  bool shouldRepaint(_TechWavePainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}
