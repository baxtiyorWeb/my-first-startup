import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../auth/data/auth_controller.dart';
import '../../data/feed_controller.dart';
import '../../models/author.dart';
import '../../models/post.dart';
import 'discussion_bottom_sheet.dart';
import 'post_action_bar.dart';
import 'post_author_header.dart';
import 'post_media_section.dart';

export 'post_grid_card.dart';

class PostCard extends StatelessWidget {
  final Post post;
  final FeedController feedController;
  final AuthController authController;
  final VoidCallback? onPostTap;
  final ValueChanged<Author>? onAuthorTap;
  final ValueChanged<String>? onTagTap;

  const PostCard({
    super.key,
    required this.post,
    required this.feedController,
    required this.authController,
    this.onPostTap,
    this.onAuthorTap,
    this.onTagTap,
  });

  bool get _isOwnPost =>
      post.author.id == authController.currentUser.id ||
      post.author.handle == authController.currentUser.handle;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final resolved = feedController.resolvePost(post);
    final cleanContent = ContentUtils.stripHtml(resolved.content);
    final fallbackTags = resolved.tagItems.isEmpty
        ? ContentUtils.extractDisplayTags(
            explicitTags: resolved.tags,
            content: cleanContent,
            topic: resolved.topic,
            projectStage: resolved.projectStage,
          )
        : const <String>[];
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
        border: Border(
          top: BorderSide(color: borderColor, width: 1),
          bottom: BorderSide(color: borderColor, width: 1),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PostAuthorHeader(
              post: resolved,
              cleanContent: cleanContent,
              isOwnPost: _isOwnPost,
              isDark: isDark,
              feedController: feedController,
              authController: authController,
              onAuthorTap: onAuthorTap,
            ),
            GestureDetector(
              onTap: onPostTap,
              behavior: HitTestBehavior.opaque,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (resolved.title != null && resolved.title!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
                      child: Text(
                        resolved.title!,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          height: 1.3,
                          letterSpacing: -0.2,
                          color: isDark
                              ? AppColors.textPrimaryDark
                              : AppColors.textPrimaryLight,
                        ),
                      ),
                    ),
                  _ExpandablePostBody(
                    cleanContent: cleanContent,
                    isDark: isDark,
                  ),
                ],
              ),
            ),
            PostMediaSection(post: resolved, isDark: isDark),
            if (resolved.tagItems.isNotEmpty || fallbackTags.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: resolved.tagItems.isNotEmpty
                      ? resolved.tagItems
                          .map((t) => _TagPill(
                                label: '#${t.name}',
                                isDark: isDark,
                                onTap: onTagTap != null
                                    ? () => onTagTap!(t.slug)
                                    : null,
                              ))
                          .toList()
                      : fallbackTags
                          .map((tag) => _TagPill(
                                label: tag,
                                isDark: isDark,
                                onTap: onTagTap != null
                                    ? () => onTagTap!(
                                          tag.replaceFirst('#', ''),
                                        )
                                    : null,
                              ))
                          .toList(),
                ),
              ),
            const SizedBox(height: 10),
            Divider(color: borderColor, height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
              child: PostInlineActionBar(
                post: resolved,
                feedController: feedController,
                onCommentTap: () => DiscussionBottomSheet.show(
                  context,
                  post: resolved,
                  feedController: feedController,
                  currentAuthor: authController.currentAuthor,
                  apiClient: authController.apiClient,
                ),
              ),
            ),
            Container(
              height: 8,
              color: isDark ? AppColors.backgroundDark : AppColors.backgroundLight,
            ),
          ],
        ),
      ),
    );
  }
}

/// Isolated stateful text body so toggling "Ko'proq o'qish" rebuilds only the
/// text widget without touching PostAuthorHeader, PostMediaSection, or actions.
class _ExpandablePostBody extends StatefulWidget {
  final String cleanContent;
  final bool isDark;

  const _ExpandablePostBody({
    required this.cleanContent,
    required this.isDark,
  });

  @override
  State<_ExpandablePostBody> createState() => _ExpandablePostBodyState();
}

class _ExpandablePostBodyState extends State<_ExpandablePostBody> {
  bool _isExpanded = false;

  @override
  void didUpdateWidget(covariant _ExpandablePostBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cleanContent != widget.cleanContent && _isExpanded) {
      _isExpanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLongContent = widget.cleanContent.length > 200;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.cleanContent,
            maxLines: _isExpanded ? null : (isLongContent ? 4 : null),
            overflow: _isExpanded
                ? null
                : (isLongContent ? TextOverflow.ellipsis : null),
            style: TextStyle(
              fontSize: 13.5,
              height: 1.5,
              color: widget.isDark
                  ? AppColors.textSecondaryDark
                  : AppColors.textSecondaryLight,
            ),
          ),
          if (isLongContent)
            GestureDetector(
              onTap: () => setState(() => _isExpanded = !_isExpanded),
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _isExpanded ? 'Yashirish' : 'Ko\'proq o\'qish',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TagPill extends StatelessWidget {
  final String label;
  final bool isDark;
  final VoidCallback? onTap;

  const _TagPill({required this.label, required this.isDark, this.onTap});

  @override
  Widget build(BuildContext context) {
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: isDark
            ? AppColors.surfaceDarkElevated
            : AppColors.surfaceLightElevated,
        borderRadius: BorderRadius.circular(AppTheme.radiusFull),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: isDark
              ? AppColors.textSecondaryDark
              : AppColors.textSecondaryLight,
        ),
      ),
    );
    if (onTap == null) return pill;
    return GestureDetector(onTap: onTap, child: pill);
  }
}
