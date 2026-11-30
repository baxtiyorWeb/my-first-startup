import 'package:flutter/services.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/theme_controller.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../auth/data/auth_controller.dart';
import '../../bookmarks/presentation/bookmarks_screen.dart';
import '../../cheatsheets/presentation/cheatsheets_screen.dart';
import '../../feed/data/feed_controller.dart';
import '../../feed/models/author.dart';
import '../../messages/data/messages_controller.dart';
import '../../settings/presentation/settings_screen.dart';

class MainShellDrawer extends StatelessWidget {
  final int currentIndex;
  final bool isDark;
  final AuthController authController;
  final FeedController feedController;
  final ThemeController themeController;
  final MessagesController messagesController;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onOpenMessages;
  final VoidCallback onOpenCommunity;
  final VoidCallback onOpenPricing;
  final ValueChanged<String> onOpenPostDetail;
  final ValueChanged<Author> onOpenAuthorProfile;

  const MainShellDrawer({
    super.key,
    required this.currentIndex,
    required this.isDark,
    required this.authController,
    required this.feedController,
    required this.themeController,
    required this.messagesController,
    required this.onSelectTab,
    required this.onOpenMessages,
    required this.onOpenCommunity,
    required this.onOpenPricing,
    required this.onOpenPostDetail,
    required this.onOpenAuthorProfile,
  });

  static const List<BoxShadow> _lightShadows = [
    BoxShadow(
      color: Color(0x1E000000),
      blurRadius: 28,
      offset: Offset(-4, 8),
    ),
  ];

  static const List<BoxShadow> _darkShadows = [
    BoxShadow(
      color: Color(0x5C000000),
      blurRadius: 32,
      offset: Offset(-4, 10),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final brightness = isDark ? Brightness.dark : Brightness.light;
    final hairlineDividerColor = isDark
        ? Colors.white.withValues(alpha: 0.09)
        : Colors.black.withValues(alpha: 0.07);
    final profileCardFill = isDark
        ? Colors.white.withValues(alpha: 0.07)
        : Colors.white.withValues(alpha: 0.45);
    final profileCardBorder = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.07);
    final glowColor = isDark
        ? AppColors.primary.withValues(alpha: 0.16)
        : Colors.white.withValues(alpha: 0.40);

    return Drawer(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      width: 304,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: LiquidGlassLayer(
            settings: LiquidGlassSettings.ios27Regular(
              brightness: brightness,
              tintAmount: isDark ? 0.36 : 0.28,
            ),
            defaultAppearance: LiquidGlassAppearance.ios27Regular(
              brightness: brightness,
            ),
            child: LiquidGlass(
              shape: const LiquidRoundedSuperellipse(borderRadius: 28),
              shadows: isDark ? _darkShadows : _lightShadows,
              child: GlassGlowLayer(
                child: GlassGlow(
                  glowColor: glowColor,
                  glowRadius: 0.7,
                  child: Material(
                    type: MaterialType.transparency,
                    child: ListenableBuilder(
                      listenable: Listenable.merge([
                        authController,
                        messagesController,
                      ]),
                      builder: (context, _) {
                        final user = authController.currentUser;
                        final unreadMsg = messagesController.totalUnreadCount;

                        return Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 8, 10),
                              child: Row(
                                children: [
                                  const BrandLogo(
                                    size: 32,
                                    showText: true,
                                    showTagline: false,
                                  ),
                                  const Spacer(),
                                  IconButton(
                                    onPressed: () {
                                      HapticFeedback.selectionClick();
                                      Navigator.of(context).pop();
                                    },
                                    tooltip: 'Yopish',
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 20,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                              child: Material(
                                color: profileCardFill,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  side: BorderSide(color: profileCardBorder),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    Navigator.of(context).pop();
                                    onSelectTab(3);
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Row(
                                      children: [
                                        AppAvatar(
                                          imageUrl: user.avatarUrl,
                                          name: user.name,
                                          size: 42,
                                          isOnline: true,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                user.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: isDark
                                                      ? AppColors.textPrimaryDark
                                                      : AppColors
                                                          .textPrimaryLight,
                                                ),
                                              ),
                                              Text(
                                                user.formattedHandle,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  color: isDark
                                                      ? AppColors.textMutedDark
                                                      : AppColors
                                                          .textSecondaryLight,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Icon(
                                          Icons.chevron_right_rounded,
                                          size: 18,
                                          color: isDark
                                              ? AppColors.textMutedDark
                                              : AppColors.textMutedLight,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Divider(
                              color: hairlineDividerColor,
                              height: 1,
                            ),
                            Expanded(
                              child: ListView(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 12,
                                ),
                                children: [
                                  _DrawerSectionLabel(
                                    label: 'HAMJAMIYAT',
                                    isDark: isDark,
                                  ),
                                  _DrawerTile(
                                    icon: Icons.chat_bubble_outline_rounded,
                                    label: 'Xabarlar',
                                    badgeCount: unreadMsg,
                                    isDark: isDark,
                                    onTap: () {
                                      Navigator.of(context).pop();
                                      WidgetsBinding.instance
                                          .addPostFrameCallback(
                                        (_) => onOpenMessages(),
                                      );
                                    },
                                  ),
                                  _DrawerTile(
                                    icon: Icons.groups_rounded,
                                    label: 'Guruh',
                                    isDark: isDark,
                                    onTap: () {
                                      Navigator.of(context).pop();
                                      WidgetsBinding.instance
                                          .addPostFrameCallback(
                                        (_) => onOpenCommunity(),
                                      );
                                    },
                                  ),
                                  const SizedBox(height: 12),
                                  _DrawerSectionLabel(
                                    label: 'SHAXSIY VA RESURSLAR',
                                    isDark: isDark,
                                  ),
                                  _DrawerTile(
                                    icon: Icons.bookmark_border_rounded,
                                    label: 'Saqlanganlar',
                                    isDark: isDark,
                                    onTap: () {
                                      final navigator = Navigator.of(context);
                                      navigator.pop();
                                      WidgetsBinding.instance
                                          .addPostFrameCallback((_) {
                                        navigator.push(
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
                                  _DrawerTile(
                                    icon: Icons.code_rounded,
                                    label: 'Qo\'llanmalar (Cheat Sheets)',
                                    isDark: isDark,
                                    onTap: () {
                                      final navigator = Navigator.of(context);
                                      navigator.pop();
                                      WidgetsBinding.instance
                                          .addPostFrameCallback((_) {
                                        navigator.push(
                                          MaterialPageRoute(
                                            builder: (_) =>
                                                const CheatSheetsScreen(),
                                          ),
                                        );
                                      });
                                    },
                                  ),
                                  _DrawerTile(
                                    icon: Icons.workspace_premium_outlined,
                                    label: 'Tariflar (Pro)',
                                    isDark: isDark,
                                    onTap: () {
                                      Navigator.of(context).pop();
                                      WidgetsBinding.instance
                                          .addPostFrameCallback(
                                        (_) => onOpenPricing(),
                                      );
                                    },
                                  ),
                                  const SizedBox(height: 12),
                                  _DrawerSectionLabel(
                                    label: 'ILOVA',
                                    isDark: isDark,
                                  ),
                                  _DrawerTile(
                                    icon: Icons.settings_outlined,
                                    label: 'Sozlamalar',
                                    isDark: isDark,
                                    onTap: () {
                                      final navigator = Navigator.of(context);
                                      navigator.pop();
                                      WidgetsBinding.instance
                                          .addPostFrameCallback((_) {
                                        navigator.push(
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
                                  _DrawerTile(
                                    icon: isDark
                                        ? Icons.light_mode_outlined
                                        : Icons.dark_mode_outlined,
                                    label: isDark
                                        ? 'Yorug\' rejimga o\'tish'
                                        : 'Qorong\'i rejimga o\'tish',
                                    isDark: isDark,
                                    onTap: () =>
                                        themeController.toggleLightDark(context),
                                  ),
                                ],
                              ),
                            ),
                            Divider(
                              color: hairlineDividerColor,
                              height: 1,
                            ),
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Material(
                                color: Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () async {
                                    final ok = await AppConfirmDialog.show(
                                      context,
                                      title: 'Hisobdan chiqish',
                                      message:
                                          'Haqiqatan ham tizimdan chiqmoqchimisiz?',
                                      confirmLabel: 'Chiqish',
                                      isDanger: true,
                                    );
                                    if (ok && context.mounted) {
                                      Navigator.of(context).pop();
                                      authController.logout();
                                    }
                                  },
                                  splashColor: AppColors.danger.withAlpha(36),
                                  highlightColor:
                                      AppColors.danger.withAlpha(18),
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.logout_rounded,
                                          size: 18,
                                          color: AppColors.danger,
                                        ),
                                        SizedBox(width: 10),
                                        Text(
                                          'Tizimdan chiqish',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.danger,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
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

class _DrawerSectionLabel extends StatelessWidget {
  final String label;
  final bool isDark;

  const _DrawerSectionLabel({required this.label, required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.7,
          color: isDark ? AppColors.textMutedDark : AppColors.textMutedLight,
        ),
      ),
    );
  }
}

class _DrawerTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isDark;
  final int badgeCount;
  final VoidCallback onTap;

  const _DrawerTile({
    required this.icon,
    required this.label,
    required this.isDark,
    this.badgeCount = 0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final defaultColor =
        isDark ? AppColors.textSecondaryDark : AppColors.textPrimaryLight;

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          dense: true,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          onTap: onTap,
          leading: Icon(icon, size: 20, color: defaultColor),
          title: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: defaultColor,
            ),
          ),
          trailing: badgeCount > 0
              ? Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.primary : AppColors.primaryActive,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$badgeCount',
                    style: TextStyle(
                      color: isDark ? AppColors.onPrimary : Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                )
              : null,
        ),
      ),
    );
  }
}
