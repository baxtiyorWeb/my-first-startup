import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_avatar.dart';

/// Borderless inline feed composer calibrated 1:1 to the Light & Dark
/// reference mockups: clean pill prompt on canvas + circular send button +
/// four streamlined media/content shortcuts underneath.
class CreatePostComposerBar extends StatelessWidget {
  final String userName;
  final String? userAvatarUrl;
  final VoidCallback onTap;
  final VoidCallback onMediaTap;
  final VoidCallback? onVideoTap;

  const CreatePostComposerBar({
    super.key,
    required this.userName,
    this.userAvatarUrl,
    required this.onTap,
    required this.onMediaTap,
    this.onVideoTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sendBtnColor = isDark ? AppColors.primary : AppColors.slateAccent;
    final inputBg = AppColors.inputSurface(isDark);
    final hairline = AppColors.hairline(isDark);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Column(
            children: [
              Row(
                children: [
                  AppAvatar(
                    name: userName,
                    imageUrl: userAvatarUrl,
                    size: 40,
                    isOnline: true,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Material(
                      color: inputBg,
                      borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: onTap,
                        borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                        child: Container(
                          height: 44,
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Nima haqida ulashmoqchisiz?',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              color: isDark
                                  ? AppColors.textMutedDark
                                  : AppColors.textMutedLight,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Material(
                    color: sendBtnColor,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onTap,
                      customBorder: const CircleBorder(),
                      child: const SizedBox(
                        width: 42,
                        height: 42,
                        child: Center(
                          child: Icon(
                            Icons.send_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _ComposerAction(
                    icon: Icons.image_outlined,
                    label: 'Rasm',
                    onTap: onMediaTap,
                    isDark: isDark,
                  ),
                  _VerticalSep(color: hairline),
                  _ComposerAction(
                    icon: Icons.play_circle_outline_rounded,
                    label: 'Video',
                    onTap: onVideoTap ?? onTap,
                    isDark: isDark,
                  ),
                  _VerticalSep(color: hairline),
                  _ComposerAction(
                    icon: Icons.edit_note_rounded,
                    label: 'Fikr',
                    onTap: onTap,
                    isDark: isDark,
                  ),
                  _VerticalSep(color: hairline),
                  _ComposerAction(
                    icon: Icons.rocket_launch_outlined,
                    label: 'Loyiha',
                    onTap: onTap,
                    isDark: isDark,
                  ),
                ],
              ),
            ],
          ),
        ),
        Divider(
          height: 1,
          thickness: AppSizes.borderHairline,
          color: hairline,
        ),
      ],
    );
  }
}

class _ComposerAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isDark;

  const _ComposerAction({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final color =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight;

    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 17, color: color),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VerticalSep extends StatelessWidget {
  final Color color;
  const _VerticalSep({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 0.8,
      height: 14,
      color: color,
    );
  }
}
