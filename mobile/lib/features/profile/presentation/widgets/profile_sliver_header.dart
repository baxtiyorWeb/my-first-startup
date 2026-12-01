import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/theme_controller.dart';
import '../../../../core/widgets/app_avatar.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/liquid_glass.dart';
import '../../../../core/widgets/verified_badge.dart';
import '../../../auth/data/auth_controller.dart';
import '../../../settings/presentation/settings_screen.dart';
import 'profile_cover_banner.dart';

class ProfileSliverHeader extends StatelessWidget {
  final bool innerBoxIsScrolled;
  final bool showBackButton;
  final bool isSelf;
  final bool isDark;
  final bool isVerified;
  final bool isFollowingPeer;
  final String displayName;
  final String cleanHandle;
  final String? displayAvatar;
  final String? coverPhotoUrl;
  final Color activeAccent;
  final Color surfaceBg;
  final AuthController authController;
  final ThemeController themeController;
  final VoidCallback onCopyLink;
  final VoidCallback onEditProfile;
  final VoidCallback onShowQr;
  final VoidCallback onToggleFollow;
  final VoidCallback onMessage;
  final VoidCallback? onReportPeer;
  final VoidCallback? onBlockPeer;

  const ProfileSliverHeader({
    super.key,
    required this.innerBoxIsScrolled,
    this.showBackButton = true,
    required this.isSelf,
    required this.isDark,
    required this.isVerified,
    required this.isFollowingPeer,
    required this.displayName,
    required this.cleanHandle,
    required this.displayAvatar,
    required this.coverPhotoUrl,
    required this.activeAccent,
    required this.surfaceBg,
    required this.authController,
    required this.themeController,
    required this.onCopyLink,
    required this.onEditProfile,
    required this.onShowQr,
    required this.onToggleFollow,
    required this.onMessage,
    this.onReportPeer,
    this.onBlockPeer,
  });

  @override
  Widget build(BuildContext context) {
    final hasCustomCover = coverPhotoUrl != null && coverPhotoUrl!.isNotEmpty;
    final useLightBarInk = isDark || (!innerBoxIsScrolled && hasCustomCover);
    final barForeground = useLightBarInk
        ? AppColors.textPrimaryDark
        : AppColors.textPrimaryLight;
    final barBg = isDark ? AppColors.backgroundDark : AppColors.backgroundLight;
    final pillBg = hasCustomCover && !innerBoxIsScrolled
        ? Colors.black.withValues(alpha: 0.36)
        : (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.white.withValues(alpha: 0.78));
    final canPopRoute = showBackButton && Navigator.of(context).canPop();

    return SliverAppBar(
      expandedHeight: 196,
      pinned: true,
      automaticallyImplyLeading: false,
      backgroundColor: barBg,
      foregroundColor: barForeground,
      systemOverlayStyle:
          useLightBarInk ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      leadingWidth: canPopRoute ? 58 : null,
      leading: canPopRoute
          ? Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Center(
                child: _HeaderCircleAction(
                  icon: Icons.arrow_back_ios_new_rounded,
                  iconSize: 18,
                  tooltip: 'Orqaga',
                  backgroundColor: pillBg,
                  iconColor: barForeground,
                  onTap: () => Navigator.of(context).maybePop(),
                ),
              ),
            )
          : null,
      title: innerBoxIsScrolled
          ? Row(
              children: [
                AppAvatar(imageUrl: displayAvatar, name: displayName, size: 28),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.subtitle.copyWith(
                      fontWeight: FontWeight.w700,
                      color: isDark
                          ? AppColors.textPrimaryDark
                          : AppColors.textPrimaryLight,
                    ),
                  ),
                ),
              ],
            )
          : null,
      actions: [
        _HeaderCircleAction(
          icon: Icons.share_outlined,
          iconSize: 19,
          tooltip: 'Ulashish',
          backgroundColor: pillBg,
          iconColor: barForeground,
          onTap: onCopyLink,
        ),
        if (!isSelf && (onReportPeer != null || onBlockPeer != null)) ...[
          const SizedBox(width: 8),
          LiquidGlassDropdown<String>(
            onSelected: (value) {
              if (value == 'report') {
                onReportPeer?.call();
              } else if (value == 'block') {
                onBlockPeer?.call();
              }
            },
            options: [
              if (onReportPeer != null)
                const LiquidGlassMenuOption(
                  value: 'report',
                  label: 'Shikoyat qilish',
                  icon: Icons.flag_outlined,
                ),
              if (onBlockPeer != null)
                const LiquidGlassMenuOption(
                  value: 'block',
                  label: 'Bloklash',
                  icon: Icons.block_rounded,
                  color: AppColors.danger,
                ),
            ],
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: pillBg,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.more_horiz_rounded,
                size: 20,
                color: barForeground,
              ),
            ),
          ),
        ],
        if (isSelf) ...[
          const SizedBox(width: 8),
          _HeaderCircleAction(
            icon: Icons.settings_outlined,
            iconSize: 20,
            tooltip: 'Sozlamalar',
            backgroundColor: pillBg,
            iconColor: barForeground,
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SettingsScreen(
                    themeController: themeController,
                    authController: authController,
                  ),
                ),
              );
            },
          ),
        ],
        const SizedBox(width: 14),
      ],
      flexibleSpace: FlexibleSpaceBar(
        collapseMode: CollapseMode.pin,
        background: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: surfaceBg),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              bottom: 44,
              child: ProfileCoverBanner(
                displayName: isSelf ? cleanHandle : displayName,
                coverPhotoUrl: coverPhotoUrl,
              ),
            ),
            Positioned(
              left: 16,
              bottom: 0,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          activeAccent,
                          activeAccent.withValues(alpha: 0.35),
                        ],
                      ),
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(3.5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: surfaceBg,
                      ),
                      child: AppAvatar(
                        imageUrl: displayAvatar,
                        name: displayName,
                        size: 82,
                      ),
                    ),
                  ),
                  if (isVerified)
                    Positioned(
                      right: 2,
                      bottom: 2,
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: surfaceBg,
                          shape: BoxShape.circle,
                        ),
                        child: const VerifiedBadge(size: 20),
                      ),
                    ),
                ],
              ),
            ),
            Positioned(
              right: 16,
              bottom: 6,
              child: isSelf
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Material(
                          color: AppColors.cardSurface(isDark),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusFull),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: onEditProfile,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 15,
                                vertical: 9.5,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.edit_outlined,
                                    size: 15.5,
                                    color: isDark
                                        ? AppColors.textPrimaryDark
                                        : AppColors.textPrimaryLight,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Profilni tahrirlash',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: isDark
                                          ? AppColors.textPrimaryDark
                                          : AppColors.textPrimaryLight,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Material(
                          color: AppColors.cardSurface(isDark),
                          shape: const CircleBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: onShowQr,
                            customBorder: const CircleBorder(),
                            child: Padding(
                              padding: const EdgeInsets.all(9.5),
                              child: Icon(
                                Icons.qr_code_2_rounded,
                                size: 19,
                                color: isDark
                                    ? AppColors.textPrimaryDark
                                    : AppColors.textPrimaryLight,
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        AppButton(
                          text: isFollowingPeer ? 'Kuzatilmoqda' : 'Kuzatish',
                          variant: isFollowingPeer
                              ? ButtonVariant.outline
                              : ButtonVariant.primary,
                          size: ButtonSize.sm,
                          onPressed: onToggleFollow,
                        ),
                        const SizedBox(width: 8),
                        AppButton(
                          text: 'Xabar',
                          icon: Icons.chat_bubble_outline_rounded,
                          variant: ButtonVariant.outline,
                          size: ButtonSize.sm,
                          onPressed: onMessage,
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderCircleAction extends StatelessWidget {
  final IconData icon;
  final double iconSize;
  final String tooltip;
  final Color backgroundColor;
  final Color iconColor;
  final VoidCallback onTap;

  const _HeaderCircleAction({
    required this.icon,
    required this.iconSize,
    required this.tooltip,
    required this.backgroundColor,
    required this.iconColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: backgroundColor,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(icon, size: iconSize, color: iconColor),
          ),
        ),
      ),
    );
  }
}

class ProfileTabBarDelegate extends SliverPersistentHeaderDelegate {
  static const double _tabHeight = 48.0;
  final TabBar tabBar;
  final Color backgroundColor;

  ProfileTabBarDelegate(this.tabBar, {required this.backgroundColor});

  @override
  double get minExtent => _tabHeight;
  @override
  double get maxExtent => _tabHeight;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return SizedBox(
      height: _tabHeight,
      child: ColoredBox(color: backgroundColor, child: tabBar),
    );
  }

  @override
  bool shouldRebuild(ProfileTabBarDelegate oldDelegate) =>
      backgroundColor != oldDelegate.backgroundColor;
}
