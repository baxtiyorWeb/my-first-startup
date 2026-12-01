import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/app_avatar.dart';
import '../../../../core/widgets/verified_badge.dart';
import '../../data/feed_controller.dart';
import '../../models/post.dart';

class PostGridCard extends StatefulWidget {
  final Post post;
  final FeedController feedController;
  final VoidCallback onTap;

  const PostGridCard({
    super.key,
    required this.post,
    required this.feedController,
    required this.onTap,
  });

  @override
  State<PostGridCard> createState() => _PostGridCardState();
}

class _PostGridCardState extends State<PostGridCard> {
  String? _cachedRawContent;
  late String _cleanContent;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final resolved = widget.feedController.resolvePost(widget.post);
    if (_cachedRawContent != resolved.content) {
      _cachedRawContent = resolved.content;
      _cleanContent = ContentUtils.stripHtml(resolved.content);
    }
    final muted = isDark ? AppColors.textMutedDark : AppColors.textMutedLight;

    return GestureDetector(
      onTap: widget.onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.cardSurface(isDark),
          borderRadius: BorderRadius.circular(AppTheme.radiusCard),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppAvatar(
                  imageUrl: resolved.author.avatarUrl,
                  name: resolved.author.name,
                  size: 26,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    resolved.author.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      color: isDark
                          ? AppColors.textPrimaryDark
                          : AppColors.textPrimaryLight,
                    ),
                  ),
                ),
                if (resolved.author.verified) const VerifiedBadge(size: 13),
              ],
            ),
            const SizedBox(height: 8),
            if (resolved.title != null)
              Text(
                resolved.title!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  height: 1.25,
                  color: isDark
                      ? AppColors.textPrimaryDark
                      : AppColors.textPrimaryLight,
                ),
              ),
            const SizedBox(height: 4),
            Expanded(
              child: Text(
                _cleanContent,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.4,
                  color: isDark
                      ? AppColors.textSecondaryDark
                      : AppColors.textSecondaryLight,
                ),
              ),
            ),
            ValueListenableBuilder(
              valueListenable:
                  widget.feedController.actionController.notifierFor(widget.post.id),
              builder: (context, _, _) {
                final latest = widget.feedController.resolvePost(widget.post);
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    GestureDetector(
                      onTap: () => widget.feedController.toggleLike(latest.id),
                      behavior: HitTestBehavior.opaque,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Icon(
                              latest.isLiked
                                  ? Icons.favorite
                                  : Icons.favorite_border,
                              size: 14,
                              color: latest.isLiked ? AppColors.like : muted,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${latest.likesCount}',
                              style: TextStyle(
                                fontSize: 11,
                                color: latest.isLiked ? AppColors.like : muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Icon(
                          Icons.chat_bubble_outline,
                          size: 13,
                          color: muted,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${latest.commentsCount}',
                          style: TextStyle(
                            fontSize: 11,
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
