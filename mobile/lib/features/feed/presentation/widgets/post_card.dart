import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../core/rich_text/rich_text_document.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/app_rich_content_view.dart';
import '../../../auth/data/auth_controller.dart';
import '../../data/feed_controller.dart';
import '../../models/author.dart';
import '../../models/post.dart';
import 'discussion_bottom_sheet.dart';
import 'post_action_bar.dart';
import 'post_author_header.dart';
import 'post_media_section.dart';

export 'post_grid_card.dart';

class PostCard extends StatefulWidget {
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

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> {
  String? _cachedContent;
  RichTextDocument? _cachedContentDoc;
  List<String>? _cachedTags;
  int _cachedTagItemsLen = -1;
  String? _cachedTopic;
  String? _cachedStage;
  RichTextDocument? _resolvedDoc;
  late String _cleanContent;
  late List<String> _fallbackTags;

  bool get _isOwnPost =>
      widget.post.author.id == widget.authController.currentUser.id ||
      widget.post.author.handle == widget.authController.currentUser.handle;

  void _syncDerivedText(Post resolved) {
    if (_cachedContent != resolved.content ||
        !identical(_cachedContentDoc, resolved.contentDoc)) {
      _cachedContent = resolved.content;
      _cachedContentDoc = resolved.contentDoc;
      final doc = resolved.contentDoc ??
          RichTextDocument.fromHtml(resolved.content);
      _resolvedDoc = doc;
      final plain = doc.toPlainText();
      _cleanContent = plain.isNotEmpty
          ? plain
          : ContentUtils.stripHtml(resolved.content);
      _cachedTopic = null; // Force fallback tag check if content changed.
    }
    if (resolved.tagItems.isNotEmpty) {
      _fallbackTags = const <String>[];
      _cachedTagItemsLen = resolved.tagItems.length;
      return;
    }
    if (_cachedTagItemsLen != 0 ||
        !identical(_cachedTags, resolved.tags) ||
        _cachedTopic != resolved.topic ||
        _cachedStage != resolved.projectStage) {
      _cachedTagItemsLen = 0;
      _cachedTags = resolved.tags;
      _cachedTopic = resolved.topic;
      _cachedStage = resolved.projectStage;
      _fallbackTags = ContentUtils.extractDisplayTags(
        explicitTags: resolved.tags,
        content: _cleanContent,
        topic: resolved.topic,
        projectStage: resolved.projectStage,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final resolved = widget.feedController.resolvePost(widget.post);
    _syncDerivedText(resolved);
    final cleanContent = _cleanContent;
    final fallbackTags = _fallbackTags;
    final hairline = AppColors.hairline(isDark);

    return ColoredBox(
      color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 6),
          PostAuthorHeader(
            post: resolved,
            cleanContent: cleanContent,
            isOwnPost: _isOwnPost,
            isDark: isDark,
            feedController: widget.feedController,
            authController: widget.authController,
            onAuthorTap: widget.onAuthorTap,
          ),
          GestureDetector(
            onTap: widget.onPostTap,
            behavior: HitTestBehavior.opaque,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (resolved.title != null && resolved.title!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                    child: Text(
                      resolved.title!,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        height: 1.28,
                        letterSpacing: -0.25,
                        color: isDark
                            ? AppColors.textPrimaryDark
                            : AppColors.textPrimaryLight,
                      ),
                    ),
                  ),
                _ExpandablePostBody(
                  rawContent: resolved.content,
                  contentDoc: _resolvedDoc,
                  cleanContent: cleanContent,
                  isDark: isDark,
                ),
              ],
            ),
          ),
          PostMediaSection(post: resolved, isDark: isDark),
          if (resolved.tagItems.isNotEmpty || fallbackTags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: resolved.tagItems.isNotEmpty
                    ? resolved.tagItems
                        .map((t) => _TagPill(
                              label: '#${t.name}',
                              isDark: isDark,
                              onTap: widget.onTagTap != null
                                  ? () => widget.onTagTap!(t.slug)
                                  : null,
                            ))
                        .toList(growable: false)
                    : fallbackTags
                        .map((tag) => _TagPill(
                              label: tag,
                              isDark: isDark,
                              onTap: widget.onTagTap != null
                                  ? () => widget.onTagTap!(
                                        tag.replaceFirst('#', ''),
                                      )
                                  : null,
                            ))
                        .toList(growable: false),
              ),
            ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
            child: PostInlineActionBar(
              post: resolved,
              feedController: widget.feedController,
              onCommentTap: () => DiscussionBottomSheet.show(
                context,
                post: resolved,
                feedController: widget.feedController,
                currentAuthor: widget.authController.currentAuthor,
                apiClient: widget.authController.apiClient,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Divider(
              height: 1,
              thickness: AppSizes.borderHairline,
              color: hairline,
            ),
          ),
        ],
      ),
    );
  }
}

/// Isolated stateful text body so toggling "Ko'proq o'qish" rebuilds only the
/// text widget without touching PostAuthorHeader, PostMediaSection, or actions.
class _ExpandablePostBody extends StatefulWidget {
  final String rawContent;
  final RichTextDocument? contentDoc;
  final String cleanContent;
  final bool isDark;

  const _ExpandablePostBody({
    required this.rawContent,
    this.contentDoc,
    required this.cleanContent,
    required this.isDark,
  });

  @override
  State<_ExpandablePostBody> createState() => _ExpandablePostBodyState();
}

class _ExpandablePostBodyState extends State<_ExpandablePostBody> {
  bool _isExpanded = false;
  final List<TapGestureRecognizer> _recognizers = [];
  String? _cachedRaw;
  RichTextDocument? _cachedDoc;
  bool? _cachedDark;
  List<InlineSpan>? _cachedSpans;

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  @override
  void didUpdateWidget(covariant _ExpandablePostBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rawContent != widget.rawContent ||
        !identical(oldWidget.contentDoc, widget.contentDoc) ||
        oldWidget.cleanContent != widget.cleanContent) {
      _isExpanded = false;
      _cachedSpans = null;
    } else if (oldWidget.isDark != widget.isDark) {
      _cachedSpans = null;
    }
  }

  List<InlineSpan> _resolveSpans(TextStyle baseStyle) {
    if (_cachedSpans != null &&
        _cachedRaw == widget.rawContent &&
        identical(_cachedDoc, widget.contentDoc) &&
        _cachedDark == widget.isDark) {
      return _cachedSpans!;
    }
    _disposeRecognizers();
    _cachedRaw = widget.rawContent;
    _cachedDoc = widget.contentDoc;
    _cachedDark = widget.isDark;

    final doc = widget.contentDoc ?? RichTextDocument.fromHtml(widget.rawContent);
    final spans = RichInlineTextHelper.buildDocumentPreviewSpans(
      doc: doc,
      baseStyle: baseStyle,
      isDark: widget.isDark,
      recognizersOut: _recognizers,
    );
    _cachedSpans = spans.isNotEmpty
        ? spans
        : (widget.cleanContent.isNotEmpty
            ? <InlineSpan>[TextSpan(text: widget.cleanContent, style: baseStyle)]
            : const <InlineSpan>[]);
    return _cachedSpans!;
  }

  @override
  Widget build(BuildContext context) {
    final isLongContent = widget.cleanContent.length > 200;
    final baseStyle = TextStyle(
      fontSize: 14.5,
      height: 1.48,
      color: widget.isDark
          ? AppColors.textSecondaryDark
          : AppColors.textPrimaryLight,
    );
    final spans = _resolveSpans(baseStyle);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(children: spans, style: baseStyle),
            maxLines: _isExpanded ? null : (isLongContent ? 4 : null),
            overflow: _isExpanded
                ? null
                : (isLongContent ? TextOverflow.ellipsis : null),
          ),
          if (isLongContent)
            GestureDetector(
              onTap: () => setState(() => _isExpanded = !_isExpanded),
              child: Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  _isExpanded ? 'Yashirish' : 'Ko\'proq o\'qish',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.accent(widget.isDark),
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
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.accentSurface(isDark),
        borderRadius: BorderRadius.circular(AppTheme.radiusFull),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppColors.accent(isDark),
        ),
      ),
    );
    if (onTap == null) return pill;
    return GestureDetector(onTap: onTap, child: pill);
  }
}
