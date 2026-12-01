import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/date_formatter.dart';
import '../../../../core/widgets/verified_badge.dart';
import '../../models/user_profile.dart';

final RegExp _profileWebsitePrefixRegex = RegExp(r'^https?://');

class ProfileInfoSection extends StatelessWidget {
  final String displayName;
  final String displayHandle;
  final String displayRole;
  final String displayBio;
  final bool isVerified;
  final bool isSelf;
  final bool isDark;
  final Color activeAccent;
  final Color surfaceBg;
  final UserProfile? profile;
  final int postsCount;

  const ProfileInfoSection({
    super.key,
    required this.displayName,
    required this.displayHandle,
    required this.displayRole,
    required this.displayBio,
    required this.isVerified,
    required this.isSelf,
    required this.isDark,
    required this.activeAccent,
    required this.surfaceBg,
    required this.profile,
    required this.postsCount,
  });

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Container(
        color: surfaceBg,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    displayName,
                    style: AppTypography.heading2.copyWith(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                      color: isDark
                          ? AppColors.textPrimaryDark
                          : AppColors.textPrimaryLight,
                    ),
                  ),
                ),
                if (isVerified) ...[
                  const SizedBox(width: 6),
                  const VerifiedBadge(size: 18),
                ],
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  displayHandle,
                  style: AppTypography.body.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: isDark
                        ? AppColors.textMutedDark
                        : AppColors.textMutedLight,
                  ),
                ),
                if (displayRole.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.accentSurface(isDark),
                      borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                    ),
                    child: Text(
                      displayRole,
                      style: AppTypography.caption.copyWith(
                        fontSize: 12,
                        color: activeAccent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            if (displayBio.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                displayBio,
                style: AppTypography.body.copyWith(
                  fontSize: 14,
                  height: 1.5,
                  color: isDark
                      ? AppColors.textSecondaryDark
                      : AppColors.textPrimaryLight,
                ),
              ),
            ],
            if (profile != null) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (profile!.location != null && profile!.location!.isNotEmpty)
                    _MetaGlassChip(
                      icon: Icons.location_on_outlined,
                      label: profile!.location!,
                      isDark: isDark,
                    ),
                  if (profile!.website != null && profile!.website!.isNotEmpty)
                    _MetaGlassChip(
                      icon: Icons.link_rounded,
                      label: profile!.website!
                          .replaceAll(_profileWebsitePrefixRegex, ''),
                      isDark: isDark,
                      accentColor: activeAccent,
                      onTap: () {
                        final raw = profile!.website!.trim();
                        final withScheme =
                            _profileWebsitePrefixRegex.hasMatch(raw)
                                ? raw
                                : 'https://$raw';
                        final uri = Uri.tryParse(withScheme);
                        if (uri != null) {
                          launchUrl(uri, mode: LaunchMode.externalApplication);
                        }
                      },
                    ),
                  _MetaGlassChip(
                    icon: Icons.calendar_today_outlined,
                    label:
                        '${DateFormatter.formatShortDate(profile!.joinedDate)} dan a\'zo',
                    isDark: isDark,
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            Container(
              decoration: BoxDecoration(
                color: AppColors.cardSurface(isDark),
                borderRadius: BorderRadius.circular(AppTheme.radiusCard),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: _StatColumn(
                      label: 'Postlar',
                      value: '$postsCount',
                      isDark: isDark,
                    ),
                  ),
                  Expanded(
                    child: _StatColumn(
                      label: 'Munozaralar',
                      value: '${profile?.discussionsCount ?? 0}',
                      isDark: isDark,
                    ),
                  ),
                  Expanded(
                    child: _StatColumn(
                      label: 'Obunachilar',
                      value: '${profile?.followersCount ?? 0}',
                      isDark: isDark,
                    ),
                  ),
                  Expanded(
                    child: _StatColumn(
                      label: 'Obunalar',
                      value: '${profile?.followingCount ?? 0}',
                      isDark: isDark,
                    ),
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

class _StatColumn extends StatelessWidget {
  final String label;
  final String value;
  final bool isDark;

  const _StatColumn({
    required this.label,
    required this.value,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.heading3.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            fontFeatures: const [FontFeature.tabularFigures()],
            color:
                isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.caption.copyWith(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: isDark ? AppColors.textMutedDark : AppColors.textMutedLight,
          ),
        ),
      ],
    );
  }
}

class _MetaGlassChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isDark;
  final Color? accentColor;
  final VoidCallback? onTap;

  const _MetaGlassChip({
    required this.icon,
    required this.label,
    required this.isDark,
    this.accentColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final textColor = accentColor ??
        (isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight);
    final iconColor = accentColor ??
        (isDark ? AppColors.textMutedDark : AppColors.textMutedLight);

    final chip = Container(
      decoration: BoxDecoration(
        color: AppColors.inputSurface(isDark),
        borderRadius: BorderRadius.circular(AppTheme.radiusFull),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13.5, color: iconColor),
          const SizedBox(width: 5),
          Text(
            label,
            style: AppTypography.caption.copyWith(
              fontSize: 11.5,
              fontWeight: accentColor != null ? FontWeight.w600 : FontWeight.w500,
              color: textColor,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return chip;
    return GestureDetector(onTap: onTap, child: chip);
  }
}
