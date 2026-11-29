import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import 'formatted_text_editing_controller.dart';

class CreatePostFormatToolbar extends StatelessWidget {
  final FormattedTextEditingController controller;
  final bool isDark;

  const CreatePostFormatToolbar({
    super.key,
    required this.controller,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final bgColor = isDark
        ? AppColors.surfaceDarkSubtle
        : AppColors.surfaceLightElevated;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final iconColor =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;

    return Container(
      height: 42,
      decoration: BoxDecoration(
        color: bgColor,
        border: Border(
          top: BorderSide(color: borderColor, width: 0.8),
          bottom: BorderSide(color: borderColor, width: 0.8),
        ),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        physics: const BouncingScrollPhysics(),
        children: [
          _FormatTextButton(
            label: 'H2',
            tooltip: 'Sarlavha 2 (H2)',
            isDark: isDark,
            onPressed: () => controller.applyLinePrefix('## '),
          ),
          const SizedBox(width: 4),
          _FormatTextButton(
            label: 'H3',
            tooltip: 'Kichik sarlavha (H3)',
            isDark: isDark,
            onPressed: () => controller.applyLinePrefix('### '),
          ),
          const SizedBox(width: 4),
          _FormatIconButton(
            icon: Icons.format_bold_rounded,
            tooltip: 'Qalin (Bold)',
            iconColor: iconColor,
            isDark: isDark,
            onPressed: () => controller.applyFormat('**', '**'),
          ),
          const SizedBox(width: 4),
          _FormatIconButton(
            icon: Icons.format_italic_rounded,
            tooltip: 'Qiya (Italic)',
            iconColor: iconColor,
            isDark: isDark,
            onPressed: () => controller.applyFormat('*', '*'),
          ),
          const SizedBox(width: 4),
          _FormatIconButton(
            icon: Icons.format_quote_rounded,
            tooltip: 'Iqtibos (Quote)',
            iconColor: iconColor,
            isDark: isDark,
            onPressed: () => controller.applyLinePrefix('> '),
          ),
          const SizedBox(width: 4),
          _FormatIconButton(
            icon: Icons.format_list_bulleted_rounded,
            tooltip: 'Ro\'yxat (List)',
            iconColor: iconColor,
            isDark: isDark,
            onPressed: () => controller.applyLinePrefix('• '),
          ),
          const SizedBox(width: 4),
          _FormatIconButton(
            icon: Icons.code_rounded,
            tooltip: 'Kod (Code)',
            iconColor: iconColor,
            isDark: isDark,
            onPressed: () => controller.applyFormat('`', '`'),
          ),
          const SizedBox(width: 4),
          _FormatIconButton(
            icon: Icons.link_rounded,
            tooltip: 'Havola (Link)',
            iconColor: iconColor,
            isDark: isDark,
            onPressed: () => controller.insertLink(),
          ),
        ],
      ),
    );
  }
}

class _FormatIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color iconColor;
  final bool isDark;
  final VoidCallback onPressed;

  const _FormatIconButton({
    required this.icon,
    required this.tooltip,
    required this.iconColor,
    required this.isDark,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onPressed,
          child: Container(
            width: 34,
            height: 32,
            alignment: Alignment.center,
            child: Icon(icon, size: 19, color: iconColor),
          ),
        ),
      ),
    );
  }
}

class _FormatTextButton extends StatelessWidget {
  final String label;
  final String tooltip;
  final bool isDark;
  final VoidCallback onPressed;

  const _FormatTextButton({
    required this.label,
    required this.tooltip,
    required this.isDark,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onPressed,
          child: Container(
            width: 34,
            height: 32,
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: isDark
                    ? AppColors.textPrimaryDark
                    : AppColors.textPrimaryLight,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
