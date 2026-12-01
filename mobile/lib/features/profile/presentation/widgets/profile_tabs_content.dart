import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/date_formatter.dart';
import '../../../../core/utils/formatters.dart';
import '../../models/user_profile.dart';

export 'profile_info_section.dart';

class ProfileActivityTab extends StatelessWidget {
  final int totalViews;
  final int discussionsCount;
  final int savedCount;
  final bool isDark;

  const ProfileActivityTab({
    super.key,
    required this.totalViews,
    required this.discussionsCount,
    required this.savedCount,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final bottomClearance = MediaQuery.viewPaddingOf(context).bottom + 24;
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 12, 16, bottomClearance),
      children: [
        Container(
          decoration: BoxDecoration(
            color: AppColors.cardSurface(isDark),
            borderRadius: BorderRadius.circular(AppTheme.radiusCard),
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Oxirgi 30 kunlik faollik',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: isDark
                      ? AppColors.textPrimaryDark
                      : AppColors.textPrimaryLight,
                ),
              ),
              const SizedBox(height: 14),
              ProfileActivityRow(
                icon: Icons.visibility_outlined,
                label: 'Jami ko\'rishlar',
                value: NumberFormatter.compact(totalViews),
                isDark: isDark,
              ),
              const SizedBox(height: 10),
              ProfileActivityRow(
                icon: Icons.chat_bubble_outline_rounded,
                label: 'Bildirilgan munozaralar',
                value: '$discussionsCount',
                isDark: isDark,
              ),
              const SizedBox(height: 10),
              ProfileActivityRow(
                icon: Icons.bookmark_border_rounded,
                label: 'Saqlangan postlar',
                value: '$savedCount',
                isDark: isDark,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class ProfileAboutTab extends StatelessWidget {
  static final RegExp _websitePrefixRegex = RegExp(r'^https?://');

  final String displayName;
  final String displayHandle;
  final String displayRole;
  final String displayBio;
  final UserProfile? selfUser;
  final bool isDark;

  const ProfileAboutTab({
    super.key,
    required this.displayName,
    required this.displayHandle,
    required this.displayRole,
    required this.displayBio,
    required this.selfUser,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final bottomClearance = MediaQuery.viewPaddingOf(context).bottom + 24;
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 12, 16, bottomClearance),
      children: [
        Container(
          decoration: BoxDecoration(
            color: AppColors.cardSurface(isDark),
            borderRadius: BorderRadius.circular(AppTheme.radiusCard),
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Profil haqida',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: isDark
                      ? AppColors.textPrimaryDark
                      : AppColors.textPrimaryLight,
                ),
              ),
              const SizedBox(height: 14),
              ProfileActivityRow(
                icon: Icons.person_outline_rounded,
                label: 'Ism',
                value: displayName,
                isDark: isDark,
              ),
              const SizedBox(height: 10),
              ProfileActivityRow(
                icon: Icons.alternate_email_rounded,
                label: 'Username',
                value: displayHandle,
                isDark: isDark,
              ),
              const SizedBox(height: 10),
              ProfileActivityRow(
                icon: Icons.work_outline_rounded,
                label: 'Yo\'nalish',
                value: displayRole,
                isDark: isDark,
              ),
              if (selfUser?.location != null &&
                  selfUser!.location!.isNotEmpty) ...[
                const SizedBox(height: 10),
                ProfileActivityRow(
                  icon: Icons.location_on_outlined,
                  label: 'Manzil',
                  value: selfUser!.location!,
                  isDark: isDark,
                ),
              ],
              if (selfUser?.website != null &&
                  selfUser!.website!.isNotEmpty) ...[
                const SizedBox(height: 10),
                ProfileActivityRow(
                  icon: Icons.link_rounded,
                  label: 'Veb-sayt',
                  value:
                      selfUser!.website!.replaceAll(_websitePrefixRegex, ''),
                  isDark: isDark,
                ),
              ],
              if (selfUser != null) ...[
                const SizedBox(height: 10),
                ProfileActivityRow(
                  icon: Icons.calendar_today_outlined,
                  label: 'Qo\'shilgan sana',
                  value: DateFormatter.formatShortDate(selfUser!.joinedDate),
                  isDark: isDark,
                ),
              ],
              if (displayBio.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  displayBio,
                  style: AppTypography.body.copyWith(
                    fontSize: 13.5,
                    height: 1.5,
                    color: isDark
                        ? AppColors.textSecondaryDark
                        : AppColors.textSecondaryLight,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class ProfileActivityRow extends StatelessWidget {
  final IconData? icon;
  final String label;
  final String value;
  final bool isDark;

  const ProfileActivityRow({
    super.key,
    this.icon,
    required this.label,
    required this.value,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: AppColors.accentSurface(isDark),
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                ),
                child: Icon(
                  icon,
                  size: 15,
                  color: AppColors.accent(isDark),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: isDark
                    ? AppColors.textSecondaryDark
                    : AppColors.textSecondaryLight,
              ),
            ),
          ],
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
              color:
                  isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight,
            ),
          ),
        ),
      ],
    );
  }
}
