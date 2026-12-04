import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app.dart' show appRouteObserver;
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/empty_state.dart';
import '../../auth/data/auth_controller.dart';
import '../../feed/data/feed_controller.dart';
import '../../feed/models/author.dart';
import '../../feed/models/post.dart';
import '../../feed/presentation/create_post_screen.dart';
import '../../search/presentation/search_screen.dart';
import '../../tags/data/tags_controller.dart';
import 'widgets/short_page_card.dart';
import 'widgets/shorts_options_sheet.dart';
import 'widgets/shorts_top_header.dart';

/// Full-bleed vertical Shorts screen without bottom navigation bar.
class ShortsScreen extends StatefulWidget {
  final FeedController feedController;
  final AuthController authController;
  final TagsController? tagsController;
  final bool isTabActive;
  final ValueListenable<bool>? isTabActiveListenable;
  final VoidCallback? onBack;
  final VoidCallback? onCreateShort;
  final ValueChanged<String>? onPostTap;
  final ValueChanged<Author>? onAuthorTap;

  const ShortsScreen({
    super.key,
    required this.feedController,
    required this.authController,
    this.tagsController,
    this.isTabActive = true,
    this.isTabActiveListenable,
    this.onBack,
    this.onCreateShort,
    this.onPostTap,
    this.onAuthorTap,
  });

  @override
  State<ShortsScreen> createState() => _ShortsScreenState();
}

class _ShortsScreenState extends State<ShortsScreen> with RouteAware {
  static const List<String> _filters = [
    'Siz uchun',
    'Trend',
    'Texnologiya',
    'Dasturlash',
  ];

  static const List<double> _speedCycle = [1.0, 1.5, 2.0, 0.75];

  final PageController _pageController = PageController();
  final Set<String> _recordedViews = {};
  final ValueNotifier<int> _activePageNotifier = ValueNotifier<int>(0);
  final ValueNotifier<bool> _isMutedNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<double> _playbackSpeedNotifier = ValueNotifier<double>(1.0);
  final ValueNotifier<bool> _autoAdvanceNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _isRouteCoveredNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<String> _selectedFilterNotifier = ValueNotifier<String>('Siz uchun');
  final ValueNotifier<bool> _hasCurrentPostNotifier = ValueNotifier<bool>(false);
  ModalRoute<void>? _subscribedRoute;
  String? _pendingViewRecordId;
  Post? _currentPost;
  int _sheetDepth = 0;

  @override
  void initState() {
    super.initState();
    widget.feedController.addListener(_onFeedUpdated);
    widget.isTabActiveListenable?.addListener(_onTabActiveChanged);
    _onFeedUpdated();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.feedController.loadShorts(
          filter: _mapFilter(_selectedFilterNotifier.value),
        );
      }
    });
  }

  @override
  void didUpdateWidget(covariant ShortsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.feedController != widget.feedController) {
      oldWidget.feedController.removeListener(_onFeedUpdated);
      widget.feedController.addListener(_onFeedUpdated);
      _onFeedUpdated();
    }
    if (oldWidget.isTabActiveListenable != widget.isTabActiveListenable) {
      oldWidget.isTabActiveListenable?.removeListener(_onTabActiveChanged);
      widget.isTabActiveListenable?.addListener(_onTabActiveChanged);
    }
  }

  void _onFeedUpdated() {
    final isLoading = widget.feedController.isShortsLoading &&
        widget.feedController.shorts.isEmpty;
    final shorts = _resolveShorts();
    if (isLoading || shorts.isEmpty) {
      _currentPost = null;
      if (_hasCurrentPostNotifier.value) {
        _hasCurrentPostNotifier.value = false;
      }
      return;
    }
    final currentIndex = _activePageNotifier.value.clamp(0, shorts.length - 1);
    if (_activePageNotifier.value != currentIndex) {
      _activePageNotifier.value = currentIndex;
    }
    _currentPost = shorts[currentIndex];
    if (!_hasCurrentPostNotifier.value) {
      _hasCurrentPostNotifier.value = true;
    }
  }

  void _onTabActiveChanged() {
    final isTabActive =
        widget.isTabActiveListenable?.value ?? widget.isTabActive;
    final post = _currentPost;
    if (isTabActive && !_isRouteCoveredNotifier.value && post != null) {
      _scheduleViewRecord(post.id);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is ModalRoute<void> && route != _subscribedRoute) {
      if (_subscribedRoute != null) {
        appRouteObserver.unsubscribe(this);
      }
      _subscribedRoute = route;
      appRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didPushNext() {
    // Keep the video decoder alive behind modal bottom sheets (options/comments)
    // and only release on full-screen PageRoute pushes.
    if (_sheetDepth > 0) return;
    if (!_isRouteCoveredNotifier.value && mounted) {
      _isRouteCoveredNotifier.value = true;
    }
  }

  @override
  void didPopNext() {
    if (_isRouteCoveredNotifier.value && mounted) {
      _isRouteCoveredNotifier.value = false;
      _onTabActiveChanged();
    }
  }

  @override
  void dispose() {
    widget.feedController.removeListener(_onFeedUpdated);
    widget.isTabActiveListenable?.removeListener(_onTabActiveChanged);
    if (_subscribedRoute != null) {
      appRouteObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    _activePageNotifier.dispose();
    _isMutedNotifier.dispose();
    _playbackSpeedNotifier.dispose();
    _autoAdvanceNotifier.dispose();
    _isRouteCoveredNotifier.dispose();
    _selectedFilterNotifier.dispose();
    _hasCurrentPostNotifier.dispose();
    _pageController.dispose();
    super.dispose();
  }

  void _scheduleViewRecord(String postId) {
    if (_recordedViews.contains(postId) || _pendingViewRecordId == postId) {
      return;
    }
    _pendingViewRecordId = postId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pendingViewRecordId == postId) {
        _pendingViewRecordId = null;
      }
      if (!mounted || _isRouteCoveredNotifier.value) return;
      if (_recordedViews.add(postId)) {
        widget.feedController.recordView(postId);
      }
    });
  }

  String _mapFilter(String label) {
    switch (label) {
      case 'Trend':
        return 'trending';
      case 'Texnologiya':
        return 'tech';
      case 'Dasturlash':
        return 'dev';
      default:
        return 'for_you';
    }
  }

  void _cycleSpeed() {
    final idx = _speedCycle.indexOf(_playbackSpeedNotifier.value);
    final next = _speedCycle[(idx + 1) % _speedCycle.length];
    _playbackSpeedNotifier.value = next;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Ijro tezligi: ${ShortsOptionsSheet.formatSpeed(next)}'),
          duration: const Duration(milliseconds: 900),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  void _advanceToNextShort(int totalCount) {
    if (_activePageNotifier.value + 1 >= totalCount ||
        !_pageController.hasClients) {
      return;
    }
    _pageController.nextPage(
      duration: const Duration(milliseconds: 340),
      curve: Curves.easeOutCubic,
    );
  }

  List<Post> _resolveShorts() {
    if (widget.feedController.shorts.isNotEmpty) {
      return widget.feedController.shorts;
    }
    return widget.feedController.posts.where((p) => p.isShort).toList();
  }

  void _selectFilter(String filter) {
    if (_selectedFilterNotifier.value == filter) return;
    _selectedFilterNotifier.value = filter;
    _activePageNotifier.value = 0;
    if (_pageController.hasClients) {
      _pageController.jumpToPage(0);
    }
    widget.feedController.loadShorts(filter: _mapFilter(filter));
  }

  Future<void> _runWithSheetGuard(Future<void> Function() action) async {
    _sheetDepth++;
    try {
      await action();
    } finally {
      if (_sheetDepth > 0) _sheetDepth--;
    }
  }

  Future<void> _openOptions() async {
    final post = _currentPost;
    if (post == null) return;
    await _runWithSheetGuard(
      () => ShortsOptionsSheet.show(
        context,
        post: post,
        isOwnPost: _isOwnPost(post),
        initialSpeed: _playbackSpeedNotifier.value,
        initialAutoAdvance: _autoAdvanceNotifier.value,
        onSpeedChanged: (s) => _playbackSpeedNotifier.value = s,
        onAutoAdvanceChanged: (v) => _autoAdvanceNotifier.value = v,
        feedController: widget.feedController,
        authController: widget.authController,
        onPostTap: widget.onPostTap,
      ),
    );
  }

  void _openSearch({String? initialQuery}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SearchScreen(
          feedController: widget.feedController,
          authController: widget.authController,
          tagsController: widget.tagsController,
          initialQuery: initialQuery,
          onPostTap: (id) => widget.onPostTap?.call(id),
          onAuthorTap: (author) => widget.onAuthorTap?.call(author),
        ),
      ),
    );
  }

  void _openCreateShort() {
    if (widget.onCreateShort != null) {
      widget.onCreateShort!();
      return;
    }
    CreatePostScreen.open(
      context,
      feedController: widget.feedController,
      authController: widget.authController,
      tagsController: widget.tagsController,
      openVideoPickerOnStart: true,
    );
  }

  void _handleBack() {
    if (widget.onBack != null) {
      widget.onBack!();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  bool _isOwnPost(Post post) {
    final user = widget.authController.currentUser;
    return post.author.id == user.id || post.author.handle == user.handle;
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.paddingOf(context).top;
    final canGoBack = widget.onBack != null || Navigator.of(context).canPop();

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: AppColors.backgroundDark,
      body: Stack(
        children: [
          ListenableBuilder(
            listenable: widget.feedController,
            builder: (context, _) {
              final isTabActive =
                  widget.isTabActiveListenable?.value ?? widget.isTabActive;
              final isLoading = widget.feedController.isShortsLoading &&
                  widget.feedController.shorts.isEmpty;
              final shorts = _resolveShorts();

              if (isLoading) {
                return const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                );
              }

              if (shorts.isEmpty) {
                return Center(
                  child: EmptyStateWidget(
                    icon: Icons.smart_display_outlined,
                    title: 'Hozircha Shorts yo\'q',
                    description: '30 soniyadan 3 daqiqagacha bo\'lgan videolar shu yerda chiqadi.',
                    actionText: 'Qayta yuklash',
                    onAction: () => widget.feedController.loadShorts(
                      filter: _mapFilter(_selectedFilterNotifier.value),
                      forceRefresh: true,
                    ),
                  ),
                );
              }

              final currentIndex =
                  _activePageNotifier.value.clamp(0, shorts.length - 1);
              final currentPost = shorts[currentIndex];
              if (isTabActive && !_isRouteCoveredNotifier.value) {
                _scheduleViewRecord(currentPost.id);
              }

              return RefreshIndicator(
                onRefresh: () => widget.feedController.loadShorts(
                  filter: _mapFilter(_selectedFilterNotifier.value),
                  forceRefresh: true,
                ),
                color: AppColors.primary,
                edgeOffset: topPadding + 56,
                child: PageView.builder(
                  controller: _pageController,
                  scrollDirection: Axis.vertical,
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  itemCount: shorts.length,
                  onPageChanged: (index) {
                    _activePageNotifier.value = index;
                    if (index >= 0 && index < shorts.length) {
                      _currentPost = shorts[index];
                      final tabActive = widget.isTabActiveListenable?.value ??
                          widget.isTabActive;
                      if (tabActive && !_isRouteCoveredNotifier.value) {
                        _scheduleViewRecord(shorts[index].id);
                      }
                    }
                    if (index >= shorts.length - 3 &&
                        widget.feedController.hasMoreShorts) {
                      widget.feedController.loadMoreShorts();
                    }
                  },
                  itemBuilder: (context, index) {
                    final post = shorts[index];
                    return ShortPageCard(
                      key: ValueKey('short_${post.id}'),
                      post: post,
                      pageIndex: index,
                      activePageListenable: _activePageNotifier,
                      tabActiveListenable: widget.isTabActiveListenable,
                      fallbackTabActive: widget.isTabActive,
                      routeCoveredListenable: _isRouteCoveredNotifier,
                      isMutedListenable: _isMutedNotifier,
                      playbackSpeedListenable: _playbackSpeedNotifier,
                      autoAdvanceListenable: _autoAdvanceNotifier,
                      formatSpeed: ShortsOptionsSheet.formatSpeed,
                      onToggleMute: () =>
                          _isMutedNotifier.value = !_isMutedNotifier.value,
                      onCycleSpeed: _cycleSpeed,
                      onVideoCompleted: () =>
                          _advanceToNextShort(shorts.length),
                      onTagTap: (tag) => _openSearch(initialQuery: tag),
                      feedController: widget.feedController,
                      authController: widget.authController,
                      onPostTap: () => widget.onPostTap?.call(post.id),
                      onAuthorTap: () => widget.onAuthorTap?.call(post.author),
                      runWithSheetGuard: _runWithSheetGuard,
                    );
                  },
                ),
              );
            },
          ),
          _header(topPadding, canGoBack),
        ],
      ),
    );
  }

  Widget _header(double topPadding, bool canGoBack) {
    return ShortsTopHeader(
      topPadding: topPadding,
      filters: _filters,
      selectedFilterListenable: _selectedFilterNotifier,
      canGoBack: canGoBack,
      hasCurrentPostListenable: _hasCurrentPostNotifier,
      onBack: _handleBack,
      onCreateShort: _openCreateShort,
      onSearch: () => _openSearch(),
      onSelectFilter: _selectFilter,
      onOpenOptions: _openOptions,
    );
  }
}
