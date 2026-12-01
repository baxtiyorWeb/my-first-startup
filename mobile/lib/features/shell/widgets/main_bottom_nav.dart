import 'package:flutter/services.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../auth/data/auth_controller.dart';

/// iOS 27-inspired floating Liquid Glass bottom navigation bar powered by
/// `liquid_glass_renderer` (`whynotmake-it/flutter_liquid_glass`).
///
/// Both the tab capsule and the circular create orb share a single
/// [LiquidGlassLayer] + [LiquidGlassBlendGroup], so they pay only one backdrop
/// capture per frame and organically melt together when stretched toward each
/// other. Falls back automatically to [FakeGlass] where Flutter GPU is
/// unavailable.
class MainBottomNav extends StatefulWidget {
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
  State<MainBottomNav> createState() => _MainBottomNavState();
}

class _MainBottomNavState extends State<MainBottomNav> {
  static const double _barHeight = 64.0;
  static const double _capsulePadding = 5.0;
  static const double _segmentGap = 10.0;
  static const int _tabCount = 4;

  static const List<BoxShadow> _lightShadows = [
    BoxShadow(
      color: Color(0x1C000000),
      blurRadius: 24,
      offset: Offset(0, 8),
    ),
  ];

  static const List<BoxShadow> _darkShadows = [
    BoxShadow(
      color: Color(0x52000000),
      blurRadius: 28,
      offset: Offset(0, 10),
    ),
  ];

  /// Non-null while the user drags horizontally across the tab capsule so the
  /// luminous selection pill glides live under their finger.
  double? _dragSlotFraction;
  int? _lastDragTab;

  double get _effectiveIndex {
    final raw = _dragSlotFraction ?? widget.currentIndex.toDouble();
    return raw.clamp(0.0, (_tabCount - 1).toDouble());
  }

  int _slotFromLocalDx(double dx, double capsuleWidth) {
    final innerWidth =
        (capsuleWidth - _capsulePadding * 2).clamp(1.0, double.infinity);
    final slotWidth = innerWidth / _tabCount;
    return ((dx - _capsulePadding) / slotWidth)
        .floor()
        .clamp(0, _tabCount - 1);
  }

  double _fractionFromLocalDx(double dx, double capsuleWidth) {
    final innerWidth =
        (capsuleWidth - _capsulePadding * 2).clamp(1.0, double.infinity);
    final slotWidth = innerWidth / _tabCount;
    return (((dx - _capsulePadding) / slotWidth) - 0.5)
        .clamp(0.0, (_tabCount - 1).toDouble());
  }

  void _handleHorizontalDragStart(DragStartDetails details, double width) {
    final frac = _fractionFromLocalDx(details.localPosition.dx, width);
    final slot = _slotFromLocalDx(details.localPosition.dx, width);
    _lastDragTab = slot;
    setState(() => _dragSlotFraction = frac);
  }

  void _handleHorizontalDragUpdate(DragUpdateDetails details, double width) {
    final frac = _fractionFromLocalDx(details.localPosition.dx, width);
    final slot = _slotFromLocalDx(details.localPosition.dx, width);
    if (_lastDragTab != slot) {
      _lastDragTab = slot;
      HapticFeedback.selectionClick();
    }
    setState(() => _dragSlotFraction = frac);
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    final target = (_dragSlotFraction ?? widget.currentIndex.toDouble())
        .round()
        .clamp(0, _tabCount - 1);
    setState(() {
      _dragSlotFraction = null;
      _lastDragTab = null;
    });
    widget.onSelectTab(target);
  }

  void _handleHorizontalDragCancel() {
    if (_dragSlotFraction == null) return;
    setState(() {
      _dragSlotFraction = null;
      _lastDragTab = null;
    });
  }

  void _selectTab(int index) {
    HapticFeedback.selectionClick();
    widget.onSelectTab(index);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final brightness = isDark ? Brightness.dark : Brightness.light;
    final effectiveBottomPadding =
        widget.bottomPadding ?? MediaQuery.viewPaddingOf(context).bottom;

    final shadows = isDark ? _darkShadows : _lightShadows;
    final activeColor = isDark ? AppColors.primary : AppColors.primaryActive;
    final inactiveColor = isDark
        ? Colors.white.withValues(alpha: 0.78)
        : const Color(0xFF334155);
    final glowColor = isDark
        ? AppColors.primary.withValues(alpha: 0.09)
        : Colors.white.withValues(alpha: 0.18);

    final activePillFill = isDark
        ? AppColors.primary.withValues(alpha: 0.20)
        : AppColors.primary.withValues(alpha: 0.14);
    final activePillBorder = isDark
        ? AppColors.primary.withValues(alpha: 0.36)
        : AppColors.primaryActive.withValues(alpha: 0.24);

    final highlightedIndex = _effectiveIndex.round();

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, effectiveBottomPadding + 10),
      child: LiquidGlassLayer(
        settings: LiquidGlassSettings.ios27Regular(
          brightness: brightness,
          tintAmount: isDark ? 0.48 : 0.42,
        ).copyWith(
          highlight: isDark ? 0.26 : 0.30,
          refractionHeight: 14.0,
          refractionAmount: 30.0,
          contourStrength: isDark ? 0.58 : 0.34,
        ),
        defaultAppearance: LiquidGlassAppearance.ios27Regular(
          brightness: brightness,
        ),
        child: LiquidGlassBlendGroup(
          blend: 8.0,
          child: Row(
            children: [
              // 1. Main Floating Liquid Glass Tab Capsule
              Expanded(
                child: LiquidStretch(
                  interactionScale: 1.028,
                  stretch: 0.30,
                  resistance: 0.12,
                  child: LiquidGlass.grouped(
                    shape: const LiquidRoundedSuperellipse(
                      borderRadius: _barHeight / 2,
                    ),
                    shadows: shadows,
                    child: GlassGlowLayer(
                      child: GlassGlow(
                        glowColor: glowColor,
                        glowRadius: 0.85,
                        child: SizedBox(
                          height: _barHeight,
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final capsuleWidth = constraints.maxWidth;
                              final innerWidth =
                                  (capsuleWidth - _capsulePadding * 2)
                                      .clamp(1.0, double.infinity);
                              final slotWidth = innerWidth / _tabCount;
                              final pillLeft =
                                  _capsulePadding + _effectiveIndex * slotWidth;
                              final isDragging = _dragSlotFraction != null;

                              return GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onHorizontalDragStart: (d) =>
                                    _handleHorizontalDragStart(d, capsuleWidth),
                                onHorizontalDragUpdate: (d) =>
                                    _handleHorizontalDragUpdate(
                                      d,
                                      capsuleWidth,
                                    ),
                                onHorizontalDragEnd: _handleHorizontalDragEnd,
                                onHorizontalDragCancel:
                                    _handleHorizontalDragCancel,
                                child: Stack(
                                  children: [
                                    // Smooth sliding frosted emerald active platter
                                    AnimatedPositioned(
                                      duration: isDragging
                                          ? Duration.zero
                                          : const Duration(milliseconds: 280),
                                      curve: Curves.easeOutCubic,
                                      left: pillLeft,
                                      top: _capsulePadding,
                                      bottom: _capsulePadding,
                                      width: slotWidth,
                                      child: IgnorePointer(
                                        child: AnimatedScale(
                                          scale: isDragging ? 1.05 : 1.0,
                                          duration:
                                              const Duration(milliseconds: 160),
                                          curve: Curves.easeOutCubic,
                                          child: DecoratedBox(
                                            decoration: BoxDecoration(
                                              color: activePillFill,
                                              borderRadius:
                                                  BorderRadius.circular(27),
                                              border: Border.all(
                                                color: activePillBorder,
                                                width: 1,
                                              ),
                                              gradient: LinearGradient(
                                                begin: Alignment.topCenter,
                                                end: Alignment.bottomCenter,
                                                colors: isDark
                                                    ? [
                                                        Colors.white.withValues(
                                                          alpha: 0.04,
                                                        ),
                                                        activePillFill,
                                                      ]
                                                    : [
                                                        Colors.white.withValues(
                                                          alpha: 0.16,
                                                        ),
                                                        activePillFill,
                                                      ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    // 4 Tab Items (rendered once each for clean semantics & tests)
                                    Padding(
                                      padding: const EdgeInsets.all(
                                        _capsulePadding,
                                      ),
                                      child: Row(
                                        children: [
                                          _LiquidNavItem(
                                            icon: Icons.home_outlined,
                                            activeIcon: Icons.home_rounded,
                                            label: 'Asosiy',
                                            isActive: highlightedIndex == 0,
                                            activeColor: activeColor,
                                            inactiveColor: inactiveColor,
                                            onTap: () => _selectTab(0),
                                          ),
                                          _LiquidNavItem(
                                            icon: Icons.search_rounded,
                                            activeIcon: Icons.explore_rounded,
                                            label: 'Kashf et',
                                            isActive: highlightedIndex == 1,
                                            activeColor: activeColor,
                                            inactiveColor: inactiveColor,
                                            onTap: () => _selectTab(1),
                                          ),
                                          _LiquidNavItem(
                                            icon: Icons.smart_display_outlined,
                                            activeIcon:
                                                Icons.smart_display_rounded,
                                            label: 'Shorts',
                                            isActive: highlightedIndex == 2,
                                            activeColor: activeColor,
                                            inactiveColor: inactiveColor,
                                            onTap: () => _selectTab(2),
                                          ),
                                          _LiquidProfileNavItem(
                                            authController:
                                                widget.authController,
                                            isActive: highlightedIndex == 3,
                                            isDark: isDark,
                                            activeColor: activeColor,
                                            inactiveColor: inactiveColor,
                                            onTap: () => _selectTab(3),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: _segmentGap),
              // 2. Floating Liquid Glass Create (+) Orb that melts with the capsule
              _LiquidCreateOrb(
                size: _barHeight,
                isDark: isDark,
                brightness: brightness,
                shadows: shadows,
                onTap: widget.onCreateTap,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiquidNavItem extends StatelessWidget {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool isActive;
  final Color activeColor;
  final Color inactiveColor;
  final VoidCallback onTap;

  const _LiquidNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.isActive,
    required this.activeColor,
    required this.inactiveColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = isActive ? activeColor : inactiveColor;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox.expand(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedScale(
                scale: isActive ? 1.08 : 1.0,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                child: Icon(
                  isActive ? activeIcon : icon,
                  size: 23,
                  color: color,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                  color: color,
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

class _LiquidProfileNavItem extends StatelessWidget {
  final AuthController authController;
  final bool isActive;
  final bool isDark;
  final Color activeColor;
  final Color inactiveColor;
  final VoidCallback onTap;

  const _LiquidProfileNavItem({
    required this.authController,
    required this.isActive,
    required this.isDark,
    required this.activeColor,
    required this.inactiveColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: ListenableBuilder(
        listenable: authController,
        builder: (context, _) {
          final user = authController.currentUser;
          final ringColor = isActive
              ? activeColor
              : (isDark
                  ? AppColors.primary.withValues(alpha: 0.45)
                  : AppColors.primaryActive.withValues(alpha: 0.30));

          return GestureDetector(
            onTap: onTap,
            behavior: HitTestBehavior.opaque,
            child: SizedBox.expand(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedScale(
                    scale: isActive ? 1.08 : 1.0,
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    child: Container(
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
                        size: 20,
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Profil',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                      color: isActive ? activeColor : inactiveColor,
                      letterSpacing: -0.1,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _LiquidCreateOrb extends StatelessWidget {
  final double size;
  final bool isDark;
  final Brightness brightness;
  final List<BoxShadow> shadows;
  final VoidCallback onTap;

  const _LiquidCreateOrb({
    required this.size,
    required this.isDark,
    required this.brightness,
    required this.shadows,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final orbShadows = [
      ...shadows,
      BoxShadow(
        color: AppColors.primary.withValues(alpha: isDark ? 0.20 : 0.14),
        blurRadius: 18,
        offset: const Offset(0, 6),
      ),
    ];

    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      behavior: HitTestBehavior.opaque,
      child: LiquidStretch(
        interactionScale: 1.09,
        stretch: 0.45,
        resistance: 0.09,
        child: LiquidGlass.grouped(
          shape: const LiquidOval(),
          shadows: orbShadows,
          appearance: LiquidGlassAppearance.ios27Regular(
            brightness: brightness,
            tint: AppColors.primaryActive.withValues(
              alpha: isDark ? 0.72 : 0.85,
            ),
          ),
          child: GlassGlowLayer(
            child: GlassGlow(
              glowColor: Colors.white.withValues(alpha: 0.14),
              glowRadius: 0.9,
              child: SizedBox.square(
                dimension: size,
                child: const Center(
                  child: Icon(
                    Icons.add_rounded,
                    size: 30,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
