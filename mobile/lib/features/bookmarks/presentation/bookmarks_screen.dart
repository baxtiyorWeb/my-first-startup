import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/empty_state.dart';
import '../../auth/data/auth_controller.dart';
import '../../feed/data/feed_controller.dart';
import '../../feed/models/author.dart';
import '../../feed/models/post.dart';
import '../../feed/presentation/widgets/post_card.dart';

class BookmarksScreen extends StatefulWidget {
  final FeedController feedController;
  final AuthController authController;
  final ValueChanged<String> onPostTap;
  final ValueChanged<Author> onAuthorTap;

  const BookmarksScreen({
    super.key,
    required this.feedController,
    required this.authController,
    required this.onPostTap,
    required this.onAuthorTap,
  });

  @override
  State<BookmarksScreen> createState() => _BookmarksScreenState();
}

class _BookmarksScreenState extends State<BookmarksScreen> {
  late final ValueNotifier<int> _bookmarksVersion = ValueNotifier<int>(0);
  late bool _lastLoading = widget.feedController.isBookmarksLoading;
  late List<Post> _lastPosts = widget.feedController.bookmarkedPosts;
  late Map<String, int> _lastIndexById = _buildIndexMap(_lastPosts);

  @override
  void initState() {
    super.initState();
    widget.feedController.addListener(_syncBookmarks);
    widget.feedController.actionController.bookmarksVersion
        .addListener(_syncBookmarks);
    widget.feedController.loadBookmarks();
  }

  @override
  void didUpdateWidget(covariant BookmarksScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.feedController != widget.feedController) {
      oldWidget.feedController.removeListener(_syncBookmarks);
      oldWidget.feedController.actionController.bookmarksVersion
          .removeListener(_syncBookmarks);
      widget.feedController.addListener(_syncBookmarks);
      widget.feedController.actionController.bookmarksVersion
          .addListener(_syncBookmarks);
      _syncBookmarks();
    }
  }

  @override
  void dispose() {
    widget.feedController.removeListener(_syncBookmarks);
    widget.feedController.actionController.bookmarksVersion
        .removeListener(_syncBookmarks);
    _bookmarksVersion.dispose();
    super.dispose();
  }

  static Map<String, int> _buildIndexMap(List<Post> list) {
    final map = <String, int>{};
    for (var i = 0; i < list.length; i++) {
      map[list[i].id] = i;
    }
    return map;
  }

  static bool _listsDiffer(List<Post> a, List<Post> b) {
    if (identical(a, b)) return false;
    if (a.length != b.length) return true;
    for (var i = 0; i < a.length; i++) {
      final pa = a[i];
      final pb = b[i];
      if (pa.id != pb.id ||
          pa.title != pb.title ||
          pa.content != pb.content ||
          pa.isSaved != pb.isSaved ||
          pa.mediaUrls.length != pb.mediaUrls.length ||
          pa.tags.length != pb.tags.length) {
        return true;
      }
    }
    return false;
  }

  void _syncBookmarks() {
    final nextLoading = widget.feedController.isBookmarksLoading;
    final nextPosts = widget.feedController.bookmarkedPosts;
    final listChanged = _listsDiffer(_lastPosts, nextPosts);
    if (nextLoading == _lastLoading && !listChanged) {
      return;
    }
    _lastLoading = nextLoading;
    _lastPosts = nextPosts;
    if (listChanged) {
      _lastIndexById = _buildIndexMap(nextPosts);
    }
    _bookmarksVersion.value++;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(title: const Text('Saqlanganlar')),
      body: ValueListenableBuilder<int>(
        valueListenable: _bookmarksVersion,
        builder: (context, _, _) {
          final saved = _lastPosts;
          if (_lastLoading && saved.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          if (saved.isEmpty) {
            return RefreshIndicator(
              onRefresh: () =>
                  widget.feedController.loadBookmarks(forceRefresh: true),
              color: AppColors.accent(isDark),
              child: ListView(
                padding: EdgeInsets.zero,
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                children: const [
                  SizedBox(height: 120),
                  EmptyStateWidget(
                    icon: Icons.bookmark_border_rounded,
                    title: 'Saqlangan postlar yo\'q',
                    description:
                        'Lentadagi foydali fikr va loyihalarni keyin o\'qish uchun saqlab qo\'ying.',
                  ),
                ],
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () =>
                widget.feedController.loadBookmarks(forceRefresh: true),
            color: AppColors.accent(isDark),
            child: ListView.builder(
              padding: EdgeInsets.fromLTRB(
                0,
                8,
                0,
                MediaQuery.viewPaddingOf(context).bottom + 24,
              ),
              scrollCacheExtent: const ScrollCacheExtent.pixels(500),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              addAutomaticKeepAlives: false,
              findChildIndexCallback: (key) {
                if (key is! ValueKey<String>) return null;
                const prefix = 'bookmark_';
                if (!key.value.startsWith(prefix)) return null;
                return _lastIndexById[key.value.substring(prefix.length)];
              },
              itemCount: saved.length,
              itemBuilder: (context, index) {
                final post = saved[index];
                return PostCard(
                  key: ValueKey('bookmark_${post.id}'),
                  post: post,
                  feedController: widget.feedController,
                  authController: widget.authController,
                  onPostTap: () => widget.onPostTap(post.id),
                  onAuthorTap: widget.onAuthorTap,
                );
              },
            ),
          );
        },
      ),
    );
  }
}
