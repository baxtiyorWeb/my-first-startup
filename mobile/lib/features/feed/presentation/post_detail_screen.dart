import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/report_bottom_sheet.dart';
import '../../auth/data/auth_controller.dart';
import '../data/feed_controller.dart';
import '../models/author.dart';
import '../models/comment.dart';
import '../models/post.dart';
import 'create_post_screen.dart';
import 'widgets/comment_thread_widget.dart';
import 'widgets/post_action_bar.dart';
import 'widgets/post_detail_comment_composer.dart';
import 'widgets/post_detail_content_card.dart';

class PostDetailScreen extends StatefulWidget {
  final String postId;
  final FeedController feedController;
  final AuthController authController;
  final ValueChanged<Author>? onAuthorTap;

  const PostDetailScreen({
    super.key,
    required this.postId,
    required this.feedController,
    required this.authController,
    this.onAuthorTap,
  });

  @override
  State<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends State<PostDetailScreen> {
  final TextEditingController _commentController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final ValueNotifier<Comment?> _replyingToNotifier =
      ValueNotifier<Comment?>(null);
  final ValueNotifier<bool> _isSendingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<List<Comment>> _commentsNotifier =
      ValueNotifier<List<Comment>>(const []);
  final ValueNotifier<bool> _isLoadingCommentsNotifier =
      ValueNotifier<bool>(true);
  late final ValueNotifier<Post?> _postNotifier = ValueNotifier<Post?>(
    widget.feedController.findPostById(widget.postId),
  );
  final Set<String> _likingCommentIds = <String>{};

  @override
  void initState() {
    super.initState();
    widget.feedController.addListener(_syncPostFromFeed);
    widget.feedController.recordView(widget.postId);
    _loadComments();
  }

  @override
  void didUpdateWidget(covariant PostDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.feedController != widget.feedController) {
      oldWidget.feedController.removeListener(_syncPostFromFeed);
      widget.feedController.addListener(_syncPostFromFeed);
    }
    if (oldWidget.postId != widget.postId ||
        oldWidget.feedController != widget.feedController) {
      _postNotifier.value = widget.feedController.findPostById(widget.postId);
    }
  }

  void _syncPostFromFeed() {
    final prev = _postNotifier.value;
    final next = widget.feedController.findPostById(widget.postId);
    if (_postStructurallyChanged(prev, next)) {
      _postNotifier.value = next;
    }
  }

  static bool _postStructurallyChanged(Post? a, Post? b) {
    if (identical(a, b)) return false;
    if (a == null || b == null) return a != b;
    return a.id != b.id ||
        a.title != b.title ||
        a.content != b.content ||
        a.author.isFollowing != b.author.isFollowing ||
        a.mediaUrls.length != b.mediaUrls.length ||
        a.tags.length != b.tags.length ||
        a.tagItems.length != b.tagItems.length;
  }

  @override
  void dispose() {
    widget.feedController.removeListener(_syncPostFromFeed);
    _commentController.dispose();
    _focusNode.dispose();
    _replyingToNotifier.dispose();
    _isSendingNotifier.dispose();
    _commentsNotifier.dispose();
    _isLoadingCommentsNotifier.dispose();
    _postNotifier.dispose();
    super.dispose();
  }

  Future<void> _loadComments({bool silent = false}) async {
    if (!silent) {
      _isLoadingCommentsNotifier.value = true;
    }
    try {
      final data =
          await widget.feedController.repository.getComments(widget.postId);
      if (mounted) {
        _commentsNotifier.value = data;
        _isLoadingCommentsNotifier.value = false;
      }
    } catch (e) {
      if (mounted) {
        _isLoadingCommentsNotifier.value = false;
        if (!silent) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(e.toString()),
                behavior: SnackBarBehavior.floating,
                backgroundColor: AppColors.dangerSurface,
              ),
            );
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
        widget.postId,
        widget.authController.currentAuthor,
        text,
        parentId: _replyingToNotifier.value?.id,
      );
      widget.feedController.incrementCommentCount(widget.postId);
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
              content: Text(e.toString()),
              behavior: SnackBarBehavior.floating,
              backgroundColor: AppColors.dangerSurface,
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
    }).toList();
  }

  Future<void> _handleCommentLike(Comment item) async {
    if (!_likingCommentIds.add(item.id)) return;
    _commentsNotifier.value = _toggleLikeInTree(_commentsNotifier.value, item.id);
    try {
      await widget.feedController.repository
          .toggleCommentLike(widget.postId, item.id);
    } catch (e) {
      if (!mounted) return;
      // Revert optimistic toggle on failure
      _commentsNotifier.value = _toggleLikeInTree(_commentsNotifier.value, item.id);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.dangerSurface,
          ),
        );
    } finally {
      _likingCommentIds.remove(item.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currentUser = widget.authController.currentUser;

    return ValueListenableBuilder<Post?>(
      valueListenable: _postNotifier,
      builder: (context, post, _) {
        if (post == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Post')),
            body: const Center(child: Text('Post topilmadi yoki o\'chirilgan')),
          );
        }

        return Scaffold(
          resizeToAvoidBottomInset: false,
          appBar: AppBar(
            title: const Text('Muhokama'),
            actions: [
              if (widget.authController.isAuthenticated &&
                  currentUser.id == post.author.id)
                IconButton(
                  onPressed: () {
                    CreatePostScreen.open(
                      context,
                      feedController: widget.feedController,
                      authController: widget.authController,
                      editingPost: post,
                    );
                  },
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  tooltip: 'Tahrirlash',
                ),
              IconButton(
                onPressed: () =>
                    SocialActionFeedback.share(context, widget.feedController, post),
                icon: const Icon(Icons.share_outlined, size: 20),
              ),
              IconButton(
                onPressed: () => ReportBottomSheet.show(
                  context,
                  targetId: post.id,
                  targetType: 'post',
                  authorName: post.author.name,
                  snippet: ContentUtils.excerpt(post.content, maxLength: 90),
                  apiClient: widget.authController.apiClient,
                ),
                icon: const Icon(Icons.flag_outlined, size: 20),
              ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: CustomScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  physics: const BouncingScrollPhysics(),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            PostDetailContentCard(
                              post: post,
                              feedController: widget.feedController,
                              authController: widget.authController,
                              onAuthorTap: widget.onAuthorTap,
                              onCommentTap: () => _focusNode.requestFocus(),
                            ),
                            const SizedBox(height: 20),
                            ValueListenableBuilder(
                              valueListenable: widget
                                  .feedController.actionController
                                  .notifierFor(post.id),
                              builder: (context, _, _) {
                                final commentsCount = widget.feedController
                                    .resolvePost(post)
                                    .commentsCount;
                                return Text(
                                  'Munozaralar ($commentsCount)',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: isDark
                                        ? AppColors.textPrimaryDark
                                        : AppColors.textPrimaryLight,
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    ValueListenableBuilder<bool>(
                      valueListenable: _isLoadingCommentsNotifier,
                      builder: (context, isLoadingComments, _) {
                        if (isLoadingComments) {
                          return const SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.all(24),
                              child: Center(child: CircularProgressIndicator()),
                            ),
                          );
                        }
                        return ValueListenableBuilder<List<Comment>>(
                          valueListenable: _commentsNotifier,
                          builder: (context, comments, _) {
                            if (comments.isEmpty) {
                              return SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Center(
                                    child: Text(
                                      'Hozircha izohlar yo\'q. Birinchi bo\'lib fikr bildiring!',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: isDark
                                            ? AppColors.textMutedDark
                                            : AppColors.textMutedLight,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }
                            return SliverPadding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                              sliver: SliverList.builder(
                                addAutomaticKeepAlives: false,
                                itemCount: comments.length,
                                itemBuilder: (context, index) {
                                  final c = comments[index];
                                  return Padding(
                                    key: ValueKey('comment_${c.id}'),
                                    padding: const EdgeInsets.only(bottom: 16),
                                    child: CommentThreadItem(
                                      comment: c,
                                      onReplyTap: (item) {
                                        _replyingToNotifier.value = item;
                                        _focusNode.requestFocus();
                                      },
                                      onLikeTap: _handleCommentLike,
                                      onReportTap: (item) => ReportBottomSheet.show(
                                        context,
                                        targetId: item.id,
                                        targetType: 'comment',
                                        authorName: item.author.name,
                                        snippet: ContentUtils.excerpt(
                                          item.content,
                                          maxLength: 80,
                                        ),
                                        apiClient:
                                            widget.authController.apiClient,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ],
                ),
              ),
              RepaintBoundary(
                child: ValueListenableBuilder<Comment?>(
                  valueListenable: _replyingToNotifier,
                  builder: (context, replyingTo, _) {
                    return ValueListenableBuilder<bool>(
                      valueListenable: _isSendingNotifier,
                      builder: (context, isSending, _) {
                        return PostDetailCommentComposer(
                          controller: _commentController,
                          focusNode: _focusNode,
                          currentUserName: currentUser.name,
                          currentUserAvatarUrl: currentUser.avatarUrl,
                          replyingTo: replyingTo,
                          isSending: isSending,
                          onCancelReply: () => _replyingToNotifier.value = null,
                          onSend: _handleSend,
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
