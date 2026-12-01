import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/theme_controller.dart';
import '../../../core/theme/theme_reveal_scope.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../auth/data/auth_controller.dart';
import '../../bookmarks/presentation/bookmarks_screen.dart';
import '../../cheatsheets/presentation/cheatsheets_screen.dart';
import '../../feed/data/feed_controller.dart';
import '../../feed/models/author.dart';
import '../../settings/presentation/settings_screen.dart';

/// Clean borderless minimalist popover menu opened from the top-right AppBar
/// menu button.
class MainShellMenuPopover extends StatelessWidget {
  final AuthController authController;
  final FeedController feedController;
  final ThemeController themeController;
  final NavigatorState rootNavigator;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onOpenPricing;
  final VoidCallback? onOpenCommunity;
  final ValueChanged<String> onOpenPostDetail;
  final ValueChanged<Author> onOpenAuthorProfile;
  final double menuWidth;
  final double maxHeight;

  const MainShellMenuPopover({
    super.key,
    required this.authController,
    required this.feedController,
    required this.themeController,
    required this.rootNavigator,
    required this.onSelectTab,
    required this.onOpenPricing,
    this.onOpenCommunity,
    required this.onOpenPostDetail,
    required this.onOpenAuthorProfile,
    required this.menuWidth,
    required this.maxHeight,
  });

  static const List<BoxShadow> _lightShadows = [
    BoxShadow(
      color: Color(0x180F172A),
      blurRadius: 28,
      offset: Offset(0, 12),
    ),
  ];

  static const List<BoxShadow> _darkShadows = [
    BoxShadow(
      color: Color(0x52000000),
      blurRadius: 32,
      offset: Offset(0, 14),
    ),
  ];

  static Future<void> show(
    BuildContext anchorContext, {
    required AuthController authController,
    required FeedController feedController,
    required ThemeController themeController,
    required ValueChanged<int> onSelectTab,
    required VoidCallback onOpenPricing,
    VoidCallback? onOpenCommunity,
    required ValueChanged<String> onOpenPostDetail,
    required ValueChanged<Author> onOpenAuthorProfile,
  }) async {
    HapticFeedback.selectionClick();
    final RenderBox button = anchorContext.findRenderObject() as RenderBox;
    final rootNavigator = Navigator.of(anchorContext);
    final RenderBox overlay =
        rootNavigator.overlay!.context.findRenderObject() as RenderBox;
    final Offset buttonOrigin =
        button.localToGlobal(Offset.zero, ancestor: overlay);
    final Rect buttonRect = buttonOrigin & button.size;
    final Size screenSize = overlay.size;
    final EdgeInsets viewPadding = MediaQuery.viewPaddingOf(anchorContext);

    final double menuWidth = 278.0.clamp(220.0, screenSize.width - 24.0);
    final double rawLeft = buttonRect.right - menuWidth;
    final double maxLeft =
        (screenSize.width - menuWidth - 12.0).clamp(12.0, screenSize.width);
    final double left = rawLeft.clamp(12.0, maxLeft);

    final double minTop = viewPadding.top + 8.0;
    final double maxAvailableHeight =
        (screenSize.height - viewPadding.bottom - minTop - 20.0)
            .clamp(220.0, screenSize.height);
    final double top = (buttonRect.bottom + 8.0).clamp(
      minTop,
      (screenSize.height - viewPadding.bottom - 260.0)
          .clamp(minTop, screenSize.height),
    );
    final double maxHeight =
        (screenSize.height - viewPadding.bottom - top - 16.0)
            .clamp(220.0, maxAvailableHeight);

    final double caretCenterX =
        (buttonRect.center.dx - left).clamp(28.0, menuWidth - 28.0);
    final double scaleOriginX =
        ((caretCenterX / menuWidth) * 2.0 - 1.0).clamp(-1.0, 1.0);
    final bool reduceMotion = MediaQuery.disableAnimationsOf(anchorContext);

    await showGeneralDialog<void>(
      context: anchorContext,
      barrierDismissible: true,
      barrierLabel: 'Menyuni yopish',
      barrierColor: Colors.black.withValues(alpha: 0.16),
      transitionDuration: reduceMotion ? Duration.zero : AppDurations.normal,
      pageBuilder: (ctx, animation, _) {
        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              child: AnimatedBuilder(
                animation: animation,
                builder: (context, popoverBody) {
                  if (reduceMotion || animation.status == AnimationStatus.completed) {
                    return ListenableBuilder(
                      listenable: themeController,
                      builder: (innerCtx, _) {
                        final bool isDark =
                            Theme.of(innerCtx).brightness == Brightness.dark;
                        final surfaceBg = isDark
                            ? AppColors.surfaceDarkElevated
                            : Colors.white;

                        return Container(
                          decoration: BoxDecoration(
                            color: surfaceBg,
                            borderRadius: BorderRadius.circular(22),
                            boxShadow: isDark ? _darkShadows : _lightShadows,
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: popoverBody!,
                        );
                      },
                    );
                  }
                  final double t = animation.value;
                  final double opacity = Curves.easeOutCubic.transform(t);
                  final Curve scaleCurve =
                      animation.status == AnimationStatus.reverse
                          ? Curves.easeInCubic
                          : Curves.easeOutCubic;
                  final double scale = 0.90 + 0.10 * scaleCurve.transform(t);
                  final double dy = -8.0 * (1.0 - opacity);

                  return Opacity(
                    opacity: opacity,
                    child: Transform.translate(
                      offset: Offset(0, dy),
                      child: Transform.scale(
                        scale: scale,
                        alignment: Alignment(scaleOriginX, -1.0),
                        child: ListenableBuilder(
                          listenable: themeController,
                          builder: (innerCtx, _) {
                            final bool isDark =
                                Theme.of(innerCtx).brightness == Brightness.dark;
                            final surfaceBg = isDark
                                ? AppColors.surfaceDarkElevated
                                : Colors.white;

                            return Container(
                              decoration: BoxDecoration(
                                color: surfaceBg,
                                borderRadius: BorderRadius.circular(22),
                                boxShadow:
                                    isDark ? _darkShadows : _lightShadows,
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: popoverBody!,
                            );
                          },
                        ),
                      ),
                    ),
                  );
                },
                child: MainShellMenuPopover(
                  authController: authController,
                  feedController: feedController,
                  themeController: themeController,
                  rootNavigator: rootNavigator,
                  onSelectTab: onSelectTab,
                  onOpenPricing: onOpenPricing,
                  onOpenCommunity: onOpenCommunity,
                  onOpenPostDetail: onOpenPostDetail,
                  onOpenAuthorProfile: onOpenAuthorProfile,
                  menuWidth: menuWidth,
                  maxHeight: maxHeight,
                ),
              ),
            ),
          ],
        );
      },
      transitionBuilder: (_, _, _, child) => child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color dividerColor = AppColors.hairline(isDark);
    final Color primaryText =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
    final Color mutedText =
        isDark ? AppColors.textMutedDark : AppColors.textSecondaryLight;
    final Color chevronColor =
        isDark ? AppColors.textMutedDark : AppColors.textMutedLight;
    final Color dangerPillFill = AppColors.danger.withValues(
      alpha: isDark ? 0.16 : 0.10,
    );

    return Material(
      type: MaterialType.transparency,
      child: SizedBox(
        width: menuWidth,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: ListenableBuilder(
            listenable: Listenable.merge([authController, themeController]),
            builder: (ctx, _) {
              final user = authController.currentUser;

              return SingleChildScrollView(
                padding: const EdgeInsets.all(10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Profile Header Row
                    InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.of(ctx).pop();
                        onSelectTab(3);
                      },
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(6, 6, 6, 10),
                        child: Row(
                          children: [
                            AppAvatar(
                              imageUrl: user.avatarUrl,
                              name: user.name,
                              size: 42,
                              isOnline: user.showOnlineStatus,
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    user.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      color: primaryText,
                                      height: 1.2,
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    user.formattedHandle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: mutedText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 19,
                              color: chevronColor,
                            ),
                          ],
                        ),
                      ),
                    ),

                    Divider(
                      height: 1,
                      thickness: AppSizes.borderHairline,
                      color: dividerColor,
                    ),
                    const SizedBox(height: 6),

                    // 2. Core Menu Items
                    _PopoverMenuItem(
                      icon: Icons.bookmark_border_rounded,
                      label: 'Saqlanganlar',
                      textColor: primaryText,
                      chevronColor: chevronColor,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.of(ctx).pop();
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          rootNavigator.push(
                            MaterialPageRoute(
                              builder: (_) => BookmarksScreen(
                                feedController: feedController,
                                authController: authController,
                                onPostTap: onOpenPostDetail,
                                onAuthorTap: onOpenAuthorProfile,
                              ),
                            ),
                          );
                        });
                      },
                    ),
                    if (onOpenCommunity != null)
                      _PopoverMenuItem(
                        icon: Icons.groups_outlined,
                        label: 'Hamjamiyat',
                        textColor: primaryText,
                        chevronColor: chevronColor,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          Navigator.of(ctx).pop();
                          WidgetsBinding.instance.addPostFrameCallback(
                            (_) => onOpenCommunity!(),
                          );
                        },
                      ),
                    _PopoverMenuItem(
                      icon: Icons.code_rounded,
                      label: 'Qo\'llanmalar (Cheat Sheets)',
                      textColor: primaryText,
                      chevronColor: chevronColor,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.of(ctx).pop();
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          rootNavigator.push(
                            MaterialPageRoute(
                              builder: (_) => const CheatSheetsScreen(),
                            ),
                          );
                        });
                      },
                    ),
                    _PopoverMenuItem(
                      icon: Icons.workspace_premium_outlined,
                      label: 'Tariflar (Pro)',
                      textColor: primaryText,
                      chevronColor: chevronColor,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.of(ctx).pop();
                        WidgetsBinding.instance.addPostFrameCallback(
                          (_) => onOpenPricing(),
                        );
                      },
                    ),

                    // 3. ILOVA Section
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                      child: Text(
                        'ILOVA',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7,
                          color: mutedText,
                        ),
                      ),
                    ),
                    _PopoverMenuItem(
                      icon: Icons.settings_outlined,
                      label: 'Sozlamalar',
                      textColor: primaryText,
                      chevronColor: chevronColor,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.of(ctx).pop();
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          rootNavigator.push(
                            MaterialPageRoute(
                              builder: (_) => SettingsScreen(
                                themeController: themeController,
                                authController: authController,
                              ),
                            ),
                          );
                        });
                      },
                    ),
                    Builder(
                      builder: (tileContext) {
                        Offset? lastTapOrigin;
                        return InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTapDown: (details) =>
                              lastTapOrigin = details.globalPosition,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            ThemeRevealScope.toggleLightDark(
                              tileContext,
                              themeController,
                              origin: lastTapOrigin ??
                                  ThemeRevealScope.centerOf(tileContext),
                            );
                            lastTapOrigin = null;
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 9,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isDark
                                      ? Icons.light_mode_outlined
                                      : Icons.dark_mode_outlined,
                                  size: 20,
                                  color: primaryText,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    isDark
                                        ? 'Yorug\' rejimga o\'tish'
                                        : 'Qorong\'i rejimga o\'tish',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                      color: primaryText,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                _PillSwitch(value: isDark, isDark: isDark),
                              ],
                            ),
                          ),
                        );
                      },
                    ),

                    const SizedBox(height: 8),

                    // 4. Logout Danger Pill
                    Material(
                      color: dangerPillFill,
                      borderRadius: BorderRadius.circular(16),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () async {
                          HapticFeedback.selectionClick();
                          final ok = await AppConfirmDialog.show(
                            ctx,
                            title: 'Hisobdan chiqish',
                            message: 'Haqiqatan ham tizimdan chiqmoqchimisiz?',
                            confirmLabel: 'Chiqish',
                            isDanger: true,
                          );
                          if (ok && ctx.mounted) {
                            Navigator.of(ctx).pop();
                            authController.logout();
                          }
                        },
                        splashColor: AppColors.danger.withAlpha(36),
                        highlightColor: AppColors.danger.withAlpha(18),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(vertical: 11),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.logout_rounded,
                                size: 18,
                                color: AppColors.danger,
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Tizimdan chiqish',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.danger,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _PopoverMenuItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color textColor;
  final Color chevronColor;
  final VoidCallback onTap;

  const _PopoverMenuItem({
    required this.icon,
    required this.label,
    required this.textColor,
    required this.chevronColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 20, color: textColor),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: textColor,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: chevronColor,
            ),
          ],
        ),
      ),
    );
  }
}

class _PillSwitch extends StatelessWidget {
  final bool value;
  final bool isDark;

  const _PillSwitch({required this.value, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final animDuration =
        MediaQuery.disableAnimationsOf(context) ? Duration.zero : AppDurations.normal;
    final trackColor = value
        ? (isDark ? AppColors.primary : AppColors.primaryActive)
        : (isDark
            ? AppColors.surfaceDarkSubtle
            : AppColors.surfaceLightSubtle);

    return AnimatedContainer(
      duration: animDuration,
      curve: Curves.easeOutCubic,
      width: 44,
      height: 26,
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: AnimatedAlign(
        duration: animDuration,
        curve: Curves.easeOutCubic,
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 21,
          height: 21,
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}
