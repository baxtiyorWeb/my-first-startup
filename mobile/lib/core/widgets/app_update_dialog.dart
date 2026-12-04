import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/app_update_service.dart';
import '../theme/app_colors.dart';

/// Displays a soft or mandatory in-app release announcement dialog.
class AppUpdateDialog extends StatelessWidget {
  static const Set<String> _allowedStoreHosts = {
    'play.google.com',
    'apps.apple.com',
    'geters.uz',
    'www.geters.uz',
  };

  final AppUpdateDecision decision;
  final VoidCallback onDismiss;
  final Future<void> Function(Uri uri)? onLaunchStore;

  const AppUpdateDialog({
    super.key,
    required this.decision,
    required this.onDismiss,
    this.onLaunchStore,
  });

  static Future<void> show(
    BuildContext context, {
    required AppUpdateDecision decision,
    required VoidCallback onDismiss,
  }) {
    final isForce = decision.urgency == AppUpdateUrgency.force;
    return showDialog<void>(
      context: context,
      barrierDismissible: !isForce,
      builder: (dialogContext) => AppUpdateDialog(
        decision: decision,
        onDismiss: () {
          onDismiss();
          Navigator.of(dialogContext).pop();
        },
      ),
    );
  }

  static Uri? resolveSafeStoreUri(String rawUrl) {
    final parsed = Uri.tryParse(rawUrl.trim());
    if (parsed == null || parsed.scheme.toLowerCase() != 'https') {
      return Uri.parse(AppReleaseInfo.defaultPlayStoreUrl);
    }
    if (!_allowedStoreHosts.contains(parsed.host.toLowerCase())) {
      return Uri.parse(AppReleaseInfo.defaultPlayStoreUrl);
    }
    return parsed;
  }

  Future<void> _openStore() async {
    final isIos = defaultTargetPlatform == TargetPlatform.iOS;
    final uri = resolveSafeStoreUri(
      decision.release.resolveStoreUrl(isIos: isIos),
    );
    if (uri == null) return;
    if (onLaunchStore != null) {
      await onLaunchStore!(uri);
      return;
    }
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // Ignore launcher failures on restricted devices.
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isForce = decision.urgency == AppUpdateUrgency.force;
    final accent = AppColors.accent(isDark);
    final accentBg = AppColors.accentSurface(isDark);
    final surface = isDark ? AppColors.surfaceDarkElevated : AppColors.surfaceLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight;
    final border = AppColors.hairline(isDark);

    final notesLines = decision.release.releaseNotes
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);

    return PopScope(
      canPop: !isForce,
      child: Dialog(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: border),
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: accentBg,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      Icons.rocket_launch_rounded,
                      color: accent,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          decision.release.title,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: accentBg,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'v${decision.currentVersion} → v${decision.release.latestVersion}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (notesLines.isNotEmpty) ...[
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: notesLines.map((line) {
                        final hasBullet =
                            line.startsWith('•') || line.startsWith('-');
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            hasBullet ? line : '• $line',
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.45,
                              color: textSecondary,
                            ),
                          ),
                        );
                      }).toList(growable: false),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  if (!isForce) ...[
                    Expanded(
                      child: TextButton(
                        onPressed: onDismiss,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          'Keyinroq',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: textSecondary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    flex: isForce ? 1 : 2,
                    child: FilledButton(
                      onPressed: _openStore,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.onPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text(
                        'Yangilash',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
