import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';

class ShortsPlaybackCard extends StatelessWidget {
  final double currentSpeed;
  final bool currentAutoAdvance;
  final List<double> allSpeeds;
  final String Function(double) formatSpeed;
  final ValueChanged<double> onSelectSpeed;
  final ValueChanged<bool> onToggleAutoAdvance;

  const ShortsPlaybackCard({
    super.key,
    required this.currentSpeed,
    required this.currentAutoAdvance,
    required this.allSpeeds,
    required this.formatSpeed,
    required this.onSelectSpeed,
    required this.onToggleAutoAdvance,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = AppColors.inputSurface(isDark);
    final elevatedColor = AppColors.cardSurface(isDark);
    final hairlineColor = AppColors.hairline(isDark);
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight;
    final textMuted = isDark ? AppColors.textMutedDark : AppColors.textMutedLight;
    final primaryTint = AppColors.accentSurface(isDark);
    final iconColor = AppColors.accent(isDark);

    return Material(
      color: elevatedColor,
      borderRadius: BorderRadius.circular(AppTheme.radiusCard),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.speed_rounded, size: 18, color: iconColor),
                    const SizedBox(width: 8),
                    Text(
                      'Ijro tezligi',
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: primaryTint,
                        borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                      ),
                      child: Text(
                        formatSpeed(currentSpeed),
                        style: TextStyle(
                          color: iconColor,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: surfaceColor,
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  ),
                  child: Row(
                    children: allSpeeds.map((speed) {
                      final selected = currentSpeed == speed;
                      return Expanded(
                        child: GestureDetector(
                          onTap: () => onSelectSpeed(speed),
                          child: AnimatedContainer(
                            duration: reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            decoration: BoxDecoration(
                              color: selected
                                  ? (isDark
                                      ? AppColors.primary
                                      : AppColors.primaryActive)
                                  : Colors.transparent,
                              borderRadius:
                                  BorderRadius.circular(AppTheme.radiusSm),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              formatSpeed(speed),
                              style: TextStyle(
                                color: selected ? Colors.white : textSecondary,
                                fontSize: 12.5,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
          Divider(
            height: AppSizes.borderHairline,
            thickness: AppSizes.borderHairline,
            color: hairlineColor,
          ),
          InkWell(
            onTap: () => onToggleAutoAdvance(!currentAutoAdvance),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: primaryTint,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.playlist_play_rounded,
                      size: 20,
                      color: iconColor,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Avto-keyingi video',
                          style: TextStyle(
                            color: textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          'Video tugaganda keyingisiga o\'tish',
                          style: TextStyle(color: textMuted, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  Switch.adaptive(
                    value: currentAutoAdvance,
                    activeTrackColor: AppColors.primary,
                    onChanged: onToggleAutoAdvance,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
