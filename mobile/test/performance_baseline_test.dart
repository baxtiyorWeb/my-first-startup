import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/theme/theme_controller.dart';
import 'package:mobile/features/auth/data/auth_controller.dart';
import 'package:mobile/features/calls/data/calls_controller.dart';
import 'package:mobile/features/feed/data/feed_controller.dart';
import 'package:mobile/features/feed/data/feed_repository.dart';
import 'package:mobile/features/feed/data/post_action_controller.dart';
import 'package:mobile/features/feed/data/post_action_repository.dart';
import 'package:mobile/features/feed/models/author.dart';
import 'package:mobile/features/feed/models/comment.dart';
import 'package:mobile/features/feed/models/feed_category.dart';
import 'package:mobile/features/feed/models/post.dart';
import 'package:mobile/features/feed/presentation/create_post_screen.dart';
import 'package:mobile/features/feed/presentation/feed_screen.dart';
import 'package:mobile/features/feed/presentation/widgets/post_card.dart';
import 'package:mobile/features/messages/data/messages_controller.dart';
import 'package:mobile/features/messages/data/messages_repository.dart';
import 'package:mobile/features/messages/data/messages_stream_client.dart';
import 'package:mobile/features/messages/models/conversation.dart';
import 'package:mobile/features/messages/presentation/chat_detail_screen.dart';
import 'package:mobile/features/messages/presentation/messages_screen.dart';
import 'package:mobile/features/notifications/data/notifications_controller.dart';
import 'package:mobile/features/notifications/data/notifications_repository.dart';
import 'package:mobile/features/notifications/models/notification_item.dart';
import 'package:mobile/features/shell/main_shell_screen.dart';
import 'package:mobile/features/shorts/presentation/shorts_screen.dart';
import 'package:mobile/features/shorts/presentation/widgets/short_page_card.dart';
import 'package:mobile/features/tags/data/tags_controller.dart';
import 'package:mobile/features/tags/data/tags_repository.dart';
import 'package:mobile/features/tags/models/tag_item.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RebuildTracker {
  final Set<Element> _seenElements = <Element>{};
  int totalBuilds = 0;
  int initialBuilds = 0;
  int rebuilds = 0;
  final Map<String, int> byType = <String, int>{};
  final Map<String, int> rebuildsByType = <String, int>{};

  void resetCounts() {
    totalBuilds = 0;
    initialBuilds = 0;
    rebuilds = 0;
    byType.clear();
    rebuildsByType.clear();
  }

  void resetAll() {
    _seenElements.clear();
    resetCounts();
  }

  Future<T> trackAsync<T>(Future<T> Function() fn) async {
    final prev = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
      final isRebuild = builtOnce || !_seenElements.add(e);
      totalBuilds++;
      if (isRebuild) {
        rebuilds++;
      } else {
        initialBuilds++;
      }
      final name = e.widget.runtimeType.toString();
      final baseName = name.split('<').first;
      byType[name] = (byType[name] ?? 0) + 1;
      if (baseName != name) {
        byType[baseName] = (byType[baseName] ?? 0) + 1;
      }
      if (isRebuild) {
        rebuildsByType[name] = (rebuildsByType[name] ?? 0) + 1;
        if (baseName != name) {
          rebuildsByType[baseName] = (rebuildsByType[baseName] ?? 0) + 1;
        }
      }
      prev?.call(e, builtOnce);
    };
    try {
      return await fn();
    } finally {
      debugOnRebuildDirtyWidget = prev;
    }
  }

  int count(String widgetName) => byType[widgetName] ?? 0;
  int rebuildCount(String widgetName) => rebuildsByType[widgetName] ?? 0;

  String topRebuilds([int limit = 5]) {
    final entries = rebuildsByType.entries
        .where((e) => !e.key.contains('<'))
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries.take(limit).map((e) => '${e.key}:${e.value}').join(',');
  }
}

class _FakeFeedRepository implements FeedRepository {
  final List<Post> feedPosts;
  final List<Post> shortPosts;

  _FakeFeedRepository({
    required this.feedPosts,
    this.shortPosts = const [],
  });

  @override
  Future<FeedPageResult> getPostsPage({
    String? filterTab,
    String? sortBy,
    String? tag,
    String? category,
    String? cursor,
    int limit = 20,
  }) async {
    return FeedPageResult(posts: feedPosts);
  }

  @override
  Future<List<FeedCategory>> getCategories({String? kind}) async => const [
        FeedCategory(slug: 'startup', name: 'Startap', count: 12),
        FeedCategory(slug: 'tech', name: 'Texnologiya', count: 8),
      ];

  @override
  Future<FeedPageResult> getShortsPage({
    String filter = 'for_you',
    String? cursor,
    int limit = 20,
  }) async {
    return FeedPageResult(posts: shortPosts);
  }

  @override
  Future<List<Post>> getPosts({
    String? filterTab,
    String? sortBy,
    String? tag,
    String? cursor,
  }) async =>
      feedPosts;

  @override
  Future<List<Post>> getShorts({String filter = 'for_you', String? cursor}) async =>
      shortPosts;

  @override
  Future<List<Post>> getBookmarks({int limit = 40}) async =>
      feedPosts.where((p) => p.isSaved).toList();

  @override
  Future<Post> createPost({
    required Author author,
    required String content,
    Map<String, dynamic>? contentDoc,
    String? title,
    String postType = 'thought',
    String? contentKind,
    String? topic,
    String? projectStage,
    String? lookingFor,
    String? projectUrl,
    String? videoUrl,
    int? videoDurationSeconds,
    List<String> mediaUrls = const [],
    List<String> tags = const [],
    List<String> tagIds = const [],
  }) async {
    return Post(
      id: 'created_1',
      author: author,
      content: content,
      createdAt: DateTime(2026, 12, 1),
    );
  }

  @override
  Future<Post?> updatePost(
    String postId, {
    String? title,
    required String content,
    Map<String, dynamic>? contentDoc,
    List<String>? tags,
    List<String>? tagIds,
    List<String>? mediaUrls,
  }) async =>
      null;

  @override
  Future<bool> deletePost(String postId) async => true;

  @override
  Future<bool> toggleLike(String postId) async => true;

  @override
  Future<bool> toggleBookmark(String postId) async => true;

  @override
  Future<bool> toggleFollowAuthor(String handle) async => true;

  @override
  Future<int> recordView(String postId) async => 1;

  @override
  Future<List<Comment>> getComments(String postId) async => const [];

  @override
  Future<Comment> addComment(
    String postId,
    Author author,
    String content, {
    String? parentId,
  }) async =>
      Comment(
        id: 'c_1',
        postId: postId,
        author: author,
        content: content,
        createdAt: DateTime(2026, 12, 1),
      );

  @override
  Future<void> toggleCommentLike(String postId, String commentId) async {}
}

class _FakeTagsRepository implements TagsRepository {
  static const List<TagItem> sampleTags = [
    TagItem(id: 't1', name: 'Flutter', slug: 'flutter', usageCount: 120),
    TagItem(id: 't2', name: 'Startap', slug: 'startap', usageCount: 95),
    TagItem(id: 't3', name: 'AI', slug: 'ai', usageCount: 84),
    TagItem(id: 't4', name: 'SaaS', slug: 'saas', usageCount: 60),
  ];

  @override
  Future<List<TagItem>> getTrendingTags({int limit = 12}) async => sampleTags;

  @override
  Future<TagSuggestResponse> suggestTags(String query, {int limit = 8}) async {
    return TagSuggestResponse(
      query: query,
      items: sampleTags,
      exactMatch: false,
      canCreate: false,
    );
  }

  @override
  Future<List<TagItem>> searchTags({
    String query = '',
    String sort = 'trending',
    int limit = 20,
    int offset = 0,
  }) async =>
      sampleTags;

  @override
  Future<TagItem> createTag(String name, {String? description}) async =>
      TagItem(id: 't_new', name: name, slug: name.toLowerCase());
}

class _FakeNotificationsRepository implements NotificationsRepository {
  @override
  Future<List<NotificationItem>> getNotifications() async => const [];

  @override
  Future<int> getUnreadCount() async => 0;

  @override
  Future<void> markAsRead(String id) async {}

  @override
  Future<void> markAllAsRead() async {}
}

class _FakeMessagesStream implements MessagesStream {
  @override
  void Function(String type, Map<String, dynamic> data)? onEvent;
  @override
  void Function()? onConnected;
  @override
  void Function()? onDisconnected;
  @override
  bool isConnected = false;

  @override
  void start() {
    isConnected = true;
    onConnected?.call();
  }

  @override
  void stop() {
    isConnected = false;
    onDisconnected?.call();
  }

  @override
  void dispose() {
    isConnected = false;
  }

  void emit(String type, Map<String, dynamic> data) => onEvent?.call(type, data);
}

class _FakeMessagesRepository implements MessagesRepository {
  final List<Conversation> conversations;
  final Map<String, List<DirectMessage>> messagesByConv;

  _FakeMessagesRepository({
    required this.conversations,
    required this.messagesByConv,
  });

  @override
  ApiClient? get apiClient => null;

  @override
  Future<List<Conversation>> getConversations() async => conversations;

  @override
  Future<Conversation> getOrCreateDirectConversation(String handle) async =>
      conversations.first;

  @override
  Future<MessagesPage> getMessages(
    String conversationId, {
    String? cursor,
    int limit = 30,
  }) async {
    return MessagesPage(
      messages: List.of(messagesByConv[conversationId] ?? const []),
    );
  }

  @override
  Future<List<DirectMessage>> syncMissedMessages(String sinceIso) async =>
      const [];

  @override
  Future<DirectMessage> sendMessage(
    String conversationId,
    String content, {
    String? clientMessageId,
    String? replyToId,
    String messageType = 'text',
    List<String> mediaUrls = const [],
  }) async {
    return DirectMessage(
      id: 'sent_${DateTime.now().microsecondsSinceEpoch}',
      conversationId: conversationId,
      senderId: 'me',
      text: content,
      createdAt: DateTime(2026, 12, 1, 10, 0),
      clientMessageId: clientMessageId,
    );
  }

  @override
  Future<void> markRead(String conversationId, {String? messageId}) async {}

  @override
  Future<void> setTyping(String conversationId, bool isTyping) async {}

  @override
  Future<DirectMessage> editMessage(
    String conversationId,
    String messageId,
    String content,
  ) async {
    final list = messagesByConv[conversationId] ?? const <DirectMessage>[];
    return list.firstWhere((m) => m.id == messageId).applyEdit(text: content);
  }

  @override
  Future<void> deleteMessage(String conversationId, String messageId) async {
    messagesByConv[conversationId]?.removeWhere((m) => m.id == messageId);
  }

  @override
  Future<List<MessageReaction>> toggleReaction(
    String conversationId,
    String messageId,
    String emoji,
  ) async =>
      const [];

  @override
  Future<void> pinMessage(
    String conversationId,
    String messageId, {
    required bool pinned,
  }) async {}

  @override
  Future<int> forwardMessage(
    String conversationId,
    String messageId,
    List<String> targetConversationIds,
  ) async =>
      0;

  @override
  Future<List<DirectMessage>> searchMessages(
    String conversationId,
    String query,
  ) async =>
      (messagesByConv[conversationId] ?? const <DirectMessage>[])
          .where((m) => m.text.contains(query))
          .toList();
}

ApiClient _createMockApiClient() {
  final mockHttp = MockClient((req) async {
    if (req.method == 'POST' && req.url.path.contains('/like')) {
      return http.Response(
        json.encode({
          'success': true,
          'data': {'isLiked': true, 'likesCount': 43},
        }),
        200,
      );
    }
    if (req.method == 'POST' && req.url.path.contains('/bookmark')) {
      return http.Response(
        json.encode({
          'success': true,
          'data': {'isSaved': true},
        }),
        200,
      );
    }
    return http.Response(json.encode({'success': true, 'data': []}), 200);
  });
  return ApiClient(client: mockHttp, baseUrl: 'http://localhost:3000/api');
}

List<Post> _buildRealisticPosts(int count) {
  final baseTime = DateTime(2026, 12, 1, 9, 0);
  return List<Post>.generate(count, (i) {
    final hasMedia = i % 2 == 0;
    final hasProjectLink = i % 3 == 0;
    return Post(
      id: 'post_$i',
      author: Author(
        id: 'author_${i % 6}',
        name: 'Founder ${i % 6} Rustamov',
        handle: 'founder_${i % 6}',
        role: i % 2 == 0 ? 'Product Engineer' : 'Startup Founder',
        verified: i % 3 == 0,
      ),
      title: i % 2 == 0 ? 'Geters MVP #${i + 1}: Tezlik va arxitektura' : null,
      content:
          '<p>Bugun <strong>Geters</strong> mobil ilovasida #flutter #startap '
          'arxitekturasini optimallashtirdik (${i + 1}-post). '
          '<em>Tier A</em> Android qurilmalarda 60fps scroll va minimal memory '
          'sarfi ustida ishlayapmiz — batafsil natijalar tez orada!</p>',
      postType: hasProjectLink ? 'project' : 'thought',
      contentKind: i % 4 == 0 ? 'article' : 'thought',
      projectUrl: hasProjectLink ? 'https://geters.uz/projects/p$i' : null,
      mediaUrls: hasMedia
          ? ['https://cdn.example.com/media/post_$i.jpg']
          : const [],
      topic: i % 2 == 0 ? 'tech' : 'startup',
      createdAt: baseTime.subtract(Duration(minutes: i * 17)),
      likesCount: 42 + i,
      commentsCount: 5 + (i % 7),
      sharesCount: i % 5,
      viewsCount: 1200 + i * 37,
      isLiked: false,
      isSaved: false,
      tags: const ['flutter', 'startap', 'mobile'],
      tagItems: [
        const TagItem(id: 't1', name: 'Flutter', slug: 'flutter'),
        const TagItem(id: 't2', name: 'Startap', slug: 'startap'),
        TagItem(id: 't_${10 + i}', name: 'Topic$i', slug: 'topic-$i'),
      ],
    );
  });
}

List<Post> _buildShortPosts(int count) {
  final baseTime = DateTime(2026, 12, 1, 9, 0);
  return List<Post>.generate(count, (i) {
    return Post(
      id: 'short_$i',
      author: Author(
        id: 's_author_$i',
        name: 'Creator $i',
        handle: 'creator_$i',
        role: 'Builder',
        verified: i.isEven,
      ),
      title: 'Short Demo #$i',
      content: '<p>Tezkor startap maslahati #$i #shorts #flutter</p>',
      postType: 'thought',
      contentKind: 'video',
      videoUrl: 'https://cdn.example.com/shorts/video_$i.mp4',
      videoDurationSeconds: 18 + i,
      isShort: true,
      createdAt: baseTime.subtract(Duration(hours: i)),
      likesCount: 100 + i,
      commentsCount: 12 + i,
      viewsCount: 5400 + i * 120,
      tags: const ['shorts', 'flutter'],
    );
  });
}

List<Conversation> _buildConversations(int count) {
  final base = DateTime(2026, 12, 1, 12, 0);
  return List<Conversation>.generate(count, (i) {
    return Conversation(
      id: 'conv_$i',
      peer: Author(
        id: 'peer_$i',
        name: 'Hamkor $i Karimov',
        handle: 'hamkor_$i',
        role: 'Founder',
        verified: i % 4 == 0,
      ),
      lastMessageText: 'Assalomu alaykum, loyiha bo\'yicha #$i xabar',
      lastMessageAt: base.subtract(Duration(minutes: i * 9)),
      unreadCount: i % 3 == 0 ? 2 : 0,
      isOnline: i % 2 == 0,
    );
  });
}

List<DirectMessage> _buildMessages(String convId, int count) {
  final start = DateTime(2026, 11, 28, 9, 0);
  return List<DirectMessage>.generate(count, (i) {
    return DirectMessage(
      id: 'm_$i',
      conversationId: convId,
      senderId: i.isEven ? 'me' : 'peer_0',
      text: 'Xabar matni #$i — startap va Flutter arxitekturasi muhokamasi.',
      createdAt: start.add(Duration(minutes: i * 45)),
      isRead: true,
    );
  });
}

class _MediaQueryInsetHost extends StatefulWidget {
  final Size size;
  final Widget child;
  final void Function(void Function(double bottomInset)) onControllerReady;

  const _MediaQueryInsetHost({
    super.key,
    required this.size,
    required this.child,
    required this.onControllerReady,
  });

  @override
  State<_MediaQueryInsetHost> createState() => _MediaQueryInsetHostState();
}

class _MediaQueryInsetHostState extends State<_MediaQueryInsetHost> {
  double _bottomInset = 0;

  @override
  void initState() {
    super.initState();
    widget.onControllerReady((next) {
      if (mounted) setState(() => _bottomInset = next);
    });
  }

  @override
  Widget build(BuildContext context) {
    return MediaQuery(
      data: MediaQueryData(
        size: widget.size,
        viewInsets: EdgeInsets.only(bottom: _bottomInset),
      ),
      child: widget.child,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Benchmark 1: Feed scroll & PostCard builds', (tester) async {
    await tester.binding.setSurfaceSize(const Size(440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final apiClient = _createMockApiClient();
    final auth = AuthController(apiClient: apiClient, initialAuthenticated: true);
    final theme = ThemeController();
    final posts = _buildRealisticPosts(24);
    final feedRepo = _FakeFeedRepository(feedPosts: posts);
    final actionCtrl = PostActionController(
      repository: PostActionRepository(apiClient: apiClient),
    );
    final feed = FeedController(
      feedRepo,
      actionController: actionCtrl,
      autoLoad: false,
    );
    final messages = MessagesController(
      repository: _FakeMessagesRepository(conversations: const [], messagesByConv: const {}),
      stream: _FakeMessagesStream(),
    );
    final notifications = NotificationsController(
      _FakeNotificationsRepository(),
      autoLoad: false,
    );
    final tags = TagsController(repository: _FakeTagsRepository());
    addTearDown(() {
      auth.dispose();
      theme.dispose();
      feed.dispose();
      actionCtrl.dispose();
      messages.dispose();
      notifications.dispose();
      tags.dispose();
    });

    await tester.runAsync(() => feed.loadPosts(forceRefresh: true));
    final tracker = _RebuildTracker();
    final sw = Stopwatch()..start();

    await tracker.trackAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: FeedScreen(
            feedController: feed,
            authController: auth,
            themeController: theme,
            messagesController: messages,
            notificationsController: notifications,
            tagsController: tags,
            onMessagesTap: () {},
            onNotificationsTap: () {},
            onMenuTap: (_) {},
            onPostTap: (_) {},
            onAuthorTap: (_) {},
          ),
        ),
      );
      await tester.pump();
    });
    sw.stop();

    final initialUs = sw.elapsedMicroseconds;
    final initTotal = tracker.totalBuilds;
    final initInitial = tracker.initialBuilds;
    final initRebuilds = tracker.rebuilds;
    final initPostCards = tracker.count('PostCard');
    final initHeaders = tracker.count('PostAuthorHeader');
    final initMedia = tracker.count('PostMediaSection');
    final initActionBars = tracker.count('PostInlineActionBar');

    expect(find.byType(PostCard), findsWidgets);

    tracker.resetCounts();
    final scrollSw = Stopwatch()..start();
    await tracker.trackAsync(() async {
      for (var step = 0; step < 4; step++) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -450));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pump();
    });
    scrollSw.stop();

    debugPrint(
      '[BENCH] feed_initial | us=$initialUs total=$initTotal initial=$initInitial rebuilds=$initRebuilds '
      'PostCard=$initPostCards PostAuthorHeader=$initHeaders PostMediaSection=$initMedia '
      'PostInlineActionBar=$initActionBars',
    );
    debugPrint(
      '[BENCH] feed_scroll_4x450 | us=${scrollSw.elapsedMicroseconds} total=${tracker.totalBuilds} '
      'initial=${tracker.initialBuilds} rebuilds=${tracker.rebuilds} '
      'PostCard=${tracker.count('PostCard')} PostCard_rebuilds=${tracker.rebuildCount('PostCard')} '
      'PostInlineActionBar=${tracker.count('PostInlineActionBar')} '
      'FeedScreen_rebuilds=${tracker.rebuildCount('FeedScreen')}',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Benchmark 2: Single-post like & bookmark isolation', (tester) async {
    await tester.binding.setSurfaceSize(const Size(440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final apiClient = _createMockApiClient();
    final auth = AuthController(apiClient: apiClient, initialAuthenticated: true);
    final theme = ThemeController();
    final posts = _buildRealisticPosts(24);
    final feedRepo = _FakeFeedRepository(feedPosts: posts);
    final actionCtrl = PostActionController(
      repository: PostActionRepository(apiClient: apiClient),
    );
    final feed = FeedController(
      feedRepo,
      actionController: actionCtrl,
      autoLoad: false,
    );
    final messages = MessagesController(
      repository: _FakeMessagesRepository(conversations: const [], messagesByConv: const {}),
      stream: _FakeMessagesStream(),
    );
    final notifications = NotificationsController(
      _FakeNotificationsRepository(),
      autoLoad: false,
    );
    final tags = TagsController(repository: _FakeTagsRepository());
    addTearDown(() {
      auth.dispose();
      theme.dispose();
      feed.dispose();
      actionCtrl.dispose();
      messages.dispose();
      notifications.dispose();
      tags.dispose();
    });

    await tester.runAsync(() => feed.loadPosts(forceRefresh: true));

    final tracker = _RebuildTracker();
    await tracker.trackAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: FeedScreen(
            feedController: feed,
            authController: auth,
            themeController: theme,
            messagesController: messages,
            notificationsController: notifications,
            tagsController: tags,
            onMessagesTap: () {},
            onNotificationsTap: () {},
            onMenuTap: (_) {},
            onPostTap: (_) {},
            onAuthorTap: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
    });

    tracker.resetCounts();
    final likeSw = Stopwatch()..start();
    await tracker.trackAsync(() async {
      await tester.tap(find.byIcon(Icons.favorite_border_rounded).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    });
    likeSw.stop();

    debugPrint(
      '[BENCH] single_post_like | us=${likeSw.elapsedMicroseconds} total=${tracker.totalBuilds} '
      'rebuilds=${tracker.rebuilds} FeedScreen_rebuilds=${tracker.rebuildCount('FeedScreen')} '
      'PostCard_rebuilds=${tracker.rebuildCount('PostCard')} '
      'PostInlineActionBar_rebuilds=${tracker.rebuildCount('PostInlineActionBar')} '
      'PostAuthorHeader_rebuilds=${tracker.rebuildCount('PostAuthorHeader')} '
      'PostMediaSection_rebuilds=${tracker.rebuildCount('PostMediaSection')} '
      'ListenableBuilder_rebuilds=${tracker.rebuildCount('ListenableBuilder')} '
      'ValueListenableBuilder_rebuilds=${tracker.rebuildCount('ValueListenableBuilder')}',
    );
    expect(find.byIcon(Icons.favorite), findsOneWidget);

    tracker.resetCounts();
    final bookmarkSw = Stopwatch()..start();
    await tracker.trackAsync(() async {
      await feed.toggleBookmark(posts.first.id);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    });
    bookmarkSw.stop();

    debugPrint(
      '[BENCH] single_post_bookmark | us=${bookmarkSw.elapsedMicroseconds} total=${tracker.totalBuilds} '
      'rebuilds=${tracker.rebuilds} FeedScreen_rebuilds=${tracker.rebuildCount('FeedScreen')} '
      'PostCard_rebuilds=${tracker.rebuildCount('PostCard')} '
      'PostInlineActionBar_rebuilds=${tracker.rebuildCount('PostInlineActionBar')} '
      'ListenableBuilder_rebuilds=${tracker.rebuildCount('ListenableBuilder')} '
      'ValueListenableBuilder_rebuilds=${tracker.rebuildCount('ValueListenableBuilder')}',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Benchmark 3: Chat list scroll & incoming message append', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final convs = _buildConversations(40);
    final messagesMap = {
      'conv_0': _buildMessages('conv_0', 80),
    };
    final repo = _FakeMessagesRepository(
      conversations: convs,
      messagesByConv: messagesMap,
    );
    final stream = _FakeMessagesStream();
    final controller = MessagesController(repository: repo, stream: stream);
    addTearDown(controller.dispose);
    await controller.setActiveUser('me');
    await controller.loadConversations();

    // 3a. MessagesScreen conversation list scroll
    final tracker = _RebuildTracker();
    await tracker.trackAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: MessagesScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
    });

    tracker.resetCounts();
    final convScrollSw = Stopwatch()..start();
    await tracker.trackAsync(() async {
      for (var i = 0; i < 3; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -350));
        await tester.pump(const Duration(milliseconds: 16));
      }
    });
    convScrollSw.stop();

    debugPrint(
      '[BENCH] messages_list_scroll | us=${convScrollSw.elapsedMicroseconds} total=${tracker.totalBuilds} '
      'initial=${tracker.initialBuilds} rebuilds=${tracker.rebuilds} '
      'MessagesScreen_rebuilds=${tracker.rebuildCount('MessagesScreen')} '
      'AppAvatar=${tracker.count('AppAvatar')}',
    );

    // 3b. ChatDetailScreen scroll + incoming SSE message append
    tracker.resetAll();
    await tracker.trackAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: ChatDetailScreen(
            conversation: convs.first,
            controller: controller,
          ),
        ),
      );
      await tester.pumpAndSettle();
    });

    tracker.resetCounts();
    final chatScrollSw = Stopwatch()..start();
    await tracker.trackAsync(() async {
      for (var i = 0; i < 3; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, 350));
        await tester.pump(const Duration(milliseconds: 16));
      }
    });
    chatScrollSw.stop();

    debugPrint(
      '[BENCH] chat_detail_scroll | us=${chatScrollSw.elapsedMicroseconds} total=${tracker.totalBuilds} '
      'initial=${tracker.initialBuilds} rebuilds=${tracker.rebuilds} '
      'ChatDetailScreen_rebuilds=${tracker.rebuildCount('ChatDetailScreen')} '
      'RepaintBoundary=${tracker.count('RepaintBoundary')}',
    );

    // Scroll back to bottom (newest) then append incoming message
    await tracker.trackAsync(() async {
      await tester.drag(find.byType(ListView), const Offset(0, -1200));
      await tester.pumpAndSettle();
    });

    tracker.resetCounts();
    final appendSw = Stopwatch()..start();
    await tracker.trackAsync(() async {
      stream.emit('message:new', {
        'conversationId': 'conv_0',
        'message': {
          'id': 'm_incoming_999',
          'conversationId': 'conv_0',
          'senderId': 'peer_0',
          'content': 'Yangi realtime xabar keldi!',
          'createdAt': DateTime(2026, 12, 1, 12, 5).toIso8601String(),
        },
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    });
    appendSw.stop();

    debugPrint(
      '[BENCH] chat_incoming_append | us=${appendSw.elapsedMicroseconds} total=${tracker.totalBuilds} '
      'initial=${tracker.initialBuilds} rebuilds=${tracker.rebuilds} '
      'ChatDetailScreen_rebuilds=${tracker.rebuildCount('ChatDetailScreen')} '
      'ListenableBuilder_rebuilds=${tracker.rebuildCount('ListenableBuilder')} '
      'Text_rebuilds=${tracker.rebuildCount('Text')} '
      'RepaintBoundary_rebuilds=${tracker.rebuildCount('RepaintBoundary')}',
    );
    expect(find.text('Yangi realtime xabar keldi!'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Benchmark 4: CreatePostScreen & ChatDetailScreen keyboard viewInsets 0->280->0', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final apiClient = _createMockApiClient();
    final auth = AuthController(apiClient: apiClient, initialAuthenticated: true);
    final feed = FeedController(
      _FakeFeedRepository(feedPosts: const []),
      autoLoad: false,
    );
    final tags = TagsController(repository: _FakeTagsRepository());
    await tags.loadTrending();
    addTearDown(() {
      auth.dispose();
      feed.dispose();
      tags.dispose();
    });

    late void Function(double) setCreateInset;

    final tracker = _RebuildTracker();
    await tracker.trackAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: _MediaQueryInsetHost(
            key: const ValueKey('create_inset_host'),
            size: const Size(440, 900),
            onControllerReady: (fn) => setCreateInset = fn,
            child: CreatePostScreen(
              feedController: feed,
              authController: auth,
              tagsController: tags,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    });

    tracker.resetCounts();
    final createSw = Stopwatch()..start();
    await tracker.trackAsync(() async {
      for (final nextInset in [280.0, 0.0]) {
        setCreateInset(nextInset);
        await tester.pump();
      }
    });
    createSw.stop();

    debugPrint(
      '[BENCH] create_post_insets_0_280_0 | us=${createSw.elapsedMicroseconds} total=${tracker.totalBuilds} '
      'rebuilds=${tracker.rebuilds} Scaffold_rebuilds=${tracker.rebuildCount('Scaffold')} '
      'CreatePostScreen_rebuilds=${tracker.rebuildCount('CreatePostScreen')} '
      'KeyboardInsetPadding_rebuilds=${tracker.rebuildCount('KeyboardInsetPadding')} '
      'TextField_rebuilds=${tracker.rebuildCount('TextField')} '
      'DynamicTagSelector_rebuilds=${tracker.rebuildCount('DynamicTagSelector')} '
      'top=${tracker.topRebuilds()}',
    );
    expect(tester.takeException(), isNull);

    // Now ChatDetailScreen viewInsets 0 -> 280 -> 0
    final convs = _buildConversations(1);
    final repo = _FakeMessagesRepository(
      conversations: convs,
      messagesByConv: {'conv_0': _buildMessages('conv_0', 40)},
    );
    final messagesCtrl = MessagesController(
      repository: repo,
      stream: _FakeMessagesStream(),
    );
    addTearDown(messagesCtrl.dispose);
    await messagesCtrl.setActiveUser('me');

    late void Function(double) setChatInset;

    tracker.resetAll();
    await tracker.trackAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: _MediaQueryInsetHost(
            key: const ValueKey('chat_inset_host'),
            size: const Size(440, 900),
            onControllerReady: (fn) => setChatInset = fn,
            child: ChatDetailScreen(
              conversation: convs.first,
              controller: messagesCtrl,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    });

    tracker.resetCounts();
    final chatInsetSw = Stopwatch()..start();
    await tracker.trackAsync(() async {
      for (final nextInset in [280.0, 0.0]) {
        setChatInset(nextInset);
        await tester.pump();
      }
    });
    chatInsetSw.stop();

    debugPrint(
      '[BENCH] chat_detail_insets_0_280_0 | us=${chatInsetSw.elapsedMicroseconds} total=${tracker.totalBuilds} '
      'rebuilds=${tracker.rebuilds} Scaffold_rebuilds=${tracker.rebuildCount('Scaffold')} '
      'ChatDetailScreen_rebuilds=${tracker.rebuildCount('ChatDetailScreen')} '
      'KeyboardInsetPadding_rebuilds=${tracker.rebuildCount('KeyboardInsetPadding')} '
      'ListView_rebuilds=${tracker.rebuildCount('ListView')} '
      'TextField_rebuilds=${tracker.rebuildCount('TextField')} '
      'top=${tracker.topRebuilds()}',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Benchmark 5: Theme switch (Light <-> Dark)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final apiClient = _createMockApiClient();
    final auth = AuthController(apiClient: apiClient, initialAuthenticated: true);
    final theme = ThemeController();
    await theme.setThemeMode(ThemeMode.light);
    final posts = _buildRealisticPosts(12);
    final feed = FeedController(
      _FakeFeedRepository(feedPosts: posts),
      actionController: PostActionController(
        repository: PostActionRepository(apiClient: apiClient),
      ),
      autoLoad: false,
    );
    await feed.loadPosts(forceRefresh: true);
    final messages = MessagesController(
      repository: _FakeMessagesRepository(conversations: const [], messagesByConv: const {}),
      stream: _FakeMessagesStream(),
    );
    final notifications = NotificationsController(
      _FakeNotificationsRepository(),
      autoLoad: false,
    );
    final tags = TagsController(repository: _FakeTagsRepository());
    addTearDown(() {
      auth.dispose();
      theme.dispose();
      feed.dispose();
      messages.dispose();
      notifications.dispose();
      tags.dispose();
    });

    final tracker = _RebuildTracker();
    await tracker.trackAsync(() async {
      await tester.pumpWidget(
        ListenableBuilder(
          listenable: theme,
          builder: (context, _) => MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: theme.themeMode,
            home: MainShellScreen(
              themeController: theme,
              authController: auth,
              feedController: feed,
              tagsController: tags,
              notificationsController: notifications,
              messagesController: messages,
              callsController: CallsController(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    });

    tracker.resetCounts();
    final toDarkSw = Stopwatch()..start();
    await tracker.trackAsync(() async {
      await theme.setThemeMode(ThemeMode.dark);
      await tester.pump();
      await tester.pumpAndSettle();
    });
    toDarkSw.stop();

    debugPrint(
      '[BENCH] theme_light_to_dark | us=${toDarkSw.elapsedMicroseconds} total=${tracker.totalBuilds} '
      'rebuilds=${tracker.rebuilds} MainShellScreen_rebuilds=${tracker.rebuildCount('MainShellScreen')} '
      'FeedScreen_rebuilds=${tracker.rebuildCount('FeedScreen')} '
      'PostCard_rebuilds=${tracker.rebuildCount('PostCard')}',
    );

    tracker.resetCounts();
    final toLightSw = Stopwatch()..start();
    await tracker.trackAsync(() async {
      await theme.setThemeMode(ThemeMode.light);
      await tester.pump();
      await tester.pumpAndSettle();
    });
    toLightSw.stop();

    debugPrint(
      '[BENCH] theme_dark_to_light | us=${toLightSw.elapsedMicroseconds} total=${tracker.totalBuilds} '
      'rebuilds=${tracker.rebuilds} MainShellScreen_rebuilds=${tracker.rebuildCount('MainShellScreen')} '
      'FeedScreen_rebuilds=${tracker.rebuildCount('FeedScreen')} '
      'PostCard_rebuilds=${tracker.rebuildCount('PostCard')}',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Benchmark 6: Shorts page swipes', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final apiClient = _createMockApiClient();
    final auth = AuthController(apiClient: apiClient, initialAuthenticated: true);
    final shorts = _buildShortPosts(10);
    final feed = FeedController(
      _FakeFeedRepository(feedPosts: const [], shortPosts: shorts),
      actionController: PostActionController(
        repository: PostActionRepository(apiClient: apiClient),
      ),
      autoLoad: false,
    );
    final tags = TagsController(repository: _FakeTagsRepository());
    addTearDown(() {
      auth.dispose();
      feed.dispose();
      tags.dispose();
    });

    final tracker = _RebuildTracker();
    await tracker.trackAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: ShortsScreen(
            feedController: feed,
            authController: auth,
            tagsController: tags,
          ),
        ),
      );
      await tester.pumpAndSettle();
    });
    expect(find.byType(ShortPageCard), findsWidgets);

    tracker.resetCounts();
    final swipeSw = Stopwatch()..start();
    await tracker.trackAsync(() async {
      for (var i = 0; i < 3; i++) {
        await tester.drag(find.byType(PageView), const Offset(0, -650));
        await tester.pumpAndSettle();
      }
    });
    swipeSw.stop();

    debugPrint(
      '[BENCH] shorts_swipe_3x | us=${swipeSw.elapsedMicroseconds} total=${tracker.totalBuilds} '
      'initial=${tracker.initialBuilds} rebuilds=${tracker.rebuilds} '
      'ShortsScreen_rebuilds=${tracker.rebuildCount('ShortsScreen')} '
      'ShortPageCard_total=${tracker.count('ShortPageCard')} '
      'ShortPageCard_rebuilds=${tracker.rebuildCount('ShortPageCard')} '
      'AppVideoPlayer_total=${tracker.count('AppVideoPlayer')} '
      'AppVideoPlayer_rebuilds=${tracker.rebuildCount('AppVideoPlayer')}',
    );
    expect(find.textContaining('Short Demo #3'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
