import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../models/tag_item.dart';

class SelectedTagChip extends StatelessWidget {
  final TagItem tag;
  final bool isDark;
  final VoidCallback onRemove;

  const SelectedTagChip({
    super.key,
    required this.tag,
    required this.isDark,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.only(left: 11, right: 6, top: 6, bottom: 6),
      decoration: BoxDecoration(
        color: isDark ? AppColors.textPrimaryDark : AppColors.slateAccent,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '#${tag.name}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: isDark ? AppColors.surfaceDark : Colors.white,
            ),
          ),
          const SizedBox(width: 2),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onRemove,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                Icons.close_rounded,
                size: 16,
                color: isDark ? AppColors.surfaceDark : Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SuggestionTagChip extends StatelessWidget {
  final TagItem tag;
  final bool isSelected;
  final bool disabled;
  final bool isDark;
  final VoidCallback onTap;

  const SuggestionTagChip({
    super.key,
    required this.tag,
    required this.isSelected,
    required this.disabled,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accent(isDark);
    final bg = isSelected
        ? AppColors.accentSurface(isDark)
        : AppColors.inputSurface(isDark);
    final labelColor = isSelected
        ? accent
        : (isDark ? AppColors.textSecondaryDark : AppColors.textPrimaryLight);
    final countColor = isSelected
        ? accent.withValues(alpha: 0.85)
        : (isDark ? AppColors.textMutedDark : AppColors.textMutedLight);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: disabled ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: disabled ? bg.withValues(alpha: 0.5) : bg,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '#${tag.name}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: disabled ? labelColor.withValues(alpha: 0.5) : labelColor,
              ),
            ),
            if (tag.usageCount > 0) ...[
              const SizedBox(width: 6),
              Text(
                _compactUsage(tag.usageCount),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: disabled ? countColor.withValues(alpha: 0.5) : countColor,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _compactUsage(int count) {
    if (count >= 1000) {
      return '${(count / 1000).toStringAsFixed(1)}K';
    }
    return '$count';
  }
}
