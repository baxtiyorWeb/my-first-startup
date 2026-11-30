import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../auth/data/auth_controller.dart';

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

  // Palette matching reference layout with Geters emerald-teal green
  static const Color _greenLight = AppColors.primaryActive; // #0D9488
  static const Color _greenPillLight = AppColors.primarySurface; // #E6FAF7
  static const Color _inactiveLight = Color(0xFF5A6070);

  static const Color _barBgDark = Color(0xFF181C20);
  static const Color _barBorderDark = Color(0xFF2A3036);
  static const Color _greenPillDark = Color(0xFF123834);
  static const Color _greenTextDark = AppColors.primary; // #2DD4BF
  static const Color _inactiveDark = Color(0xFFD1D5DB);

  @override
  Widget build(BuildContext context) {
    final effectiveBottomPadding =
        bottomPadding ?? MediaQuery.viewPaddingOf(context).bottom;
    final barBgColor = isDark ? _barBgDark : Colors.white;
    final barBorderColor =
        isDark ? _barBorderDark : Colors.black.withValues(alpha: 0.05);

    final activePillColor = isDark ? _greenPillDark : _greenPillLight;
    final activeIconColor = isDark ? Colors.white : _greenLight;
    final activeTextColor = isDark ? _greenTextDark : _greenLight;
    final inactiveColor = isDark ? _inactiveDark : _inactiveLight;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, effectiveBottomPadding + 10),
      child: Container(
        constraints: const BoxConstraints(minHeight: 68),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        decoration: BoxDecoration(
          color: barBgColor,
          borderRadius: BorderRadius.circular(34),
          border: Border.all(
            color: barBorderColor,                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.08),
              blurRadius: 24,
              offset: const Offset(0, 6),
            ),
            if (!isDark)
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
          ],
        ),
        child: Row(
          children: [
            _NavItem(
              icon: Icons.home_outlined,
              label: 'Asosiy',
              isActive: currentIndex == 0,
              activePillColor: activePillColor,
              activeIconColor: activeIconColor,
              activeTextColor: activeTextColor,
              inactiveColor: inactiveColor,
              onTap: () => onSelectTab(0),
            ),
            _NavItem(
              icon: Icons.search_rounded,
              label: 'Kashf et',
              isActive: currentIndex == 1,
              activePillColor: activePillColor,
              activeIconColor: activeIconColor,
              activeTextColor: activeTextColor,
              inactiveColor: inactiveColor,
              onTap: () => onSelectTab(1),
            ),
            Expanded(
              child: Center(
                heightFactor: 1.0,
                child: RepaintBoundary(
                  child: _CreateButton(
                    isDark: isDark,
                    onTap: onCreateTap,
                  ),
                ),
              ),
            ),
            _NavItem(
              icon: Icons.smart_display_outlined,
              label: 'Shorts',
              isActive: currentIndex == 2,
              activePillColor: activePillColor,
              activeIconColor: activeIconColor,
              activeTextColor: activeTextColor,
              inactiveColor: inactiveColor,
              onTap: () => onSelectTab(2),
            ),
            ListenableBuilder(
              listenable: authController,
              builder: (context, _) {
                final user = authController.currentUser;
                final isActive = currentIndex == 3;
                final ringColor = isActive
                    ? activeTextColor
                    : (isDark
                        ? AppColors.primary.withValues(alpha: 0.45)
                        : AppColors.primaryActive.withValues(alpha: 0.28));

                return Expanded(
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onSelectTab(3);
                    },
                    behavior: HitTestBehavior.opaque,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      decoration: BoxDecoration(
                        color: isActive ? activePillColor : Colors.transparent,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(1.5),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: ringColor,
                                width: 1.5,
                              ),
                            ),
                            child: AppAvatar(
                              imageUrl: user.avatarUrl,
                              name: user.name,
                              size: 21,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Profil',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: isActive ? activeTextColor : inactiveColor,
                              letterSpacing: -0.1,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _CreateButton extends StatefulWidget {
  final bool isDark;
  final VoidCallback onTap;

  const _CreateButton({
    required this.isDark,
    required this.onTap,
  });

  @override
  State<_CreateButton> createState() => _CreateButtonState();
}

class _CreateButtonState extends State<_CreateButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curvedAnimation;
  late final Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 90),
      reverseDuration: const Duration(milliseconds: 220),
    );
    _curvedAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeOutBack,
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.90).animate(
      _curvedAnimation,
    );
  }

  @override
  void dispose() {
    _curvedAnimation.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _controller.forward(),
      onTapUp: (_) {
        _controller.reverse();
        HapticFeedback.lightImpact();
        widget.onTap();
      },
      onTapCancel: () => _controller.reverse(),
      behavior: HitTestBehavior.opaque,
      child: AnimatedBuilder(
        animation: _scaleAnimation,
        builder: (context, child) => Transform.scale(
          scale: _scaleAnimation.value,
          child: child,
        ),
        child: Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF2DD4BF),
                Color(0xFF14B8A6),
                Color(0xFF0D9488),
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.primaryHover.withValues(
                  alpha: widget.isDark ? 0.45 : 0.35,
                ),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: const Icon(
            Icons.add_rounded,
            size: 30,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isActive;
  final Color activePillColor;
  final Color activeIconColor;
  final Color activeTextColor;
  final Color inactiveColor;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.label,
    required this.isActive,
    required this.activePillColor,
    required this.activeIconColor,
    required this.activeTextColor,
    required this.inactiveColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: const EdgeInsets.symmetric(vertical: 5),
          decoration: BoxDecoration(
            color: isActive ? activePillColor : Colors.transparent,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 24,
                color: isActive ? activeIconColor : inactiveColor,
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: isActive ? activeTextColor : inactiveColor,
                  letterSpacing: -0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
