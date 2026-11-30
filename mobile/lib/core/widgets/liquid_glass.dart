import 'package:flutter/services.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';
import '../theme/app_colors.dart';

/// Reusable crisp Slate/glass surface container and popup menu.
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

    final resolvedBg = tintColor ??
        (isDark ? AppColors.surfaceDarkElevated : AppColors.surfaceLightElevated);
    final resolvedBorder = borderColor ??
        (tintColor != null
            ? tintColor!
            : (isDark ? AppColors.borderDark : AppColors.borderLight));

    if (onTap == null) {
      return Container(
        width: width,
        height: height,
        margin: margin,
        padding: padding ?? EdgeInsets.zero,
        decoration: BoxDecoration(
          color: resolvedBg,
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(color: resolvedBorder, width: 1),
        ),
        child: child,
      );
    }

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(borderRadius),
      side: BorderSide(color: resolvedBorder, width: 1),
    );

    final isDanger = tintColor == AppColors.danger ||
        tintColor == AppColors.dangerSurface ||
        borderColor == AppColors.danger;

    Widget interactive = Material(
      color: resolvedBg,
      shape: shape,
      clipBehavior: Clip.none,
      child: InkWell(
        onTap: onTap,
        customBorder: shape,
        splashColor: (isDanger ? AppColors.danger : AppColors.primary).withAlpha(56),
        highlightColor: isDanger
            ? AppColors.danger.withAlpha(32)
            : (tintColor != null
                ? AppColors.primaryHover.withAlpha(64)
                : (isDark
                    ? AppColors.primarySurfaceDark
                    : AppColors.primarySurface)),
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

/// Dropdown trigger + iOS 27-style Liquid Glass overlay menu with smooth
/// refraction/blur fade-in, edge clamping, and touch glow.
class LiquidGlassDropdown<T> extends StatelessWidget {
  final T? selectedValue;
  final List<LiquidGlassMenuOption<T>> options;
  final ValueChanged<T> onSelected;
  final Widget child;

  const LiquidGlassDropdown({
    super.key,
    this.selectedValue,
    required this.options,
    required this.onSelected,
    required this.child,
  });

  static const double _menuWidth = 220.0;

  static const List<BoxShadow> _lightShadows = [
    BoxShadow(
      color: Color(0x1E000000),
      blurRadius: 26,
      offset: Offset(0, 10),
    ),
  ];

  static const List<BoxShadow> _darkShadows = [
    BoxShadow(
      color: Color(0x5A000000),
      blurRadius: 30,
      offset: Offset(0, 12),
    ),
  ];

  Future<void> _openMenu(BuildContext context) async {
    HapticFeedback.selectionClick();
    final RenderBox button = context.findRenderObject() as RenderBox;
    final RenderBox overlay =
        Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
    final Offset position = button.localToGlobal(Offset.zero, ancestor: overlay);
    final Size size = button.size;
    final screenSize = overlay.size;
    final viewPadding = MediaQuery.viewPaddingOf(context);

    final estimatedHeight =
        (options.length * 44.0 + 16.0).clamp(80.0, screenSize.height * 0.65);

    // Align right edge when triggered near the right side of the screen (e.g. post overflow menu).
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
      barrierColor: Colors.black.withValues(alpha: 0.18),
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (ctx, animation, _) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final brightness = isDark ? Brightness.dark : Brightness.light;
        final dividerColor = isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06);
        final selectedFill =
            AppColors.primary.withValues(alpha: isDark ? 0.16 : 0.12);
        final glowColor = isDark
            ? AppColors.primary.withValues(alpha: 0.20)
            : Colors.white.withValues(alpha: 0.48);

        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              child: AnimatedBuilder(
                animation: animation,
                builder: (context, menuChild) {
                  final t = animation.value;
                  final visibility = Curves.easeOutCubic.transform(t);
                  final scaleCurve = animation.status == AnimationStatus.reverse
                      ? Curves.easeInCubic
                      : Curves.easeOutBack;
                  final scale = 0.86 + 0.14 * scaleCurve.transform(t);
                  final dy = -8.0 * (1.0 - Curves.easeOutCubic.transform(t));

                  return Transform.translate(
                    offset: Offset(0, dy),
                    child: Transform.scale(
                      scale: scale,
                      alignment:
                          isRightHalf ? Alignment.topRight : Alignment.topLeft,
                      child: LiquidGlassLayer(
                        settings: LiquidGlassSettings.ios27Regular(
                          brightness: brightness,
                          tintAmount: isDark ? 0.34 : 0.24,
                        ),
                        defaultAppearance: LiquidGlassAppearance.ios27Regular(
                          brightness: brightness,
                        ),
                        child: LiquidGlassVisibility(
                          visibility: visibility,
                          child: LiquidStretch(
                            interactionScale: 1.015,
                            stretch: 0.18,
                            resistance: 0.16,
                            child: LiquidGlass(
                              shape: const LiquidRoundedSuperellipse(
                                borderRadius: 22,
                              ),
                              shadows: isDark ? _darkShadows : _lightShadows,
                              child: GlassGlowLayer(
                                child: GlassGlow(
                                  glowColor: glowColor,
                                  glowRadius: 0.95,
                                  child: menuChild!,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
                child: Material(
                  type: MaterialType.transparency,
                  child: SizedBox(
                    width: _menuWidth,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: screenSize.height * 0.65,
                      ),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 0; i < options.length; i++) ...[
                              if (i > 0)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                  child: Divider(
                                    height: 1,
                                    thickness: 0.6,
                                    color: dividerColor,
                                  ),
                                ),
                              Builder(
                                builder: (context) {
                                  final opt = options[i];
                                  final isSelected = selectedValue != null &&
                                      opt.value == selectedValue;
                                  final itemColor = opt.color ??
                                      (isSelected
                                          ? (isDark
                                              ? AppColors.primary
                                              : AppColors.primaryActive)
                                          : (isDark
                                              ? AppColors.textPrimaryDark
                                              : AppColors.textPrimaryLight));

                                  return Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(14),
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        Navigator.of(ctx).pop(opt.value);
                                      },
                                      child: Container(
                                        decoration: isSelected
                                            ? BoxDecoration(
                                                color: selectedFill,
                                                borderRadius:
                                                    BorderRadius.circular(14),
                                              )
                                            : null,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 9,
                                        ),
                                        child: Row(
                                          children: [
                                            if (opt.icon != null) ...[
                                              Icon(
                                                opt.icon,
                                                size: 17,
                                                color: itemColor,
                                              ),
                                              const SizedBox(width: 10),
                                            ],
                                            Expanded(
                                              child: Text(
                                                opt.label,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: isSelected
                                                      ? FontWeight.w700
                                                      : FontWeight.w500,
                                                  color: itemColor,
                                                ),
                                              ),
                                            ),
                                            if (isSelected)
                                              Icon(
                                                Icons.check_rounded,
                                                size: 16,
                                                color: isDark
                                                    ? AppColors.primary
                                                    : AppColors.primaryActive,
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
