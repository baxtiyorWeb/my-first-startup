import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../theme/app_colors.dart';

/// Lightweight borderless tonal surface container and minimalist popup menu.
/// Non-interactive containers (`onTap == null`) omit clip/ink layers to minimize
/// render object depth during scrolling.
class LiquidGlassContainer extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final double blurSigma;
  final bool useBackdropBlur;
  final Color? tintColor;
  final Color? borderColor;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final VoidCallback? onTap;

  const LiquidGlassContainer({
    super.key,
    required this.child,
    this.borderRadius = 20,
    this.blurSigma = 20,
    this.useBackdropBlur = false,
    this.tintColor,
    this.borderColor,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final resolvedBg = tintColor ?? AppColors.cardSurface(isDark);

    if (onTap == null) {
      return Container(
        width: width,
        height: height,
        margin: margin,
        padding: padding ?? EdgeInsets.zero,
        decoration: BoxDecoration(
          color: resolvedBg,
          borderRadius: BorderRadius.circular(borderRadius),
          border: borderColor != null
              ? Border.all(color: borderColor!, width: 1)
              : null,
        ),
        child: child,
      );
    }

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(borderRadius),
      side: borderColor != null
          ? BorderSide(color: borderColor!, width: 1)
          : BorderSide.none,
    );

    final isDanger = tintColor == AppColors.danger ||
        tintColor == AppColors.dangerSurface ||
        borderColor == AppColors.danger;

    Widget interactive = Material(
      color: resolvedBg,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        customBorder: shape,
        splashColor:
            (isDanger ? AppColors.danger : AppColors.primary).withAlpha(42),
        highlightColor: isDanger
            ? AppColors.danger.withAlpha(28)
            : (tintColor != null
                ? AppColors.primaryHover.withAlpha(48)
                : AppColors.accentSurface(isDark)),
        child: Padding(
          padding: padding ?? EdgeInsets.zero,
          child: child,
        ),
      ),
    );

    if (width != null || height != null || margin != null) {
      interactive = Container(
        width: width,
        height: height,
        margin: margin,
        child: interactive,
      );
    }
    return interactive;
  }
}

class LiquidGlassMenuOption<T> {
  final T value;
  final String label;
  final IconData? icon;
  final Color? color;

  const LiquidGlassMenuOption({
    required this.value,
    required this.label,
    this.icon,
    this.color,
  });
}

/// Minimalist borderless dropdown menu with smooth scale/fade transition,
/// edge clamping, and ambient elevation.
class LiquidGlassDropdown<T> extends StatelessWidget {
  final T? selectedValue;
  final List<LiquidGlassMenuOption<T>> options;
  final List<LiquidGlassMenuOption<T>> Function()? optionsBuilder;
  final ValueChanged<T> onSelected;
  final Widget child;

  const LiquidGlassDropdown({
    super.key,
    this.selectedValue,
    this.options = const [],
    this.optionsBuilder,
    required this.onSelected,
    required this.child,
  });

  static const double _menuWidth = 224.0;

  static const List<BoxShadow> _lightShadows = [
    BoxShadow(
      color: Color(0x160F172A),
      blurRadius: 24,
      offset: Offset(0, 10),
    ),
  ];

  static const List<BoxShadow> _darkShadows = [
    BoxShadow(
      color: Color(0x48000000),
      blurRadius: 28,
      offset: Offset(0, 12),
    ),
  ];

  Future<void> _openMenu(BuildContext context) async {
    HapticFeedback.selectionClick();
    final resolvedOptions = optionsBuilder?.call() ?? options;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final RenderBox button = context.findRenderObject() as RenderBox;
    final RenderBox overlay =
        Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
    final Offset position = button.localToGlobal(Offset.zero, ancestor: overlay);
    final Size size = button.size;
    final screenSize = overlay.size;
    final viewPadding = MediaQuery.viewPaddingOf(context);

    final estimatedHeight = (resolvedOptions.length * 44.0 + 16.0)
        .clamp(80.0, screenSize.height * 0.65);

    final isRightHalf = position.dx + size.width * 0.5 > screenSize.width * 0.5;
    final rawLeft =
        isRightHalf ? (position.dx + size.width - _menuWidth) : position.dx;
    final maxLeft =
        (screenSize.width - _menuWidth - 12.0).clamp(12.0, screenSize.width);
    final double left = rawLeft.clamp(12.0, maxLeft);

    final minTop = viewPadding.top + 8.0;
    final maxTop =
        (screenSize.height - viewPadding.bottom - estimatedHeight - 12.0)
            .clamp(minTop, screenSize.height);
    final double top = (position.dy + size.height + 6).clamp(minTop, maxTop);

    final result = await showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Menyuni yopish',
      barrierColor: Colors.black.withValues(alpha: 0.16),
      transitionDuration: disableAnimations
          ? Duration.zero
          : const Duration(milliseconds: 210),
      pageBuilder: (ctx, animation, _) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final surfaceColor =
            isDark ? AppColors.surfaceDarkElevated : Colors.white;
        final dividerColor = AppColors.hairline(isDark);
        final selectedFill = AppColors.accentSurface(isDark);
        final accent = AppColors.accent(isDark);

        final menuSurface = Container(
          width: _menuWidth,
          decoration: BoxDecoration(
            color: surfaceColor,
            borderRadius: BorderRadius.circular(18),
            boxShadow: isDark ? _darkShadows : _lightShadows,
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: screenSize.height * 0.65,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < resolvedOptions.length; i++) ...[
                      if (i > 0)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Divider(
                            height: 1,
                            thickness: 0.6,
                            color: dividerColor,
                          ),
                        ),
                      Builder(
                        builder: (context) {
                          final opt = resolvedOptions[i];
                          final isSelected = selectedValue != null &&
                              opt.value == selectedValue;
                          final itemColor = opt.color ??
                              (isSelected
                                  ? accent
                                  : (isDark
                                      ? AppColors.textPrimaryDark
                                      : AppColors.textPrimaryLight));

                          return Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () {
                                HapticFeedback.selectionClick();
                                Navigator.of(ctx).pop(opt.value);
                              },
                              child: Container(
                                decoration: isSelected
                                    ? BoxDecoration(
                                        color: selectedFill,
                                        borderRadius: BorderRadius.circular(12),
                                      )
                                    : null,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                child: Row(
                                  children: [
                                    if (opt.icon != null) ...[
                                      Icon(
                                        opt.icon,
                                        size: 18,
                                        color: itemColor,
                                      ),
                                      const SizedBox(width: 10),
                                    ],
                                    Expanded(
                                      child: Text(
                                        opt.label,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: isSelected
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                          color: itemColor,
                                        ),
                                      ),
                                    ),
                                    if (isSelected)
                                      Icon(
                                        Icons.check_rounded,
                                        size: 17,
                                        color: accent,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );

        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              child: disableAnimations
                  ? menuSurface
                  : FadeTransition(
                      opacity: animation.drive(
                        CurveTween(curve: Curves.easeOutCubic),
                      ),
                      child: AnimatedBuilder(
                        animation: animation,
                        builder: (context, menuChild) {
                          final t = animation.value;
                          final opacity = Curves.easeOutCubic.transform(t);
                          final scaleCurve =
                              animation.status == AnimationStatus.reverse
                                  ? Curves.easeInCubic
                                  : Curves.easeOutCubic;
                          final scale = 0.90 + 0.10 * scaleCurve.transform(t);
                          final dy = -6.0 * (1.0 - opacity);

                          return Transform.translate(
                            offset: Offset(0, dy),
                            child: Transform.scale(
                              scale: scale,
                              alignment: isRightHalf
                                  ? Alignment.topRight
                                  : Alignment.topLeft,
                              child: menuChild,
                            ),
                          );
                        },
                        child: menuSurface,
                      ),
                    ),
            ),
          ],
        );
      },
      transitionBuilder: (_, _, _, child) => child,
    );

    if (result != null) {
      onSelected(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openMenu(context),
      child: child,
    );
  }
}
