import 'package:material_ui/material_ui.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/app_avatar.dart';
import '../../../../core/widgets/keyboard_inset_padding.dart';
import '../../../../core/widgets/report_bottom_sheet.dart';
import '../../../../core/widgets/verified_badge.dart';
import '../../data/feed_controller.dart';
import '../../models/author.dart';
import '../../models/comment.dart';
import '../../models/post.dart';
import 'comment_thread_widget.dart';

class DiscussionBottomSheet extends StatefulWidget {
  final Post post;
  final FeedController feedController;
  final Author currentAuthor;
  final ApiClient? apiClient;

  const DiscussionBottomSheet({
    super.key,
    required this.post,
    required this.feedController,
    required this.currentAuthor,
    this.apiClient,
  });

  static Future<void> show(
    BuildContext context, {
    required Post post,
    required FeedController feedController,
    required Author currentAuthor,
    ApiClient? apiClient,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DiscussionBottomSheet(
        post: post,
        feedController: feedController,
        currentAuthor: currentAuthor,
        apiClient: apiClient,
      ),
    );
  }

  @override
  State<DiscussionBottomSheet> createState() => _DiscussionBottomSheetState();
}

class _DiscussionBottomSheetState extends State<DiscussionBottomSheet> {
  final TextEditingController _commentController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final ValueNotifier<Comment?> _replyingToNotifier = ValueNotifier<Comment?>(null);
  final ValueNotifier<bool> _isSendingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<List<Comment>> _commentsNotifier =
      ValueNotifier<List<Comment>>(const []);
  final ValueNotifier<bool> _isLoadingNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<String?> _loadErrorNotifier = ValueNotifier<String?>(null);
  final Set<String> _likingCommentIds = <String>{};

  late final String _previewText =
      widget.post.title ?? ContentUtils.excerpt(widget.post.content);

  @override
  void initState() {
    super.initState();
    _loadComments();
    widget.feedController.recordView(widget.post.id);
  }

  @override
  void dispose() {
    _commentController.dispose();
    _focusNode.dispose();
    _replyingToNotifier.dispose();
    _isSendingNotifier.dispose();
    _commentsNotifier.dispose();
    _isLoadingNotifier.dispose();
    _loadErrorNotifier.dispose();
    super.dispose();
  }

  Future<void> _loadComments({bool silent = false}) async {
    if (!silent) {
      _isLoadingNotifier.value = true;
      _loadErrorNotifier.value = null;
    }
    try {
      final results =
          await widget.feedController.repository.getComments(widget.post.id);
      if (mounted) {
        _commentsNotifier.value = results;
        _isLoadingNotifier.value = false;
        _loadErrorNotifier.value = null;
      }
    } catch (e) {
      if (mounted) {
        _isLoadingNotifier.value = false;
        if (!silent) {
          _loadErrorNotifier.value = 'Izohlarni yuklab bo\'lmadi';
        }
      }
    }
  }

  Future<void> _handleSend() async {
    final text = _commentController.text.trim();
    if (text.isEmpty || _isSendingNotifier.value) return;
    _isSendingNotifier.value = true;
    try {
      await widget.feedController.repository.addComment(
        widget.post.id,
        widget.currentAuthor,
        text,
        parentId: _replyingToNotifier.value?.id,
      );
      widget.feedController.incrementCommentCount(widget.post.id);
      _commentController.clear();
      _replyingToNotifier.value = null;
      _focusNode.unfocus();
      await _loadComments(silent: true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Izohni yuborib bo\'lmadi: $e'),
              behavior: SnackBarBehavior.floating,
            ),
          );
      }
    } finally {
      if (mounted) _isSendingNotifier.value = false;
    }
  }

  List<Comment> _toggleLikeInTree(List<Comment> list, String targetId) {
    return list.map((c) {
      if (c.id == targetId) {
        final nextLiked = !c.isLiked;
        final nextCount = nextLiked
            ? c.likesCount + 1
            : (c.likesCount > 0 ? c.likesCount - 1 : 0);
        return Comment(
          id: c.id,
          postId: c.postId,
          author: c.author,
          content: c.content,
          createdAt: c.createdAt,
          likesCount: nextCount,
          isLiked: nextLiked,
          replies: c.replies,
        );
      }
      if (c.replies.isNotEmpty) {
        final updatedReplies = _toggleLikeInTree(c.replies, targetId);
        if (!identical(updatedReplies, c.replies)) {
          return Comment(
            id: c.id,
            postId: c.postId,
            author: c.author,
            content: c.content,
            createdAt: c.createdAt,
            likesCount: c.likesCount,
            isLiked: c.isLiked,
            replies: updatedReplies,
          );
        }
      }
      return c;
    }).toList(growable: false);
  }

  Future<void> _handleCommentLike(Comment c) async {
    if (!_likingCommentIds.add(c.id)) return;
    _commentsNotifier.value = _toggleLikeInTree(_commentsNotifier.value, c.id);
    try {
      await widget.feedController.repository.toggleCommentLike(widget.post.id, c.id);
    } catch (_) {
      if (mounted) {
        _commentsNotifier.value =
            _toggleLikeInTree(_commentsNotifier.value, c.id);
      }
    } finally {
      _likingCommentIds.remove(c.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final maxHeight = screenHeight * 0.88;
    final showPreview = screenHeight >= 520;
    final hairline = AppColors.hairline(isDark);
    final handleColor = isDark
        ? AppColors.borderDarkElevated
        : AppColors.surfaceLightSubtle;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Material(
        color: isDark ? AppColors.surfaceDarkElevated : AppColors.surfaceLight,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppTheme.radiusXl),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 6),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: handleColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Munozaralar',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? AppColors.textPrimaryDark
                                : AppColors.textPrimaryLight,
                          ),
                        ),
                        ValueListenableBuilder<List<Comment>>(
                          valueListenable: _commentsNotifier,
                          builder: (context, comments, _) {
                            return Text(
                              '${comments.length} ta asosiy fikr',
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark
                                    ? AppColors.textMutedDark
                                    : AppColors.textSecondaryLight,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 20),
                    color: isDark
                        ? AppColors.textMutedDark
                        : AppColors.textSecondaryLight,
                  ),
                ],
              ),
            ),
            Divider(color: hairline, height: 1),
            if (showPreview)
              Container(
                padding: const EdgeInsets.all(14),
                color: AppColors.inputSurface(isDark),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppAvatar(
                      imageUrl: widget.post.author.avatarUrl,
                      name: widget.post.author.name,
                      size: 30,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                widget.post.author.name,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: isDark
                                      ? AppColors.textPrimaryDark
                                      : AppColors.textPrimaryLight,
                                ),
                              ),
                              if (widget.post.author.verified) ...[
                                const SizedBox(width: 4),
                                const VerifiedBadge(size: 13),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _previewText,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark
                                  ? AppColors.textSecondaryDark
                                  : AppColors.textSecondaryLight,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: ListenableBuilder(
                listenable: Listenable.merge([
                  _isLoadingNotifier,
                  _loadErrorNotifier,
                  _commentsNotifier,
                ]),
                builder: (context, _) {
                  if (_isLoadingNotifier.value) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final loadError = _loadErrorNotifier.value;
                  if (loadError != null) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            loadError,
                            style: TextStyle(
                              color: isDark
                                  ? AppColors.textMutedDark
                                  : AppColors.textMutedLight,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextButton(
                            onPressed: _loadComments,
                            child: const Text('Qayta urinish'),
                          ),
                        ],
                      ),
                    );
                  }
                  final comments = _commentsNotifier.value;
                  if (comments.isEmpty) {
                    return Center(
                      child: Text(
                        'Hozircha izohlar yo\'q.\nBirinchi bo\'lib fikr bildiring!',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: isDark
                              ? AppColors.textMutedDark
                              : AppColors.textMutedLight,
                          fontSize: 13,
                        ),
                      ),
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.all(16),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    physics: const BouncingScrollPhysics(),
                    addAutomaticKeepAlives: false,
                    itemCount: comments.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 16),
                    itemBuilder: (context, index) {
                      final comment = comments[index];
                      return CommentThreadItem(
                        key: ValueKey('comment_${comment.id}'),
                        comment: comment,
                        onReplyTap: (c) {
                          _replyingToNotifier.value = c;
                          _focusNode.requestFocus();
                        },
                        onLikeTap: _handleCommentLike,
                        onReportTap: (c) => ReportBottomSheet.show(
                          context,
                          targetId: c.id,
                          targetType: 'comment',
                          authorName: c.author.name,
                          snippet: ContentUtils.excerpt(
                            c.content,
                            maxLength: 80,
                          ),
                          apiClient: widget.apiClient,
                        ),
                      );
                    },
                  );
                },
              ),
            ),
              KeyboardInsetPadding(
                includeBottomSafeArea: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ValueListenableBuilder<Comment?>(
                      valueListenable: _replyingToNotifier,
                      builder: (context, replyingTo, _) {
                        if (replyingTo == null) {
                          return const SizedBox.shrink();
                        }
                        return Material(
                          color: isDark
                              ? AppColors.primarySurfaceDark
                              : AppColors.primarySurface,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.reply,
                                  size: 16,
                                  color: AppColors.primary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${replyingTo.author.name} ga javob yozilmoqda',
                                    style: const TextStyle(
                                      color: AppColors.primary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  onPressed: () =>
                                      _replyingToNotifier.value = null,
                                  icon: const Icon(
                                    Icons.close,
                                    size: 18,
                                    color: AppColors.primary,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  constraints: const BoxConstraints(
                                    minWidth: 36,
                                    minHeight: 36,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    Container(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppColors.surfaceDarkElevated
                            : AppColors.surfaceLight,
                        border: Border(
                          top: BorderSide(
                            color: hairline,
                            width: AppSizes.borderHairline,
                          ),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: AppAvatar(
                              name: widget.currentAuthor.name,
                              imageUrl: widget.currentAuthor.avatarUrl,
                              size: 36,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Container(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 16),
                              decoration: BoxDecoration(
                                color: AppColors.inputSurface(isDark),
                                borderRadius:
                                    BorderRadius.circular(AppTheme.radiusFull),
                              ),
                              child: ValueListenableBuilder<Comment?>(
                                valueListenable: _replyingToNotifier,
                                builder: (context, replyingTo, _) {
                                  return TextField(
                                    controller: _commentController,
                                    focusNode: _focusNode,
                                    minLines: 1,
                                    maxLines: 4,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      color: isDark
                                          ? AppColors.textPrimaryDark
                                          : AppColors.textPrimaryLight,
                                    ),
                                    decoration: InputDecoration(
                                      hintText: replyingTo != null
                                          ? 'Javobingiz...'
                                          : 'Fikr bildiring...',
                                      filled: false,
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      isDense: true,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        vertical: 10,
                                      ),
                                    ),
                                    textInputAction: TextInputAction.send,
                                    onSubmitted: (_) => _handleSend(),
                                  );
                                },
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ValueListenableBuilder<TextEditingValue>(
                            valueListenable: _commentController,
                            builder: (context, value, _) {
                              return ValueListenableBuilder<bool>(
                                valueListenable: _isSendingNotifier,
                                builder: (context, isSending, _) {
                                  final hasText = value.text.trim().isNotEmpty;
                                  final canSend = hasText && !isSending;
                                  final disabledBg = isDark
                                      ? AppColors.surfaceDarkElevated
                                      : AppColors.surfaceLightSubtle;
                                  return IconButton(
                                    onPressed: canSend ? _handleSend : null,
                                    style: IconButton.styleFrom(
                                      backgroundColor: hasText || isSending
                                          ? AppColors.primary
                                          : disabledBg,
                                      disabledBackgroundColor: disabledBg,
                                      foregroundColor: AppColors.onPrimary,
                                      disabledForegroundColor: isDark
                                          ? AppColors.textMutedDark
                                          : AppColors.textMutedLight,
                                      shape: const CircleBorder(),
                                      padding: const EdgeInsets.all(10),
                                    ),
                                    icon: isSending
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              color: AppColors.onPrimary,
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.send_rounded,
                                            size: 18,
                                          ),
                                  );
                                },
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
  }
}
