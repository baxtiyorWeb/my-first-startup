import 'package:material_ui/material_ui.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/app_typography.dart';

enum ButtonVariant { primary, secondary, outline, danger, ghost }

enum ButtonSize { sm, md, lg }

class AppButton extends StatelessWidget {
  final String text;
  final VoidCallback? onPressed;
  final ButtonVariant variant;
  final ButtonSize size;
  final IconData? icon;
  final bool isLoading;
  final bool isFullWidth;

  const AppButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.variant = ButtonVariant.primary,
    this.size = ButtonSize.md,
    this.icon,
    this.isLoading = false,
    this.isFullWidth = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final isDisabled = onPressed == null && !isLoading;

    final Color bg;
    final Color fg;
    final Color highlight;

    switch (variant) {
      case ButtonVariant.primary:
        bg = isDark ? AppColors.primary : AppColors.primaryActive;
        fg = Colors.white;
        highlight = AppColors.primaryHover;
        break;
      case ButtonVariant.secondary:
        bg = isDark
            ? AppColors.surfaceDarkSubtle
            : AppColors.surfaceLightElevated;
        fg = isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
        highlight = isDark
            ? AppColors.surfaceDarkElevated
            : AppColors.surfaceLightSubtle;
        break;
      case ButtonVariant.outline:
        bg = AppColors.accentSurface(isDark);
        fg = AppColors.accent(isDark);
        highlight = AppColors.primary.withAlpha(32);
        break;
      case ButtonVariant.danger:
        bg = AppColors.dangerSurface;
        fg = Colors.white;
        highlight = AppColors.danger.withAlpha(48);
        break;
      case ButtonVariant.ghost:
        bg = Colors.transparent;
        fg = AppColors.accent(isDark);
        highlight = AppColors.accentSurface(isDark);
        break;
    }

    final double height;
    final EdgeInsets padding;
    final double fontSize;

    switch (size) {
      case ButtonSize.sm:
        height = AppSizes.buttonSm;
        padding = const EdgeInsets.symmetric(horizontal: 14);
        fontSize = 12.5;
        break;
      case ButtonSize.md:
        height = AppSizes.buttonMd;
        padding = const EdgeInsets.symmetric(horizontal: 18);
        fontSize = 14;
        break;
      case ButtonSize.lg:
        height = AppSizes.buttonLg;
        padding = const EdgeInsets.symmetric(horizontal: 22);
        fontSize = 15.5;
        break;
    }

    final content = Row(
      mainAxisSize: isFullWidth ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (isLoading)
          SizedBox(
            width: fontSize + 2,
            height: fontSize + 2,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(fg),
            ),
          )
        else ...[
          if (icon != null) ...[
            Icon(icon, size: fontSize + 4, color: fg),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.button.copyWith(
                color: fg,
                fontSize: fontSize,
              ),
            ),
          ),
        ],
      ],
    );

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppTheme.radiusFull),
    );

    return SizedBox(
      height: height,
      width: isFullWidth ? double.infinity : null,
      child: AnimatedOpacity(
        opacity: isDisabled ? 0.48 : 1.0,
        duration: disableAnimations ? Duration.zero : AppDurations.fast,
        child: Material(
          color: bg,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: isLoading ? null : onPressed,
            customBorder: shape,
            splashColor: AppColors.primary.withAlpha(42),
            highlightColor: highlight,
            child: Padding(
              padding: padding,
              child: Center(child: content),
            ),
          ),
        ),
      ),
    );
  }
}
