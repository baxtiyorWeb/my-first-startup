import 'package:material_ui/material_ui.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_qr_code.dart';
import '../../../../core/widgets/liquid_glass.dart';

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
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          MediaQuery.paddingOf(ctx).bottom + 24,
        ),
        child: LiquidGlassContainer(
          borderRadius: 24,
          blurSigma: 24,
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withAlpha(50)
                      : Colors.black.withAlpha(35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: isDark ? AppColors.borderDark : AppColors.borderLight,
                  ),
                ),
                child: AppQrCode(data: profileUrl, size: 176),
              ),
              const SizedBox(height: 14),
              Text(
                displayName,
                style: AppTypography.heading3.copyWith(
                  color: isDark
                      ? AppColors.textPrimaryDark
                      : AppColors.textPrimaryLight,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                profileUrl,
                style: AppTypography.caption.copyWith(
                  color:
                      isDark ? AppColors.textMutedDark : AppColors.textMutedLight,
                ),
              ),
              const SizedBox(height: 16),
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
      ),
    );
  }
}
