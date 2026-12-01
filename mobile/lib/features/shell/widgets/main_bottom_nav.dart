import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../auth/data/auth_controller.dart';

/// Clean borderless bottom navigation bar calibrated to the Geters Light & Dark
/// reference design: canvas-integrated surface, soft emerald active pill,
/// crisp iconography, and detached right-aligned emerald `+` Create button.
class MainBottomNav extends StatelessWidget {
  final int currentIndex;
  final bool isDark;
  final double? bottomPadding;
  final AuthController authController;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onCreateTap;

  const MainBottomNav({
    super.key,
    required this.currentIndex,
    required this.isDark,
    this.bottomPadding,
    required this.authController,
    required this.onSelectTab,
    required this.onCreateTap,
  });

  @override
  Widget build(BuildContext context) {
    final safeBottom = bottomPadding ?? MediaQuery.paddingOf(context).bottom;
    final canvasBg =
        isDark ? AppColors.backgroundDark : AppColors.backgroundLight;
    final activePillBg = AppColors.accentSurface(isDark);
    final activeColor = AppColors.accent(isDark);
    final inactiveColor =
        isDark ? AppColors.textSecondaryDark : AppColors.textPrimaryLight;
    final hairline = AppColors.hairline(isDark);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: canvasBg,
        border: Border(
          top: BorderSide(color: hairline, width: AppSizes.borderHairline),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(10, 8, 14, safeBottom + 8),
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: _NavTabButton(
                      icon: Icons.home_outlined,
                      activeIcon: Icons.home_rounded,
                      label: 'Asosiy',
                      isActive: currentIndex == 0,
                      activeColor: activeColor,
                      inactiveColor: inactiveColor,
                      activePillBg: activePillBg,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        onSelectTab(0);
                      },
                    ),
                  ),
                  Expanded(
                    child: _NavTabButton(
                      icon: Icons.search_rounded,
                      activeIcon: Icons.search_rounded,
                      label: 'Kashf et',
                      isActive: currentIndex == 1,
                      activeColor: activeColor,
                      inactiveColor: inactiveColor,
                      activePillBg: activePillBg,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        onSelectTab(1);
                      },
                    ),
                  ),
                  Expanded(
                    child: _NavTabButton(
                      icon: Icons.smart_display_outlined,
                      activeIcon: Icons.smart_display_rounded,
                      label: 'Shorts',
                      isActive: currentIndex == 2,
                      activeColor: activeColor,
                      inactiveColor: inactiveColor,
                      activePillBg: activePillBg,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        onSelectTab(2);
                      },
                    ),
                  ),
                  Expanded(
                    child: _ProfileNavTabButton(
                      authController: authController,
                      isActive: currentIndex == 3,
                      activeColor: activeColor,
                      inactiveColor: inactiveColor,
                      activePillBg: activePillBg,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        onSelectTab(3);
                      },
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            _CreateActionButton(
              onTap: () {
                HapticFeedback.mediumImpact();
                onCreateTap();
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _NavTabButton extends StatelessWidget {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool isActive;
  final Color activeColor;
  final Color inactiveColor;
  final Color activePillBg;
  final VoidCallback onTap;

  const _NavTabButton({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.isActive,
    required this.activeColor,
    required this.inactiveColor,
    required this.activePillBg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = isActive ? activeColor : inactiveColor;
    final animDuration =
        MediaQuery.disableAnimationsOf(context) ? Duration.zero : AppDurations.normal;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        splashColor: AppColors.primary.withAlpha(32),
        highlightColor: activePillBg.withAlpha(140),
        child: AnimatedContainer(
          duration: animDuration,
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          decoration: BoxDecoration(
            color: isActive ? activePillBg : Colors.transparent,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isActive ? activeIcon : icon,
                size: 22,
                color: color,
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.15,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileNavTabButton extends StatelessWidget {
  final AuthController authController;
  final bool isActive;
  final Color activeColor;
  final Color inactiveColor;
  final Color activePillBg;
  final VoidCallback onTap;

  const _ProfileNavTabButton({
    required this.authController,
    required this.isActive,
    required this.activeColor,
    required this.inactiveColor,
    required this.activePillBg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = isActive ? activeColor : inactiveColor;
    final animDuration =
        MediaQuery.disableAnimationsOf(context) ? Duration.zero : AppDurations.normal;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        splashColor: AppColors.primary.withAlpha(32),
        highlightColor: activePillBg.withAlpha(140),
        child: AnimatedContainer(
          duration: animDuration,
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            color: isActive ? activePillBg : Colors.transparent,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListenableBuilder(
                listenable: authController,
                builder: (_, _) {
                  final user = authController.currentUser;
                  return AppAvatar(
                    imageUrl: user.avatarUrl,
                    name: user.name,
                    size: 23,
                    ringColor: isActive ? activeColor : null,
                  );
                },
              ),
              const SizedBox(height: 2),
              Text(
                'Profil',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.15,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CreateActionButton extends StatelessWidget {
  final VoidCallback onTap;

  const _CreateActionButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 54,
      height: 54,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.primary,
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.30),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          splashColor: Colors.white.withAlpha(56),
          highlightColor: AppColors.primaryHover.withAlpha(90),
          child: const Center(
            child: Icon(
              Icons.add_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
        ),
      ),
    );
  }
}
