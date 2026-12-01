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

    return SliverAppBar(
      expandedHeight: 214,
      pinned: true,
      backgroundColor: barBg,
      foregroundColor: barForeground,
      systemOverlayStyle:
          useLightBarInk ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      leading: Navigator.of(context).canPop()
          ? IconButton(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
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
        IconButton(
          onPressed: onCopyLink,
          icon: const Icon(Icons.share_outlined, size: 20),
          tooltip: 'Ulashish',
        ),
        if (!isSelf && (onReportPeer != null || onBlockPeer != null))
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: LiquidGlassDropdown<String>(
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
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(
                  Icons.more_horiz_rounded,
                  size: 20,
                  color: barForeground,
                ),
              ),
            ),
          ),
        if (isSelf)
          IconButton(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SettingsScreen(
                    themeController: themeController,
                    authController: authController,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.settings_outlined, size: 21),
            tooltip: 'Sozlamalar',
          ),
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
              bottom: 46,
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
                          isDark
                              ? AppColors.info
                              : AppColors.slateAccent.withAlpha(180),
                        ],
                      ),
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: surfaceBg,
                      ),
                      child: AppAvatar(
                        imageUrl: displayAvatar,
                        name: displayName,
                        size: 80,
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
              bottom: 4,
              child: isSelf
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Material(
                          color: AppColors.inputSurface(isDark),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusFull),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: onEditProfile,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 9,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.edit_outlined,
                                    size: 15,
                                    color: isDark
                                        ? AppColors.textPrimaryDark
                                        : AppColors.textPrimaryLight,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Profilni tahrirlash',
                                    style: TextStyle(
                                      fontSize: 12.5,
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
                          color: AppColors.inputSurface(isDark),
                          shape: const CircleBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: onShowQr,
                            customBorder: const CircleBorder(),
                            child: Padding(
                              padding: const EdgeInsets.all(9),
                              child: Icon(
                                Icons.qr_code_2_rounded,
                                size: 18,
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
