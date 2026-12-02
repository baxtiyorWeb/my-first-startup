import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/cache/local_cache_store.dart';
import 'package:mobile/core/navigation/deep_link_router.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/theme/theme_controller.dart';
import 'package:mobile/core/widgets/app_qr_code.dart';
import 'package:mobile/features/auth/data/auth_controller.dart';
import 'package:mobile/features/feed/data/feed_controller.dart';
import 'package:mobile/features/feed/data/feed_repository.dart';
import 'package:mobile/features/feed/data/post_action_controller.dart';
import 'package:mobile/features/feed/data/post_action_repository.dart';
import 'package:mobile/features/feed/models/author.dart';
import 'package:mobile/features/feed/models/post.dart';
import 'package:mobile/features/messages/data/messages_controller.dart';
import 'package:mobile/features/notifications/data/notifications_repository.dart';
import 'package:mobile/features/profile/data/profile_repository.dart';
import 'package:mobile/features/profile/models/user_profile.dart';
import 'package:mobile/features/profile/presentation/profile_screen.dart';
import 'package:mobile/features/settings/data/settings_repository.dart';
import 'package:mobile/features/settings/presentation/blocked_users_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeProfileRepository extends ProfileRepository {
  final PublicProfilePayload payload;
  String? requestedHandle;

  _FakeProfileRepository(this.payload);

  @override
  Future<PublicProfilePayload> getProfileByHandle(String rawHandle) async {
    requestedHandle = rawHandle;
    return payload;
  }
}

class _FakeSettingsRepository extends SettingsRepository {
  List<BlockedUser> users;
  String? unblockedId;

  _FakeSettingsRepository(this.users);

  @override
  Future<List<BlockedUser>> getBlockedUsers() async => users;

  @override
  Future<void> unblockUser(String userId) async {
    unblockedId = userId;
    users = users.where((u) => u.id != userId).toList(growable: false);
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AppDeepLinkParser', () {
    test('parses web Universal/App Links with optional locale and dashboard prefix', () {
      final p1 = AppDeepLinkParser.parse('https://www.geters.uz/dashboard/posts/abc_123');
      expect(p1?.route, AppDeepLinkRoute.post);
      expect(p1?.postId, 'abc_123');

      final p2 = AppDeepLinkParser.parse('https://geters.uz/uz/posts/xyz_9');
      expect(p2?.route, AppDeepLinkRoute.post);
      expect(p2?.postId, 'xyz_9');

      final u1 = AppDeepLinkParser.parse('https://www.geters.uz/u/founder');
      expect(u1?.route, AppDeepLinkRoute.profile);
      expect(u1?.handle, 'founder');

      final u2 = AppDeepLinkParser.parse('/dashboard/profile?user=aziza');
      expect(u2?.route, AppDeepLinkRoute.profile);
      expect(u2?.handle, 'aziza');

      final m1 = AppDeepLinkParser.parse('/dashboard/messages?conv=conv_42');
      expect(m1?.route, AppDeepLinkRoute.messages);
      expect(m1?.conversationId, 'conv_42');

      final c1 = AppDeepLinkParser.parse('https://www.geters.uz/dashboard/community');
      expect(c1?.route, AppDeepLinkRoute.community);

      final n1 = AppDeepLinkParser.parse('/dashboard/notifications');
      expect(n1?.route, AppDeepLinkRoute.notifications);
    });

    test('parses custom geters:// scheme and rejects unrelated hosts', () {
      final post = AppDeepLinkParser.parse('geters://posts/p_777');
      expect(post?.route, AppDeepLinkRoute.post);
      expect(post?.postId, 'p_777');

      final profile = AppDeepLinkParser.parse('geters://u/@dilshod');
      expect(profile?.route, AppDeepLinkRoute.profile);
      expect(profile?.handle, 'dilshod');

      final push = AppDeepLinkParser.fromPushData({
        'link': '/dashboard/posts/fcm_88',
        'postId': 'fcm_88',
      });
      expect(push?.route, AppDeepLinkRoute.post);
      expect(push?.postId, 'fcm_88');

      expect(AppDeepLinkParser.parse('https://evil.example.com/posts/1'), isNull);
    });

    test('parses Yulemdo OAuth callback deep link and HTTPS fallback', () {
      final schemeCallback = AppDeepLinkParser.parse(
        'geters://yulemdo-callback?code=abc123&state=mobile_1',
      );
      expect(schemeCallback?.route, AppDeepLinkRoute.yulemdoCallback);
      expect(schemeCallback?.code, 'abc123');
      expect(schemeCallback?.state, 'mobile_1');

      final httpsCallback = AppDeepLinkParser.parse(
        'https://www.geters.uz/api/auth/yulemdo/callback?code=xyz9&state=mobile_2',
      );
      expect(httpsCallback?.route, AppDeepLinkRoute.yulemdoCallback);
      expect(httpsCallback?.code, 'xyz9');

      final schemeAuthCallback = AppDeepLinkParser.parse(
        'geters://auth/yulemdo/callback?code=def4&state=mobile_3',
      );
      expect(schemeAuthCallback?.route, AppDeepLinkRoute.yulemdoCallback);
      expect(schemeAuthCallback?.code, 'def4');
    });
  });

  test('NotificationsRepositoryImpl parses backend data.items payload correctly', () async {
    final mockHttp = MockClient((request) async {
      return http.Response(
        json.encode({
          'success': true,
          'data': {
            'items': [
              {
                'id': 'notif_1',
                'type': 'comment',
                'title': 'Yangi izoh',
                'message': 'Postga izoh qoldirdi',
                'link': '/dashboard/posts/post_55',
                'isRead': false,
                'createdAt': '2026-11-30T05:00:00.000Z',
                'actor': {
                  'id': 'u_2',
                  'name': 'Aziza',
                  'handle': 'aziza',
                  'role': 'Founder',
                },
              },
            ],
            'unreadCount': 1,
            'nextCursor': null,
          },
        }),
        200,
      );
    });

    final repo = NotificationsRepositoryImpl(
      apiClient: ApiClient(client: mockHttp, baseUrl: 'http://localhost:3000/api'),
    );
    final items = await repo.getNotifications();

    expect(items.length, 1);
    expect(items.first.id, 'notif_1');
    expect(items.first.link, '/dashboard/posts/post_55');
    expect(items.first.actor?.handle, 'aziza');
  });

  test('NotificationsRepositoryImpl uses PATCH for markAllAsRead and markAsRead', () async {
    final recorded = <({String method, Uri url, String body})>[];
    final mockHttp = MockClient((request) async {
      recorded.add((method: request.method, url: request.url, body: request.body));
      return http.Response(json.encode({'success': true}), 200);
    });

    final repo = NotificationsRepositoryImpl(
      apiClient: ApiClient(client: mockHttp, baseUrl: 'http://localhost:3000/api'),
    );

    await repo.markAllAsRead();
    await repo.markAsRead('notif_1');

    expect(recorded, hasLength(2));
    expect(recorded[0].method, 'PATCH');
    expect(recorded[0].url.path, '/api/notifications/read');
    expect(json.decode(recorded[0].body), <String, dynamic>{});

    expect(recorded[1].method, 'PATCH');
    expect(recorded[1].url.path, '/api/notifications/read');
    expect(json.decode(recorded[1].body), {'notificationId': 'notif_1'});
  });

  testWidgets('AppQrCode renders custom QR painter without throwing', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: AppQrCode(data: 'https://www.geters.uz/u/founder'),
          ),
        ),
      ),
    );
    expect(find.byType(AppQrCode), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
  });

  testWidgets('ProfileScreen fetches real peer profile and renders real bio & posts', (tester) async {
    final mockHttp = MockClient((_) async => http.Response('{"success":true,"data":{}}', 200));
    final apiClient = ApiClient(client: mockHttp, baseUrl: 'http://localhost:3000/api');
    final auth = AuthController(apiClient: apiClient, initialAuthenticated: true);
    final cache = LocalCacheStore();
    final actionCtrl = PostActionController(repository: PostActionRepository(apiClient: apiClient));
    final feed = FeedController(
      FeedRepositoryImpl(apiClient: apiClient),
      cacheStore: cache,
      actionController: actionCtrl,
      autoLoad: false,
    );
    final messages = MessagesController();
    final theme = ThemeController();
    addTearDown(() {
      auth.dispose();
      feed.dispose();
      actionCtrl.dispose();
      messages.dispose();
      theme.dispose();
    });

    final peerProfile = UserProfile(
      id: 'peer_1',
      name: 'Aziza Karimova',
      handle: 'aziza',
      role: 'Product Designer',
      bio: 'Real backend bio for Aziza',
      verified: true,
      intent: 'none',
      joinedDate: DateTime(2026, 2, 10),
      postsCount: 1,
      discussionsCount: 2,
      followersCount: 14,
      followingCount: 5,
    );
    final peerPost = Post(
      id: 'peer_post_1',
      author: const Author(
        id: 'peer_1',
        name: 'Aziza Karimova',
        handle: 'aziza',
        role: 'Product Designer',
        verified: true,
      ),
      content: 'Backenddan kelgan real post matni',
      createdAt: DateTime(2026, 11, 29),
    );
    final fakeRepo = _FakeProfileRepository(
      PublicProfilePayload(
        profile: peerProfile,
        isFollowing: true,
        posts: [peerPost],
        discussions: const [],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ProfileScreen(
          feedController: feed,
          authController: auth,
          themeController: theme,
          messagesController: messages,
          targetHandle: 'aziza',
          profileRepository: fakeRepo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(fakeRepo.requestedHandle, 'aziza');
    expect(find.text('Real backend bio for Aziza'), findsWidgets);
    expect(find.text('Backenddan kelgan real post matni'), findsOneWidget);
  });

  testWidgets('BlockedUsersScreen lists blocked user and unblocks on tap', (tester) async {
    final repo = _FakeSettingsRepository([
      BlockedUser(
        id: 'bad_1',
        name: 'Spam Account',
        handle: 'spammer',
        role: 'Member',
        blockedAt: DateTime(2026, 11, 20),
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        home: BlockedUsersScreen(repository: repo),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Spam Account'), findsOneWidget);
    await tester.tap(find.text('Chiqarish'));
    await tester.pumpAndSettle();

    expect(repo.unblockedId, 'bad_1');
    expect(find.text('Spam Account'), findsNothing);
    expect(find.text('Bloklangan foydalanuvchilar yo\'q'), findsOneWidget);
  });
}
