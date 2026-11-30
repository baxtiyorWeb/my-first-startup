import 'package:material_ui/material_ui.dart';
import '../../core/theme/theme_controller.dart';
import '../../core/widgets/app_video_player.dart';
import '../auth/data/auth_controller.dart';
import '../community/data/community_repository.dart';
import '../community/presentation/community_screen.dart';
import '../explore/presentation/explore_screen.dart';
import '../feed/data/feed_controller.dart';
import '../feed/models/author.dart';
import '../feed/presentation/create_post_screen.dart';
import '../feed/presentation/feed_screen.dart';
import '../feed/presentation/post_detail_screen.dart';
import '../messages/data/messages_controller.dart';
import '../messages/presentation/messages_screen.dart';
import '../notifications/data/notifications_controller.dart';
import '../notifications/presentation/notifications_screen.dart';
import '../pricing/data/pricing_repository.dart';
import '../pricing/presentation/pricing_screen.dart';
import '../profile/presentation/profile_screen.dart';
import '../shorts/presentation/shorts_screen.dart';
import '../tags/data/tags_controller.dart';
import '../tags/data/tags_repository.dart';
import 'widgets/main_bottom_nav.dart';
import 'widgets/main_shell_drawer.dart';

class MainShellScreen extends StatefulWidget {
  final ThemeController themeController;
  final AuthController authController;
  final FeedController feedController;
  final TagsController? tagsController;
  final NotificationsController notificationsController;
  final MessagesController messagesController;

  const MainShellScreen({
    super.key,
    required this.themeController,
    required this.authController,
    required this.feedController,
    this.tagsController,
    required this.notificationsController,
    required this.messagesController,
  });

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final List<Widget?> _tabWidgets = List<Widget?>.filled(4, null);
  final ValueNotifier<bool> _shortsActiveNotifier = ValueNotifier<bool>(false);
  late final TagsController _tagsController = widget.tagsController ??
      TagsController(
        repository: TagsRepositoryImpl(apiClient: widget.authController.apiClient),
        cacheStore: widget.feedController.cacheStore,
      );
  late final bool _ownsTagsController = widget.tagsController == null;
  int _currentIndex = 0;
  int _previousIndex = 0;
  bool _isPushingRoute = false;

  @override
  void didUpdateWidget(covariant MainShellScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.feedController != widget.feedController ||
        oldWidget.authController != widget.authController ||
        oldWidget.themeController != widget.themeController ||
        oldWidget.notificationsController != widget.notificationsController ||
        oldWidget.messagesController != widget.messagesController ||
        oldWidget.tagsController != widget.tagsController) {
      _tabWidgets.fillRange(0, _tabWidgets.length, null);
    }
  }

  @override
  void reassemble() {
    super.reassemble();
    _tabWidgets.fillRange(0, _tabWidgets.length, null);
  }

  @override
  void dispose() {
    _shortsActiveNotifier.dispose();
    if (_ownsTagsController) _tagsController.dispose();
    super.dispose();
  }

  void _onTabSelected(int index) {
    if (index == _currentIndex) return;
    if (index == 2 && _currentIndex != 2) {
      _previousIndex = _currentIndex;
    }
    AppVideoPlayer.releaseActive();
    _shortsActiveNotifier.value = index == 2;
    setState(() {
      _currentIndex = index;
    });
  }

  void _exitShorts() {
    AppVideoPlayer.releaseActive();
    final target = _previousIndex == 2 ? 0 : _previousIndex;
    _shortsActiveNotifier.value = false;
    setState(() {
      _currentIndex = target;
    });
  }

  Future<void> _guardRoutePush(Future<void> Function() action) async {
    if (_isPushingRoute) return;
    _isPushingRoute = true;
    AppVideoPlayer.releaseActive();
    try {
      await action();
    } finally {
      _isPushingRoute = false;
    }
  }

  void _openCreateShortScreen() {
    _guardRoutePush(
      () => CreatePostScreen.open(
        context,
        feedController: widget.feedController,
        authController: widget.authController,
        tagsController: _tagsController,
        openVideoPickerOnStart: true,
      ),
    );
  }

  void _openCreateScreen() {
    _guardRoutePush(
      () => CreatePostScreen.open(
        context,
        feedController: widget.feedController,
        authController: widget.authController,
        tagsController: _tagsController,
      ),
    );
  }

  void _openPostDetail(String postId) {
    _guardRoutePush(
      () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PostDetailScreen(
            postId: postId,
            feedController: widget.feedController,
            authController: widget.authController,
            onAuthorTap: _openAuthorProfile,
          ),
        ),
      ),
    );
  }

  void _openAuthorProfile(Author author) {
    if (author.handle == widget.authController.currentUser.handle) {
      _onTabSelected(3);
      return;
    }
    _guardRoutePush(
      () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ProfileScreen(
            feedController: widget.feedController,
            authController: widget.authController,
            themeController: widget.themeController,
            messagesController: widget.messagesController,
            targetAuthor: author,
            onPostTap: _openPostDetail,
            onAuthorTap: _openAuthorProfile,
          ),
        ),
      ),
    );
  }

  void _openMessages() {
    _guardRoutePush(
      () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MessagesScreen(controller: widget.messagesController),
        ),
      ),
    );
  }

  void _openCommunity() {
    _guardRoutePush(
      () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => CommunityScreen(
            repository: CommunityRepository(
              apiClient: widget.authController.apiClient,
            ),
            currentUserId: widget.authController.currentUser.id,
            currentUserName: widget.authController.currentUser.name,
          ),
        ),
      ),
    );
  }

  void _openNotifications() {
    _guardRoutePush(
      () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              NotificationsScreen(controller: widget.notificationsController),
        ),
      ),
    );
  }

  void _openPricing() {
    _guardRoutePush(
      () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PricingScreen(
            repository:
                PricingRepository(apiClient: widget.authController.apiClient),
            userId: widget.authController.isAuthenticated
                ? widget.authController.currentUser.id
                : null,
          ),
        ),
      ),
    );
  }

  Widget _buildTabScreen(int index) {
    switch (index) {
      case 0:
        return FeedScreen(
          feedController: widget.feedController,
          authController: widget.authController,
          themeController: widget.themeController,
          messagesController: widget.messagesController,
          notificationsController: widget.notificationsController,
          tagsController: _tagsController,
          onMessagesTap: _openMessages,
          onNotificationsTap: _openNotifications,
          onMenuTap: () => _scaffoldKey.currentState?.openEndDrawer(),
          onPostTap: _openPostDetail,
          onAuthorTap: _openAuthorProfile,
        );
      case 1:
        return ExploreScreen(
          feedController: widget.feedController,
          authController: widget.authController,
          onPostTap: _openPostDetail,
          onAuthorTap: _openAuthorProfile,
        );
      case 2:
        return ShortsScreen(
          feedController: widget.feedController,
          authController: widget.authController,
          tagsController: _tagsController,
          isTabActive: _currentIndex == 2,
          isTabActiveListenable: _shortsActiveNotifier,
          onBack: _exitShorts,
          onCreateShort: _openCreateShortScreen,
          onPostTap: _openPostDetail,
          onAuthorTap: _openAuthorProfile,
        );
      case 3:
      default:
        return ProfileScreen(
          feedController: widget.feedController,
          authController: widget.authController,
          themeController: widget.themeController,
          messagesController: widget.messagesController,
          onPostTap: _openPostDetail,
          onAuthorTap: _openAuthorProfile,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isShortsTab = _currentIndex == 2;

    _tabWidgets[_currentIndex] ??= _buildTabScreen(_currentIndex);

    return PopScope(
      canPop: !isShortsTab,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _currentIndex == 2) _exitShorts();
      },
      child: Scaffold(
        key: _scaffoldKey,
        resizeToAvoidBottomInset: false,
        extendBody: !isShortsTab,
        endDrawer: MainShellDrawer(
          currentIndex: _currentIndex,
          isDark: isDark,
          authController: widget.authController,
          feedController: widget.feedController,
          themeController: widget.themeController,
          messagesController: widget.messagesController,
          onSelectTab: _onTabSelected,
          onOpenMessages: _openMessages,
          onOpenCommunity: _openCommunity,
          onOpenPricing: _openPricing,
          onOpenPostDetail: _openPostDetail,
          onOpenAuthorProfile: _openAuthorProfile,
        ),
        body: IndexedStack(
          index: _currentIndex,
          children: List.generate(4, (i) {
            final child = _tabWidgets[i];
            if (child == null) {
              return const SizedBox.shrink();
            }
            return RepaintBoundary(
              child: TickerMode(
                enabled: i == _currentIndex,
                child: child,
              ),
            );
          }),
        ),
        bottomNavigationBar: isShortsTab
            ? null
            : RepaintBoundary(
                child: MainBottomNav(
                  currentIndex: _currentIndex,
                  isDark: isDark,
                  authController: widget.authController,
                  onSelectTab: _onTabSelected,
                  onCreateTap: _openCreateScreen,
                ),
              ),
      ),
    );
  }
}
