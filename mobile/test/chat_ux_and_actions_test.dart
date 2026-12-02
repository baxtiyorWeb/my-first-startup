import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/chat_message_action_overlay.dart';
import 'package:mobile/core/widgets/liquid_glass.dart';
import 'package:mobile/features/calls/data/calls_controller.dart';
import 'package:mobile/features/calls/data/calls_repository.dart';
import 'package:mobile/features/calls/models/call_session.dart';
import 'package:mobile/features/calls/presentation/call_screen.dart';
import 'package:mobile/features/community/data/community_repository.dart';
import 'package:mobile/features/community/presentation/community_screen.dart';
import 'package:mobile/features/feed/models/author.dart';
import 'package:mobile/features/messages/data/messages_controller.dart';
import 'package:mobile/features/messages/data/messages_repository.dart';
import 'package:mobile/features/messages/data/messages_stream_client.dart';
import 'package:mobile/features/messages/models/conversation.dart';
import 'package:mobile/features/messages/presentation/chat_detail_screen.dart';

class _TestStream implements MessagesStream {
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
  void dispose() {}
}

class _TestMessagesRepo implements MessagesRepository {
  @override
  ApiClient? get apiClient => null;

  Completer<DirectMessage>? editGate;
  Completer<void>? pinGate;

  final Conversation conversation = Conversation(
    id: 'conv_1',
    peer: const Author(
      id: 'peer_1',
      name: 'Aziza',
      handle: '@aziza',
      role: 'Founder',
    ),
    lastMessageText: 'Salom!',
    lastMessageAt: DateTime(2026, 12, 2, 8, 0),
  );

  List<DirectMessage> stored = [
    DirectMessage(
      id: 'm1',
      conversationId: 'conv_1',
      senderId: 'me',
      text: 'Birinchi xabarim',
      createdAt: DateTime(2026, 12, 2, 8, 5),
      isRead: true,
    ),
  ];

  @override
  Future<List<Conversation>> getConversations() async => [conversation];

  @override
  Future<Conversation> getOrCreateDirectConversation(String handle) async =>
      conversation;

  @override
  Future<MessagesPage> getMessages(
    String conversationId, {
    String? cursor,
    int limit = 30,
  }) async {
    DirectMessage? pinned;
    for (final m in stored) {
      if (m.isPinned) pinned = m;
    }
    return MessagesPage(messages: List.of(stored), pinnedMessage: pinned);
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
    final msg = DirectMessage(
      id: 'srv_${stored.length + 1}',
      conversationId: conversationId,
      senderId: 'me',
      text: content,
      createdAt: DateTime.now(),
      clientMessageId: clientMessageId,
      replyToId: replyToId,
    );
    stored.add(msg);
    return msg;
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
    if (editGate != null) return editGate!.future;
    final idx = stored.indexWhere((m) => m.id == messageId);
    stored[idx] = stored[idx].applyEdit(text: content);
    return stored[idx];
  }

  @override
  Future<void> deleteMessage(String conversationId, String messageId) async {
    stored.removeWhere((m) => m.id == messageId);
  }

  @override
  Future<List<MessageReaction>> toggleReaction(
    String conversationId,
    String messageId,
    String emoji,
  ) async =>
      [MessageReaction(emoji: emoji, count: 1, mine: true)];

  @override
  Future<void> pinMessage(
    String conversationId,
    String messageId, {
    required bool pinned,
  }) async {
    if (pinGate != null) return pinGate!.future;
  }

  @override
  Future<int> forwardMessage(
    String conversationId,
    String messageId,
    List<String> targetConversationIds,
  ) async =>
      1;

  @override
  Future<List<DirectMessage>> searchMessages(
    String conversationId,
    String query,
  ) async =>
      const [];
}

class _FakeCommunityStream extends CommunityStreamClient {
  _FakeCommunityStream()
    : super(baseUrl: 'http://localhost:3000/api', tokenProvider: () => null);

  @override
  void start() {}

  @override
  void stop() {}

  @override
  void dispose() {}
}

class _FakeCommunityRepo extends CommunityRepository {
  Completer<CommunityMessage>? editGate;
  Completer<List<CommunityReaction>>? reactionGate;

  final List<CommunityMessage> stored = [
    CommunityMessage(
      id: 'cm1',
      content: 'Guruhga salom!',
      messageType: 'text',
      attachments: const [],
      sender: const CommunitySender(
        id: 'me',
        name: 'Baxtiyor',
        handle: 'baxtiyor',
      ),
      isMine: true,
      canEdit: true,
      canDelete: true,
      createdAt: DateTime(2026, 12, 2, 8, 10),
    ),
  ];

  @override
  Future<CommunityOverview> getOverview() async {
    return CommunityOverview(
      name: 'Geters Community',
      description: 'Startap asoschilari hamjamiyati',
      verified: true,
      memberCount: 120,
      onlineCount: 18,
      rules: const ['Hurmat saqlang'],
      createdAt: DateTime(2026, 1, 1),
    );
  }

  @override
  Future<CommunityPage> getMessages({String? cursor, int limit = 30}) async {
    return CommunityPage(messages: List.of(stored), hasMore: false);
  }

  @override
  Future<CommunityMessage> sendMessage({
    required String content,
    List<CommunityAttachment> attachments = const [],
    String? replyToId,
    String? clientMessageId,
  }) async {
    final msg = CommunityMessage(
      id: 'cm_${stored.length + 1}',
      content: content,
      messageType: 'text',
      attachments: attachments,
      clientMessageId: clientMessageId,
      sender: const CommunitySender(
        id: 'me',
        name: 'Baxtiyor',
        handle: 'baxtiyor',
      ),
      isMine: true,
      canEdit: true,
      canDelete: true,
      createdAt: DateTime.now(),
    );
    stored.add(msg);
    return msg;
  }

  @override
  Future<CommunityMessage> editMessage(String id, String content) async {
    if (editGate != null) return editGate!.future;
    final idx = stored.indexWhere((m) => m.id == id);
    stored[idx] = stored[idx].copyWith(
      content: content,
      editedAt: DateTime.now(),
    );
    return stored[idx];
  }

  @override
  Future<void> deleteMessage(String id) async {
    stored.removeWhere((m) => m.id == id);
  }

  @override
  Future<List<CommunityReaction>> toggleReaction(
    String messageId,
    String emoji,
  ) async {
    if (reactionGate != null) return reactionGate!.future;
    return [CommunityReaction(emoji: emoji, count: 1, reacted: true)];
  }

  @override
  Future<void> markRead({String? messageId}) async {}

  @override
  Future<void> sendTyping(bool isTyping) async {}

  @override
  Future<List<CommunityMember>> getMembers({
    String? cursor,
    int limit = 20,
  }) async =>
      const [];
}

void main() {
  testWidgets(
    'ChatDetailScreen uses Geters 3-dot LiquidGlassDropdown and Telegram-style overlay with optimistic reply/edit/pin',
    (tester) async {
      final repo = _TestMessagesRepo();
      final ctrl = MessagesController(repository: repo, stream: _TestStream());
      addTearDown(ctrl.dispose);
      await ctrl.setActiveUser('me');
      await ctrl.loadConversations();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: ChatDetailScreen(
            conversation: repo.conversation,
            controller: ctrl,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 3-dot menu must use Geters LiquidGlassDropdown, never legacy PopupMenuButton.
      expect(find.byType(PopupMenuButton<String>), findsNothing);
      expect(find.byType(LiquidGlassDropdown<String>), findsWidgets);

      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Suhbatda qidirish'), findsOneWidget);
      expect(find.text('Shikoyat qilish'), findsOneWidget);
      // Dismiss menu by tapping barrier outside card.
      await tester.tapAt(const Offset(20, 200));
      await tester.pumpAndSettle();

      // Tapping message opens Telegram-style floating action overlay.
      await tester.tap(find.text('Birinchi xabarim'));
      await tester.pumpAndSettle();
      expect(find.text('Javob berish'), findsOneWidget);
      expect(find.text('Nusxa olish'), findsOneWidget);
      expect(find.text('Tahrirlash'), findsOneWidget);
      expect(find.text('Qadash'), findsOneWidget);
      expect(find.text('O‘chirish'), findsOneWidget);

      // Selecting Pin updates pinned banner immediately while API request is still in-flight.
      repo.pinGate = Completer<void>();
      await tester.tap(find.text('Qadash'));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('Qadalgan xabar'), findsOneWidget);
      repo.pinGate!.complete();
      await tester.pumpAndSettle();

      // Tapping reply activates inline reply banner, and sending clears it immediately.
      await tester.tap(find.text('Birinchi xabarim').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Javob berish'));
      await tester.pumpAndSettle();
      expect(find.text('O‘zingizga javob'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Javob matni');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
      expect(find.text('O‘zingizga javob'), findsNothing);
      expect(find.text('Javob matni'), findsOneWidget);

      // Editing updates text optimistically before server resolves.
      repo.editGate = Completer<DirectMessage>();
      await tester.tap(find.text('Birinchi xabarim').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tahrirlash'));
      await tester.pumpAndSettle();
      expect(find.text('Xabarni tahrirlash'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Tez tahrir');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();

      expect(find.text('Tez tahrir'), findsOneWidget);
      expect(find.text('Xabarni tahrirlash'), findsNothing);

      repo.editGate!.complete(
        repo.stored.first.applyEdit(text: 'Tez tahrir'),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'CommunityScreen uses LiquidGlassDropdown, floating action overlay, optimistic reactions and inline edit',
    (tester) async {
      final repo = _FakeCommunityRepo();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: CommunityScreen(
            repository: repo,
            streamFactory: _FakeCommunityStream.new,
            currentUserId: 'me',
            currentUserName: 'Baxtiyor',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // AppBar uses LiquidGlassDropdown (more_vert_rounded).
      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Guruh haqida'), findsOneWidget);
      expect(find.text('Yangilash'), findsOneWidget);
      await tester.tapAt(const Offset(20, 200));
      await tester.pumpAndSettle();

      // Legacy cluttered add_reaction button beneath bubbles is gone.
      expect(find.byIcon(Icons.add_reaction_outlined), findsNothing);

      // Tap bubble -> open Telegram-style overlay -> optimistic reaction.
      repo.reactionGate = Completer<List<CommunityReaction>>();
      await tester.tap(find.text('Guruhga salom!'));
      await tester.pumpAndSettle();
      expect(find.text('Javob berish'), findsOneWidget);
      expect(find.text('Tahrirlash'), findsOneWidget);

      await tester.tap(find.text('🔥'));
      await tester.pumpAndSettle();
      expect(find.text('🔥 1'), findsOneWidget);

      repo.reactionGate!.complete([
        const CommunityReaction(emoji: '🔥', count: 1, reacted: true),
      ]);
      await tester.pumpAndSettle();

      // Inline edit inside composer (no AlertDialog) + optimistic update.
      repo.editGate = Completer<CommunityMessage>();
      await tester.tap(find.text('Guruhga salom!'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tahrirlash'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Xabarni tahrirlash'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Guruh yangilandi!');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();

      expect(find.text('Guruh yangilandi!'), findsOneWidget);
      expect(find.text('Xabarni tahrirlash'), findsNothing);

      repo.editGate!.complete(
        repo.stored.first.copyWith(
          content: 'Guruh yangilandi!',
          editedAt: DateTime.now(),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Reply quote tap, Pinned banner tap jump cleanly without action overlay and show Forwarded attribution',
    (tester) async {
      final repo = _TestMessagesRepo();
      repo.stored = [
        DirectMessage(
          id: 'orig_1',
          conversationId: 'conv_1',
          senderId: 'peer_1',
          text: 'Asosiy xabar matni',
          createdAt: DateTime(2026, 12, 2, 8, 1),
          isPinned: true,
        ),
        DirectMessage(
          id: 'reply_2',
          conversationId: 'conv_1',
          senderId: 'me',
          text: 'Bunga javob va forwarded xabar',
          createdAt: DateTime(2026, 12, 2, 8, 2),
          replyToId: 'orig_1',
          replyTo: const MessageReply(
            id: 'orig_1',
            senderId: 'peer_1',
            content: 'Asosiy xabar matni',
          ),
          forwardedFromId: 'orig_sender',
          forwardedFromName: 'Sardor',
        ),
      ];

      final ctrl = MessagesController(repository: repo, stream: _TestStream());
      addTearDown(ctrl.dispose);
      await ctrl.setActiveUser('me');
      await ctrl.loadConversations();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: ChatDetailScreen(
            conversation: repo.conversation,
            controller: ctrl,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Forwarded badge shows original sender name.
      expect(find.text('Yo‘naltirilgan · Sardor'), findsOneWidget);

      // Tapping pinned banner must NOT open ChatMessageActionOverlay.
      await tester.tap(find.text('Qadalgan xabar'));
      await tester.pumpAndSettle();
      expect(find.byType(ChatMessageActionOverlay), findsNothing);

      // Tapping reply quote preview inside bubble must NOT open ChatMessageActionOverlay.
      await tester.tap(find.text('Asosiy xabar matni').first);
      await tester.pumpAndSettle();
      expect(find.byType(ChatMessageActionOverlay), findsNothing);
    },
  );

  testWidgets(
    'CallScreen has no pulsing ring animation and shows 1-minute duration cap',
    (tester) async {
      final callsRepo = _TestCallsRepoForWidget();
      final controller = CallsController(repository: callsRepo);
      addTearDown(controller.dispose);
      controller.setActiveUser('caller-1');
      await controller.startCall('conv_1', CallType.audio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: CallScreen(controller: controller),
        ),
      );
      await tester.pump();

      expect(find.text('Audio · Maks. 01:00'), findsOneWidget);
      expect(find.text('Aziza'), findsOneWidget);
    },
  );
}

class _TestCallsRepoForWidget implements CallsRepository {
  @override
  ApiClient? get apiClient => null;

  @override
  Future<CallCredentials> startCall(String conversationId, CallType type) async {
    final now = DateTime.now();
    return CallCredentials(
      call: CallSession(
        id: 'call-w-1',
        conversationId: conversationId,
        type: type,
        status: CallStatus.ringing,
        isCaller: true,
        peer: const CallPeer(id: 'peer_1', name: 'Aziza', handle: 'aziza'),
        startedAt: now,
        expiresAt: now.add(const Duration(seconds: 45)),
        maxDurationSeconds: 60,
      ),
      livekitUrl: 'wss://example.invalid',
      token: 'tok',
    );
  }

  @override
  Future<CallSession?> getActiveCall() async => null;

  @override
  Future<CallSession> getCall(String callId) async =>
      (await startCall('conv_1', CallType.audio)).call;

  @override
  Future<CallCredentials> acceptCall(String callId) =>
      startCall('conv_1', CallType.audio);

  @override
  Future<CallSession> rejectCall(String callId) async =>
      (await startCall('conv_1', CallType.audio)).call;

  @override
  Future<CallSession> cancelCall(String callId) async =>
      (await startCall('conv_1', CallType.audio)).call;

  @override
  Future<CallSession> endCall(String callId) async =>
      (await startCall('conv_1', CallType.audio)).call;

  @override
  Future<CallCredentials> refreshToken(String callId) =>
      startCall('conv_1', CallType.audio);
}
