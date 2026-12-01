import 'package:material_ui/material_ui.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_qr_code.dart';

class ProfileQrSheet {
  static void show(
    BuildContext context, {
    required String displayName,
    required String cleanHandle,
    required bool isDark,
    required VoidCallback onCopyLink,
  }) {
    final profileUrl = ApiConstants.profileUrl(cleanHandle);
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final sheetDark = Theme.of(ctx).brightness == Brightness.dark;
        final handleColor = sheetDark
            ? AppColors.borderDarkElevated
            : AppColors.surfaceLightSubtle;

        return Material(
          color: sheetDark
              ? AppColors.surfaceDarkElevated
              : AppColors.surfaceLight,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(AppTheme.radiusXl),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: handleColor,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: AppQrCode(data: profileUrl, size: 176),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    displayName,
                    style: AppTypography.heading3.copyWith(
                      color: sheetDark
                          ? AppColors.textPrimaryDark
                          : AppColors.textPrimaryLight,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    profileUrl,
                    style: AppTypography.caption.copyWith(
                      color: sheetDark
                          ? AppColors.textMutedDark
                          : AppColors.textMutedLight,
                    ),
                  ),
                  const SizedBox(height: 18),
                  AppButton(
                    text: 'Havolani nusxalash',
                    icon: Icons.copy_rounded,
                    isFullWidth: true,
                    onPressed: () {
                      Navigator.pop(ctx);
                      onCopyLink();
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
