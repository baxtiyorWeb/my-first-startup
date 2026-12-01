import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';
import '../models/cheatsheet.dart';

class CheatSheetDetailScreen extends StatelessWidget {
  final CheatSheet sheet;

  const CheatSheetDetailScreen({super.key, required this.sheet});

  void _copyCommand(BuildContext context, String cmd) {
    Clipboard.setData(ClipboardData(text: cmd));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Nusxalandi: $cmd',
            style: const TextStyle(
              color: AppColors.onPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          duration: const Duration(seconds: 1),
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppColors.primary,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.accent(isDark);

    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(title: Text(sheet.title)),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          MediaQuery.viewPaddingOf(context).bottom + 24,
        ),
        physics: const BouncingScrollPhysics(),
        children: [
          Text(
            sheet.shortDescription,
            style: AppTypography.body.copyWith(
              color: isDark
                  ? AppColors.textSecondaryDark
                  : AppColors.textSecondaryLight,
            ),
          ),
          const SizedBox(height: 16),
          if (sheet.tips.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.accentSurface(isDark),
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.lightbulb_outline,
                        size: 18,
                        color: accent,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Professional Maslahatlar:',
                        style: AppTypography.subtitle.copyWith(
                          color: accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...sheet.tips.map(
                    (tip) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '• ',
                            style: TextStyle(color: accent),
                          ),
                          Expanded(
                            child: Text(
                              tip,
                              style: AppTypography.captionMedium.copyWith(
                                color: isDark
                                    ? AppColors.textPrimaryDark
                                    : AppColors.textPrimaryLight,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
          ],
          ...sheet.sections.map((section) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  section.title,
                  style: AppTypography.heading3.copyWith(
                    color: isDark
                        ? AppColors.textPrimaryDark
                        : AppColors.textPrimaryLight,
                  ),
                ),
                const SizedBox(height: 10),
                ...section.commands.map((cmd) {
                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: AppColors.cardSurface(isDark),
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Material(
                          color: isDark
                              ? AppColors.codeSurfaceDark
                              : AppColors.codeSurfaceLight,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(AppTheme.radiusMd),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            child: Row(
                            children: [
                              const Icon(
                                Icons.terminal,
                                size: 16,
                                color: AppColors.codeAccent,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: SelectableText(
                                  cmd.command,
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    color: AppColors.codeText,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              IconButton(
                                onPressed: () =>
                                    _copyCommand(context, cmd.command),
                                icon: const Icon(
                                  Icons.copy_rounded,
                                  size: 16,
                                  color: AppColors.textMutedDark,
                                ),
                                visualDensity: VisualDensity.compact,
                                tooltip: 'Nusxalash',
                              ),
                            ],
                          ),
                        ),
                      ),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            cmd.description,
                            style: AppTypography.body.copyWith(
                              color: isDark
                                  ? AppColors.textSecondaryDark
                                  : AppColors.textSecondaryLight,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 16),
              ],
            );
          }),
        ],
      ),
    );
  }
}
