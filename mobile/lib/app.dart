import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'core/cache/local_cache_store.dart';
import 'core/constants/api_constants.dart';
import 'core/media/video_thumbnail_service.dart';
import 'core/navigation/deep_link_router.dart';
import 'core/notifications/push_notification_service.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart';
import 'core/theme/theme_reveal_scope.dart';
import 'core/widgets/app_video_player.dart';
import 'features/auth/data/auth_controller.dart';
import 'features/calls/data/calls_controller.dart';
import 'features/calls/data/calls_repository.dart';
import 'features/calls/models/call_session.dart';
import 'features/calls/presentation/call_screen.dart';
import 'features/auth/presentation/login_screen.dart';
import 'features/feed/data/feed_controller.dart';
import 'features/feed/data/feed_repository.dart';
import 'features/feed/data/post_action_controller.dart';
import 'features/feed/data/post_action_repository.dart';
import 'features/messages/data/messages_controller.dart';
import 'features/messages/data/messages_repository.dart';
import 'features/messages/data/messages_stream_client.dart';
import 'features/notifications/data/notifications_controller.dart';
import 'features/notifications/data/notifications_repository.dart';
import 'features/settings/data/settings_repository.dart';
import 'features/shell/main_shell_screen.dart';
import 'features/tags/data/tags_controller.dart';
import 'features/tags/data/tags_repository.dart';

final RouteObserver<ModalRoute<void>> appRouteObserver =
    RouteObserver<ModalRoute<void>>();

class GoGettersApp extends StatefulWidget {
  final bool initialAuthenticated;

  const GoGettersApp({super.key, this.initialAuthenticated = false});

  @override
  State<GoGettersApp> createState() => _GoGettersAppState();
}

class _GoGettersAppState extends State<GoGettersApp>
    with WidgetsBindingObserver {
  final GlobalKey<ScaffoldMessengerState> _scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  bool _callRouteOpen = false;
  Map<String, dynamic>? _pendingCallPush;
  final ValueNotifier<AppDeepLinkTarget?> _pendingDeepLink =
      ValueNotifier<AppDeepLinkTarget?>(null);

  late final LocalCacheStore _cacheStore;
  late final ThemeController _themeController;
  late final AuthController _authController;
  late final PostActionController _postActionController;
  late final FeedController _feedController;
  late final TagsController _tagsController;
  late final NotificationsController _notificationsController;
  late final MessagesController _messagesController;
  late final DeepLinkService _deepLinkService;
  late final PushNotificationService _pushNotificationService;
  late final CallsController _callsController;
  late final Listenable _appListenable;
  AppLifecycleListener? _lifecycleListener;
  bool _wasAuthenticated = false;
  String? _lastActiveUserId;
  final ValueNotifier<AppDeepLinkTarget?> _yulemdoCallbackNotifier =
      ValueNotifier<AppDeepLinkTarget?>(null);

  @override
  void initState() {
    super.initState();
    _cacheStore = LocalCacheStore();
    _themeController = ThemeController()..load();
    _authController = AuthController(
      cacheStore: _cacheStore,
      initialAuthenticated: widget.initialAuthenticated,
    );
    _wasAuthenticated = _authController.isAuthenticated;
    _lastActiveUserId = _authController.isAuthenticated
        ? _authController.currentUser.id
        : null;
    _authController.addListener(_onAuthChanged);
    _appListenable = Listenable.merge([
      _themeController,
      _authController.isAuthenticatedListenable,
    ]);

    _postActionController = PostActionController(
      repository: PostActionRepository(apiClient: _authController.apiClient),
    );
    _feedController = FeedController(
      FeedRepositoryImpl(apiClient: _authController.apiClient),
      cacheStore: _cacheStore,
      actionController: _postActionController,
      autoLoad: widget.initialAuthenticated,
    );
    _tagsController = TagsController(
      repository: TagsRepositoryImpl(apiClient: _authController.apiClient),
      cacheStore: _cacheStore,
    );
    _notificationsController = NotificationsController(
      NotificationsRepositoryImpl(apiClient: _authController.apiClient),
      autoLoad: false,
    );
    _messagesController = MessagesController(
      repository: MessagesRepositoryImpl(apiClient: _authController.apiClient),
      stream: MessagesStreamClient(
        baseUrl: ApiConstants.baseUrl,
        tokenProvider: () => _authController.authToken,
      ),
    );

    _callsController = CallsController(
      repository: CallsRepositoryImpl(apiClient: _authController.apiClient),
    )..onCallUi = _openCallScreen;
    if (ApiConstants.callsEnabled) {
      _messagesController.onCallEvent =
          _callsController.handleRealtimeCallEvent;
    }

    _deepLinkService = DeepLinkService(onTarget: _enqueueDeepLink);
    _pushNotificationService = PushNotificationService(
      apiClient: _authController.apiClient,
      isAuthenticated: () => _authController.isAuthenticated,
      onNotificationTarget: _enqueueDeepLink,
      onForegroundMessage: _handleForegroundPush,
      onCallData: _handleCallPush,
    );
    _authController.onBeforeLogout =
        _pushNotificationService.unregisterOnLogout;
    _deepLinkService.start();

    WidgetsBinding.instance.addObserver(this);
    try {
      _lifecycleListener = AppLifecycleListener(
        onInactive: AppVideoPlayer.releaseActive,
        onPause: _handleAppBackground,
        onHide: _handleAppBackground,
        onResume: ApiConstants.callsEnabled
            ? () => _callsController.resumeActiveCall()
            : null,
      );
    } catch (_) {
      // Safe fallback in headless unit test bindings
    }

    if (widget.initialAuthenticated) {
      final userId = _authController.currentUser.id;
      _feedController.setActiveUser(userId);
      _schedulePostAuthWork(userId);
    } else {
      _authController.restoreSession();
    }
  }

  void _handleAppBackground() {
    AppVideoPlayer.releaseActive();
    PaintingBinding.instance.imageCache.clearLiveImages();
  }

  void _schedulePostAuthWork(String userId) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_authController.isAuthenticated ||
          _authController.currentUser.id != userId) {
        return;
      }
      _messagesController.setActiveUser(userId);
      _callsController.setActiveUser(userId);
      unawaited(ChatPreferencesStore.loadCached());
      unawaited(
        ChatPreferencesStore.syncFromServer(
          SettingsRepository(apiClient: _authController.apiClient),
        ).catchError((_) => ChatPreferencesStore.notifier.value),
      );
      if (ApiConstants.callsEnabled) {
        unawaited(_callsController.resumeActiveCall());
        final pendingCall = _pendingCallPush;
        _pendingCallPush = null;
        if (pendingCall != null) {
          unawaited(_callsController.handlePushData(pendingCall));
        }
      } else {
        _pendingCallPush = null;
      }
      _notificationsController.load();
      _pushNotificationService.syncRegistration();
    });
  }

  @override
  void didHaveMemoryPressure() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    VideoThumbnailService.clearMemoryCache();
  }

  void _handleCallPush(Map<String, dynamic> data) {
    if (!ApiConstants.callsEnabled) return;
    if (!_authController.isAuthenticated) {
      // Cold-start push arrives before session restore completes.
      _pendingCallPush = data;
      return;
    }
    unawaited(_callsController.handlePushData(data));
  }

  void _openCallScreen(CallSession call) {
    if (!ApiConstants.callsEnabled || !mounted || _callRouteOpen) return;
    final navigator = _navigatorKey.currentState;
    if (navigator == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openCallScreen(call);
      });
      return;
    }
    _callRouteOpen = true;
    navigator
        .push(
          MaterialPageRoute(
            builder: (_) => CallScreen(controller: _callsController),
            fullscreenDialog: true,
          ),
        )
        .whenComplete(() => _callRouteOpen = false);
  }

  void _enqueueDeepLink(AppDeepLinkTarget target) {
    if (!mounted) return;
    if (target.route == AppDeepLinkRoute.yulemdoCallback) {
      _yulemdoCallbackNotifier.value = target;
      return;
    }
    _pendingDeepLink.value = target;
  }

  void _handleForegroundPush(
    String title,
    String body,
    AppDeepLinkTarget? target,
  ) {
    if (!mounted) return;
    if (_authController.isAuthenticated) {
      _notificationsController.load();
    }
    final messenger = _scaffoldMessengerKey.currentState;
    if (messenger == null) return;
    final summary = body.isNotEmpty ? '$title — $body' : title;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(summary, maxLines: 2, overflow: TextOverflow.ellipsis),
          behavior: SnackBarBehavior.floating,
          action: target == null
              ? null
              : SnackBarAction(
                  label: 'Ochish',
                  onPressed: () => _enqueueDeepLink(target),
                ),
        ),
      );
  }

  void _onAuthChanged() {
    final nowAuth = _authController.isAuthenticated;
    final currentUserId = nowAuth ? _authController.currentUser.id : null;

    if (nowAuth && (!_wasAuthenticated || _lastActiveUserId != currentUserId)) {
      _feedController.setActiveUser(currentUserId).then((_) {
        if (!mounted ||
            !_authController.isAuthenticated ||
            _authController.currentUser.id != currentUserId) {
          return;
        }
        _feedController.loadPosts(forceRefresh: false);
      });
      if (currentUserId != null) {
        _schedulePostAuthWork(currentUserId);
      }
    } else if (!nowAuth && _wasAuthenticated) {
      _feedController.clearUserData(_lastActiveUserId);
      _notificationsController.clear();
      _messagesController.setActiveUser(null);
      _callsController.setActiveUser(null);
    }
    _wasAuthenticated = nowAuth;
    _lastActiveUserId = currentUserId;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lifecycleListener?.dispose();
    _deepLinkService.dispose();
    _pushNotificationService.dispose();
    _pendingDeepLink.dispose();
    _yulemdoCallbackNotifier.dispose();
    _authController.onBeforeLogout = null;
    _authController.removeListener(_onAuthChanged);
    _themeController.dispose();
    _authController.dispose();
    _feedController.dispose();
    _tagsController.dispose();
    _postActionController.dispose();
    _notificationsController.dispose();
    _messagesController.dispose();
    _callsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ThemeRevealScope(
      child: ListenableBuilder(
        listenable: _appListenable,
        builder: (context, _) {
          return MaterialApp(
            scaffoldMessengerKey: _scaffoldMessengerKey,
            navigatorKey: _navigatorKey,
            title: 'Geters',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: _themeController.themeMode,
            themeAnimationDuration: Duration.zero,
            navigatorObservers: [appRouteObserver],
            home: _authController.isAuthenticated
                ? MainShellScreen(
                    themeController: _themeController,
                    authController: _authController,
                    feedController: _feedController,
                    tagsController: _tagsController,
                    notificationsController: _notificationsController,
                    messagesController: _messagesController,
                    callsController: _callsController,
                    pendingDeepLink: _pendingDeepLink,
                  )
                : LoginScreen(
                    authController: _authController,
                    yulemdoCallbackListenable: _yulemdoCallbackNotifier,
                  ),
          );
        },
      ),
    );
  }
}
