import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// Descriptor for a single row inside [ChatMessageActionOverlay].
class ChatActionItem {
  final String id;
  final String label;
  final IconData icon;
  final bool isDanger;
  final bool dividerBefore;

  const ChatActionItem({
    required this.id,
    required this.label,
    required this.icon,
    this.isDanger = false,
    this.dividerBefore = false,
  });
}

/// Outcome returned by [ChatMessageActionOverlay.show].
class ChatActionResult {
  final String? emoji;
  final String? actionId;

  const ChatActionResult({this.emoji, this.actionId});
}

/// Telegram-style floating message overlay: quick emoji reaction pill bar,
/// highlighted preview of the selected message, and compact Geters action card.
///
/// Uses GPU-composited fade + scale transitions without full-screen
/// BackdropFilter so entry-level Android devices stay smooth.
class ChatMessageActionOverlay {
  static const List<BoxShadow> _lightShadows = [
    BoxShadow(
      color: Color(0x1C0F172A),
      blurRadius: 26,
      offset: Offset(0, 12),
    ),
  ];

  static const List<BoxShadow> _darkShadows = [
    BoxShadow(
      color: Color(0x52000000),
      blurRadius: 30,
      offset: Offset(0, 14),
    ),
  ];

  static Future<ChatActionResult?> show(
    BuildContext context, {
    BuildContext? anchorContext,
    required bool isMine,
    required String previewText,
    String? previewSender,
    String? previewTime,
    List<String> quickReactions = const ['👍', '❤️', '🔥', '😂', '😮', '😢'],
    Set<String> activeReactions = const <String>{},
    required List<ChatActionItem> actions,
  }) {
    HapticFeedback.selectionClick();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final overlayBox =
        Navigator.of(context).overlay?.context.findRenderObject() as RenderBox?;
    final screenSize = overlayBox?.size ?? MediaQuery.sizeOf(context);
    final viewPadding = MediaQuery.viewPaddingOf(context);

    Rect? anchorRect;
    if (anchorContext != null && anchorContext.mounted) {
      final ro = anchorContext.findRenderObject();
      if (ro is RenderBox && ro.hasSize) {
        final offset = overlayBox != null
            ? ro.localToGlobal(Offset.zero, ancestor: overlayBox)
            : ro.localToGlobal(Offset.zero);
        anchorRect = offset & ro.size;
      }
    }

    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    const double menuWidth = 228.0;
    const double horizontalMargin = 14.0;
    final availableHeight =
        (screenSize.height - viewPadding.top - viewPadding.bottom - 24.0)
            .clamp(220.0, screenSize.height);

    // Estimate total floating column height so it stays inside the viewport.
    final reactionHeight = quickReactions.isNotEmpty ? 52.0 : 0.0;
    final previewLines =
        (previewText.length / 30).ceil().clamp(1, 3) +
        ((previewSender != null && previewSender.isNotEmpty) ? 1 : 0);
    final previewHeight = (26.0 + previewLines * 18.0).clamp(46.0, 118.0);
    final dividerCount = actions.where((a) => a.dividerBefore).length;
    final menuHeight = actions.length * 43.0 + dividerCount * 1.0 + 12.0;
    final estimatedTotalHeight = math.min(
      availableHeight,
      reactionHeight + previewHeight + menuHeight + 16.0,
    );

    final minTop = viewPadding.top + 12.0;
    final maxTop =
        (screenSize.height - viewPadding.bottom - estimatedTotalHeight - 12.0)
            .clamp(minTop, screenSize.height - 64.0);

    final double preferredTop = anchorRect != null
        ? anchorRect.top - (quickReactions.isNotEmpty ? 56.0 : 8.0)
        : (screenSize.height - estimatedTotalHeight) * 0.45;
    final double resolvedTop = preferredTop.clamp(minTop, maxTop);

    return showGeneralDialog<ChatActionResult>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Menyuni yopish',
      barrierColor: Colors.black.withValues(alpha: isDarkMode ? 0.58 : 0.34),
      transitionDuration: disableAnimations
          ? Duration.zero
          : const Duration(milliseconds: 185),
      pageBuilder: (ctx, animation, _) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final cardBg = isDark ? AppColors.surfaceDarkElevated : Colors.white;
        final shadows = isDark ? _darkShadows : _lightShadows;
        final dividerColor = AppColors.hairline(isDark);
        final accent = AppColors.accent(isDark);
        final maxPreviewWidth =
            math.min(screenSize.width * 0.74, screenSize.width - 28.0);

        final alignment =
            isMine ? Alignment.centerRight : Alignment.centerLeft;

        final reactionBar = quickReactions.isEmpty
            ? null
            : Container(
                constraints: BoxConstraints(
                  maxWidth: screenSize.width - horizontalMargin * 2,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: shadows,
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: quickReactions.map((emoji) {
                      final isActive = activeReactions.contains(emoji);
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1.5),
                        child: Material(
                          color: isActive
                              ? AppColors.accentSurface(isDark)
                              : Colors.transparent,
                          shape: const CircleBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              Navigator.of(ctx).pop(
                                ChatActionResult(emoji: emoji),
                              );
                            },
                            child: SizedBox(
                              width: 38,
                              height: 38,
                              child: Center(
                                child: Text(
                                  emoji,
                                  style: const TextStyle(fontSize: 21),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(growable: false),
                  ),
                ),
              );

        final previewBubbleBg = isMine
            ? (isDark ? AppColors.primary : AppColors.primaryActive)
            : cardBg;
        final previewPrimaryText = isMine
            ? Colors.white
            : (isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight);
        final previewMetaColor = isMine
            ? Colors.white.withAlpha(205)
            : (isDark ? AppColors.textMutedDark : AppColors.textMutedLight);

        final previewBubble = ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxPreviewWidth),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: previewBubbleBg,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(18),
                topRight: const Radius.circular(18),
                bottomLeft: Radius.circular(isMine ? 18 : 6),
                bottomRight: Radius.circular(isMine ? 6 : 18),
              ),
              boxShadow: shadows,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (previewSender != null &&
                    previewSender.trim().isNotEmpty &&
                    !isMine) ...[
                  Text(
                    previewSender,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  previewText.trim().isEmpty ? 'Ilova' : previewText.trim(),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.38,
                    color: previewPrimaryText,
                  ),
                ),
                if (previewTime != null && previewTime.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    previewTime,
                    style: TextStyle(
                      fontSize: 10,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: previewMetaColor,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );

        final menuCard = Container(
          width: menuWidth,
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(18),
            boxShadow: shadows,
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final item in actions) ...[
                    if (item.dividerBefore)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 2,
                        ),
                        child: Divider(
                          height: 1,
                          thickness: 0.6,
                          color: dividerColor,
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          Navigator.of(ctx).pop(
                            ChatActionResult(actionId: item.id),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                item.icon,
                                size: 18,
                                color: item.isDanger
                                    ? AppColors.danger
                                    : (isDark
                                        ? AppColors.textPrimaryDark
                                        : AppColors.textPrimaryLight),
                              ),
                              const SizedBox(width: 11),
                              Expanded(
                                child: Text(
                                  item.label,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w500,
                                    color: item.isDanger
                                        ? AppColors.danger
                                        : (isDark
                                            ? AppColors.textPrimaryDark
                                            : AppColors.textPrimaryLight),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );

        final content = Material(
          type: MaterialType.transparency,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: availableHeight),
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                crossAxisAlignment:
                    isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (reactionBar != null) ...[
                    reactionBar,
                    const SizedBox(height: 8),
                  ],
                  previewBubble,
                  const SizedBox(height: 8),
                  menuCard,
                ],
              ),
            ),
          ),
        );

        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => Navigator.of(ctx).maybePop(),
              ),
            ),
            Positioned(
              top: resolvedTop,
              left: isMine ? null : horizontalMargin,
              right: isMine ? horizontalMargin : null,
              child: disableAnimations
                  ? content
                  : FadeTransition(
                      opacity: CurvedAnimation(
                        parent: animation,
                        curve: Curves.easeOutCubic,
                        reverseCurve: Curves.easeInCubic,
                      ),
                      child: ScaleTransition(
                        alignment: alignment,
                        scale: Tween<double>(begin: 0.90, end: 1.0).animate(
                          CurvedAnimation(
                            parent: animation,
                            curve: Curves.easeOutCubic,
                            reverseCurve: Curves.easeInCubic,
                          ),
                        ),
                        child: content,
                      ),
                    ),
            ),
          ],
        );
      },
      transitionBuilder: (_, _, _, child) => child,
    );
  }
}
