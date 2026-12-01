import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/theme_controller.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../../core/widgets/empty_state.dart';
import '../../auth/data/auth_controller.dart';
import '../../messages/data/messages_controller.dart';
import '../../notifications/data/notifications_controller.dart';
import '../../tags/data/tags_controller.dart';
import '../data/feed_controller.dart';
import '../models/author.dart';
import 'create_post_screen.dart';
import 'widgets/create_post_composer_bar.dart';
// Vaqtincha izohga olingan (yangi UI/UX uchun saqlab qo'yildi):
// import 'widgets/feed_filter_toolbar.dart';
import 'widgets/feed_loading_skeleton.dart';
import 'widgets/post_card.dart';

// import 'widgets/trending_topics_bar.dart';

class FeedScreen extends StatefulWidget {
  final FeedController feedController;
  final AuthController authController;
  final ThemeController themeController;
  final MessagesController messagesController;
  final NotificationsController notificationsController;
  final TagsController? tagsController;
  final ValueListenable<int>? scrollToTopSignal;
  final VoidCallback onMessagesTap;
  final VoidCallback onNotificationsTap;
  final ValueChanged<BuildContext> onMenuTap;
  final ValueChanged<String> onPostTap;
  final ValueChanged<Author> onAuthorTap;

  const FeedScreen({
    super.key,
    required this.feedController,
    required this.authController,
    required this.themeController,
    required this.messagesController,
    required this.notificationsController,
    this.tagsController,
    this.scrollToTopSignal,
    required this.onMessagesTap,
    required this.onNotificationsTap,
    required this.onMenuTap,
    required this.onPostTap,
    required this.onAuthorTap,
  });

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<bool> _isGridViewNotifier = ValueNotifier<bool>(false);
  // Vaqtincha izohga olingan (FeedFilterToolbar bilan birga qayta yoqiladi):
  // late Listenable _filterToolbarListenable;
  late Listenable _feedBodyListenable;
  bool _isOpeningCreate = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onFeedScroll);
    widget.scrollToTopSignal?.addListener(_onScrollToTopSignal);
    _rebuildMergedListenables();
  }

  void _rebuildMergedListenables() {
    // _filterToolbarListenable = Listenable.merge([
    //   widget.feedController.filterListenable,
    //   _isGridViewNotifier,
    // ]);
    _feedBodyListenable = Listenable.merge([
      widget.feedController.feedListenable,
      _isGridViewNotifier,
    ]);
  }

  @override
  void didUpdateWidget(covariant FeedScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollToTopSignal != widget.scrollToTopSignal) {
      oldWidget.scrollToTopSignal?.removeListener(_onScrollToTopSignal);
      widget.scrollToTopSignal?.addListener(_onScrollToTopSignal);
    }
    if (oldWidget.feedController != widget.feedController) {
      _rebuildMergedListenables();
    }
  }

  @override
  void dispose() {
    widget.scrollToTopSignal?.removeListener(_onScrollToTopSignal);
    _scrollController
      ..removeListener(_onFeedScroll)
      ..dispose();
    _isGridViewNotifier.dispose();
    super.dispose();
  }

  void _onScrollToTopSignal() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.offset <= 24) {
      _refreshFeed();
      return;
    }
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  void _onFeedScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 360) {
      if (widget.feedController.hasMorePosts &&
          !widget.feedController.isLoadingMore) {
        widget.feedController.loadMorePosts();
      }
    }
  }

  Future<void> _refreshFeed() async {
    await Future.wait([
      widget.feedController.loadPosts(forceRefresh: true),
      if (widget.tagsController != null)
        widget.tagsController!.loadTrending(forceRefresh: true),
    ]);
  }

  Future<void> _openCreateScreen({
    bool openImageField = false,
    bool openVideoField = false,
  }) async {
    if (_isOpeningCreate) return;
    _isOpeningCreate = true;
    try {
      await CreatePostScreen.open(
        context,
        feedController: widget.feedController,
        authController: widget.authController,
        tagsController: widget.tagsController,
        openImagePickerOnStart: openImageField,
        openVideoPickerOnStart: openVideoField,
      );
    } finally {
      _isOpeningCreate = false;
    }
  }

  String? _resolveTopicDisplayLabel(String? filter) {
    if (filter == null || filter.isEmpty) return null;
    final tags = widget.tagsController?.trendingTags;
    if (tags != null) {
      final lower = filter.toLowerCase();
      for (final t in tags) {
        if (t.slug.toLowerCase() == lower || t.name.toLowerCase() == lower) {
          return t.name;
        }
      }
    }
    return filter;
  }

  int? _findChildIndex(Key key, String prefix, Map<String, int> indexMap) {
    if (key is! ValueKey<String>) return null;
    final raw = key.value;
    if (!raw.startsWith(prefix)) return null;
    return indexMap[raw.substring(prefix.length)];
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark
        ? AppColors.backgroundDark
        : AppColors.backgroundLight;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: 16,
        title: GestureDetector(
          onTap: _onScrollToTopSignal,
          child: const FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: BrandLogo(size: 36, showText: true, showTagline: true),
          ),
        ),
        actions: [
          ListenableBuilder(
            listenable: widget.messagesController,
            builder: (context, _) {
              final unreadMessages = widget.messagesController.totalUnreadCount;
              return _AppBarCircleAction(
                icon: Icons.chat_bubble_outline_rounded,
                tooltip: 'Xabarlar',
                isDark: isDark,
                badgeText: unreadMessages > 0
                    ? (unreadMessages > 99 ? '99+' : '$unreadMessages')
                    : null,
                badgeColor: isDark
                    ? AppColors.primary
                    : AppColors.primaryActive,
                badgeTextColor: isDark ? AppColors.onPrimary : Colors.white,
                onTap: widget.onMessagesTap,
              );
            },
          ),
          const SizedBox(width: 8),
          ListenableBuilder(
            listenable: widget.notificationsController,
            builder: (context, _) {
              final unreadNotifs = widget.notificationsController.unreadCount;
              return _AppBarCircleAction(
                icon: Icons.notifications_none_rounded,
                tooltip: 'Bildirishnomalar',
                isDark: isDark,
                showDot: unreadNotifs > 0,
                dotBorderColor: bgColor,
                onTap: widget.onNotificationsTap,
              );
            },
          ),
          const SizedBox(width: 8),
          Builder(
            builder: (menuBtnCtx) => _AppBarCircleAction(
              icon: Icons.menu_rounded,
              tooltip: 'Menyu',
              isDark: isDark,
              onTap: () => widget.onMenuTap(menuBtnCtx),
            ),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshFeed,
        color: AppColors.primary,
        child: CustomScrollView(
          key: const PageStorageKey<String>('home_feed_scroll'),
          controller: _scrollController,
          scrollCacheExtent: const ScrollCacheExtent.pixels(640),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          slivers: [
            // 1. Offline sync status banner (rebuilds only when queue count changes)
            SliverToBoxAdapter(
              child: ValueListenableBuilder<int>(
                valueListenable: widget
                    .feedController
                    .actionController
                    .pendingSyncCountListenable,
                builder: (context, pendingSync, _) {
                  if (pendingSync <= 0) return const SizedBox.shrink();
                  return _PendingSyncBanner(
                    count: pendingSync,
                    isDark: isDark,
                    onRetryTap: () => widget
                        .feedController
                        .actionController
                        .syncEngine
                        .syncNow(ignoreBackoff: true),
                  );
                },
              ),
            ),

            // 2. Trending topics strip — vaqtincha izohga olingan (keyinroq yangi UI/UX bilan qaytariladi)
            // SliverToBoxAdapter(
            //   child: RepaintBoundary(
            //     child: ListenableBuilder(
            //       listenable: widget.feedController.filterListenable,
            //       builder: (context, _) {
            //         return TrendingTopicsBar(
            //           tagsController: widget.tagsController,
            //           selectedTopic: widget.feedController.selectedTopicFilter,
            //           onTagSelected: widget.feedController.setTopicFilter,
            //         );
            //       },
            //     ),
            //   ),
            // ),

            // 3. Composer shortcut bar (rebuilds only on auth profile change)
            SliverToBoxAdapter(
              child: RepaintBoundary(
                child: ListenableBuilder(
                  listenable: widget.authController,
                  builder: (context, _) {
                    final currentUser = widget.authController.currentUser;
                    return CreatePostComposerBar(
                      userName: currentUser.name,
                      userAvatarUrl: currentUser.avatarUrl,
                      onTap: () => _openCreateScreen(),
                      onMediaTap: () => _openCreateScreen(openImageField: true),
                      onVideoTap: () => _openCreateScreen(openVideoField: true),
                    );
                  },
                ),
              ),
            ),

            // 4. Filter & sort toolbar — vaqtincha izohga olingan (keyinroq yangi UI/UX bilan qaytariladi)
            // SliverToBoxAdapter(
            //   child: RepaintBoundary(
            //     child: ListenableBuilder(
            //       listenable: _filterToolbarListenable,
            //       builder: (context, _) {
            //         return FeedFilterToolbar(
            //           activeTab: widget.feedController.activeTab,
            //           onTabChanged: widget.feedController.setFilterTab,
            //           activeSort: widget.feedController.activeSort,
            //           onSortChanged: widget.feedController.setSortBy,
            //           isGridView: _isGridViewNotifier.value,
            //           onViewModeChanged: (val) =>
            //               _isGridViewNotifier.value = val,
            //           selectedTopic: _resolveTopicDisplayLabel(
            //             widget.feedController.selectedTopicFilter,
            //           ),
            //           onClearTopic: () =>
            //               widget.feedController.setTopicFilter(null),
            //           categories: widget.feedController.categories,
            //           selectedCategory:
            //               widget.feedController.selectedCategoryFilter,
            //           onCategorySelected:
            //               widget.feedController.setCategoryFilter,
            //         );
            //       },
            //     ),
            //   ),
            // ),

            // Post ichidagi #teg bosilganda filtrni tozalash uchun ixcham chip (odatda ko'rinmaydi)
            SliverToBoxAdapter(
              child: ListenableBuilder(
                listenable: widget.feedController.filterListenable,
                builder: (context, _) {
                  final topicLabel = _resolveTopicDisplayLabel(
                    widget.feedController.selectedTopicFilter,
                  );
                  if (topicLabel == null) return const SizedBox(height: 8);
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: InputChip(
                        label: Text(
                          '#$topicLabel',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primary,
                          ),
                        ),
                        deleteIcon: const Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: AppColors.primary,
                        ),
                        onDeleted: () =>
                            widget.feedController.setTopicFilter(null),
                        backgroundColor: isDark
                            ? AppColors.primarySurfaceDark
                            : AppColors.primarySurface,
                        side: BorderSide(
                          color: AppColors.primary.withAlpha(70),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  );
                },
              ),
            ),

            // 5. Posts Sliver (rebuilds ONLY when feed posts/loading/grid change)
            ListenableBuilder(
              listenable: _feedBodyListenable,
              builder: (context, _) {
                final posts = widget.feedController.visiblePosts;

                if (widget.feedController.isLoading && posts.isEmpty) {
                  return const SliverToBoxAdapter(child: FeedLoadingSkeleton());
                }

                if (posts.isEmpty) {
                  final hasError = widget.feedController.errorMessage != null;
                  return SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: EdgeInsets.only(
                        bottom: MediaQuery.paddingOf(context).bottom + 16,
                      ),
                      child: EmptyStateWidget(
                        icon: hasError
                            ? Icons.wifi_off_rounded
                            : Icons.article_outlined,
                        title: hasError
                            ? 'Postlarni yuklab bo\'lmadi'
                            : 'Hozircha postlar topilmadi',
                        description: hasError
                            ? 'Internet ulanishini tekshiring va qaytadan urinib ko\'ring.'
                            : 'Tanlangan filtr bo\'yicha postlar yo\'q. Boshqa bo\'limni tanlang yoki yangi post yarating.',
                        actionText: hasError
                            ? 'Qayta urinish'
                            : 'Post yaratish',
                        onAction: hasError
                            ? () => widget.feedController.loadPosts(
                                forceRefresh: true,
                              )
                            : () => _openCreateScreen(),
                      ),
                    ),
                  );
                }

                final indexMap = widget.feedController.visiblePostIndexById;

                if (_isGridViewNotifier.value) {
                  return SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            childAspectRatio: 0.74,
                          ),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final p = posts[index];
                          return PostGridCard(
                            key: ValueKey('grid_${p.id}'),
                            post: p,
                            feedController: widget.feedController,
                            onTap: () => widget.onPostTap(p.id),
                          );
                        },
                        childCount: posts.length,
                        findChildIndexCallback: (key) =>
                            _findChildIndex(key, 'grid_', indexMap),
                        addAutomaticKeepAlives: false,
                      ),
                    ),
                  );
                }

                return SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final p = posts[index];
                      return PostCard(
                        key: ValueKey('feed_${p.id}'),
                        post: p,
                        feedController: widget.feedController,
                        authController: widget.authController,
                        onPostTap: () => widget.onPostTap(p.id),
                        onAuthorTap: widget.onAuthorTap,
                        onTagTap: widget.feedController.setTopicFilter,
                      );
                    },
                    childCount: posts.length,
                    findChildIndexCallback: (key) =>
                        _findChildIndex(key, 'feed_', indexMap),
                    addAutomaticKeepAlives: false,
                  ),
                );
              },
            ),

            // 6. Pagination footer (isolated so appending spinner never touches headers)
            SliverToBoxAdapter(
              child: ListenableBuilder(
                listenable: widget.feedController.feedListenable,
                builder: (context, _) {
                  if (!widget.feedController.isLoadingMore) {
                    return const SizedBox.shrink();
                  }
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 18),
                    child: Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                },
              ),
            ),

            SliverToBoxAdapter(
              child: SizedBox(
                height: MediaQuery.paddingOf(context).bottom + 16,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PendingSyncBanner extends StatelessWidget {
  final int count;
  final bool isDark;
  final VoidCallback onRetryTap;

  const _PendingSyncBanner({
    required this.count,
    required this.isDark,
    required this.onRetryTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Material(
        color: isDark ? AppColors.primarySurfaceDark : AppColors.primarySurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: AppColors.primary.withAlpha(65)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              const Icon(
                Icons.cloud_sync_outlined,
                size: 16,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$count ta amal sinxronizatsiyani kutmoqda',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
              ),
              InkWell(
                onTap: onRetryTap,
                borderRadius: BorderRadius.circular(6),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Text(
                    'Sinxronlash',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AppBarCircleAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool isDark;
  final bool showDot;
  final Color? dotBorderColor;
  final String? badgeText;
  final Color? badgeColor;
  final Color? badgeTextColor;
  final VoidCallback onTap;

  const _AppBarCircleAction({
    required this.icon,
    required this.tooltip,
    required this.isDark,
    this.showDot = false,
    this.dotBorderColor,
    this.badgeText,
    this.badgeColor,
    this.badgeTextColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final shape = CircleBorder(
      side: BorderSide(
        color: isDark ? AppColors.borderDark : AppColors.borderLight,
      ),
    );

    return Tooltip(
      message: tooltip,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Material(
            color: isDark
                ? AppColors.surfaceDarkElevated
                : AppColors.surfaceLight,
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              child: SizedBox(
                width: 38,
                height: 38,
                child: Icon(
                  icon,
                  size: 20,
                  color: isDark
                      ? AppColors.textPrimaryDark
                      : AppColors.textPrimaryLight,
                ),
              ),
            ),
          ),
          if (badgeText != null)
            Positioned(
              right: -3,
              top: -3,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1.5,
                  ),
                  constraints: const BoxConstraints(minWidth: 16),
                  decoration: BoxDecoration(
                    color: badgeColor ?? AppColors.primaryActive,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color:
                          dotBorderColor ??
                          (isDark
                              ? AppColors.backgroundDark
                              : AppColors.backgroundLight),
                      width: 1.5,
                    ),
                  ),
                  child: Text(
                    badgeText!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: badgeTextColor ?? Colors.white,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                    ),
                  ),
                ),
              ),
            )
          else if (showDot)
            Positioned(
              right: -1,
              top: -1,
              child: IgnorePointer(
                child: Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: AppColors.danger,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color:
                          dotBorderColor ??
                          (isDark
                              ? AppColors.backgroundDark
                              : AppColors.backgroundLight),
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
