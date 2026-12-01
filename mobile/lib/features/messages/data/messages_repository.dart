import '../../../core/network/api_client.dart';
import '../models/conversation.dart';

class MessagesPage {
  final List<DirectMessage> messages;
  final DateTime? peerLastReadAt;
  final DateTime? peerLastReadMessageAt;
  final bool hasMore;
  final String? nextCursor;
  final DirectMessage? pinnedMessage;

  const MessagesPage({
    required this.messages,
    this.peerLastReadAt,
    this.peerLastReadMessageAt,
    this.hasMore = false,
    this.nextCursor,
    this.pinnedMessage,
  });
}

/// Talks to the platform's real messaging API
/// (`/api/messages/*`), which is the same surface the web client uses.
abstract class MessagesRepository {
  ApiClient? get apiClient => null;
  Future<List<Conversation>> getConversations();
  Future<Conversation> getOrCreateDirectConversation(String handle);
  Future<MessagesPage> getMessages(
    String conversationId, {
    String? cursor,
    int limit = 30,
  });

  /// Messages received after [sinceIso], used to fill the gap after a dropped
  /// realtime connection.
  Future<List<DirectMessage>> syncMissedMessages(String sinceIso);

  Future<DirectMessage> sendMessage(
    String conversationId,
    String content, {
    String? clientMessageId,
    String? replyToId,
    String messageType = 'text',
    List<String> mediaUrls = const [],
  });
  Future<void> markRead(String conversationId, {String? messageId});
  Future<void> setTyping(String conversationId, bool isTyping);

  Future<DirectMessage> editMessage(
    String conversationId,
    String messageId,
    String content,
  );
  Future<void> deleteMessage(String conversationId, String messageId);
  Future<List<MessageReaction>> toggleReaction(
    String conversationId,
    String messageId,
    String emoji,
  );
  Future<void> pinMessage(
    String conversationId,
    String messageId, {
    required bool pinned,
  });
  Future<int> forwardMessage(
    String conversationId,
    String messageId,
    List<String> targetConversationIds,
  );
  Future<List<DirectMessage>> searchMessages(
    String conversationId,
    String query,
  );
}

class MessagesRepositoryImpl implements MessagesRepository {
  final ApiClient _apiClient;

  MessagesRepositoryImpl({ApiClient? apiClient})
      : _apiClient = apiClient ?? ApiClient();

  @override
  ApiClient? get apiClient => _apiClient;

  @override
  Future<List<Conversation>> getConversations() async {
    final decoded = await _apiClient.get('/messages/conversations');
    final data = decoded['data'] as Map<String, dynamic>? ?? const {};
    final raw = data['conversations'] as List<dynamic>? ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(Conversation.fromJson)
        .where((c) => c.id.isNotEmpty)
        .toList();
  }

  @override
  Future<Conversation> getOrCreateDirectConversation(String handle) async {
    final cleanHandle = handle.replaceFirst('@', '').trim();
    final decoded = await _apiClient.post(
      '/messages/conversations',
      body: {'recipientHandle': cleanHandle},
    );
    final data = decoded['data'] as Map<String, dynamic>? ?? const {};
    final raw = data['conversation'];
    if (raw is! Map<String, dynamic>) {
      throw const ApiException('Suhbat ma’lumotlari qaytarilmadi');
    }
    return Conversation.fromJson(raw);
  }

  @override
  Future<MessagesPage> getMessages(
    String conversationId, {
    String? cursor,
    int limit = 30,
  }) async {
    final decoded = await _apiClient.get(
      '/messages/conversations/$conversationId/messages',
      queryParameters: {
        'limit': '$limit',
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
    );
    final data = decoded['data'] as Map<String, dynamic>? ?? const {};
    final raw = data['messages'] as List<dynamic>? ?? const [];
    final rawPinned = data['pinnedMessage'];
    return MessagesPage(
      messages: raw
          .whereType<Map<String, dynamic>>()
          .map(DirectMessage.fromJson)
          .toList(),
      peerLastReadAt: _parseDate(data['peerLastReadAt']),
      peerLastReadMessageAt: _parseDate(data['peerLastReadMessageAt']),
      hasMore: data['hasMore'] as bool? ?? false,
      nextCursor: data['nextCursor']?.toString(),
      pinnedMessage: rawPinned is Map<String, dynamic>
          ? DirectMessage.fromJson(rawPinned)
          : null,
    );
  }

  @override
  Future<List<DirectMessage>> syncMissedMessages(String sinceIso) async {
    final decoded = await _apiClient.get(
      '/messages/sync',
      queryParameters: {'since': sinceIso},
    );
    final data = decoded['data'] as Map<String, dynamic>? ?? const {};
    final raw = data['messages'] as List<dynamic>? ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(DirectMessage.fromJson)
        .toList();
  }

  @override
  Future<DirectMessage> sendMessage(
    String conversationId,
    String content, {
    String? clientMessageId,
    String? replyToId,
    String messageType = 'text',
    List<String> mediaUrls = const [],
  }) async {
    final decoded = await _apiClient.post(
      '/messages/conversations/$conversationId/messages',
      body: {
        'content': content,
        'messageType': messageType,
        if (mediaUrls.isNotEmpty) 'mediaUrls': mediaUrls,
        if (clientMessageId != null && clientMessageId.isNotEmpty)
          'clientMessageId': clientMessageId,
        if (replyToId != null && replyToId.isNotEmpty) 'replyToId': replyToId,
      },
    );
    final data = decoded['data'] as Map<String, dynamic>? ?? const {};
    final raw = data['message'];
    if (raw is! Map<String, dynamic>) {
      throw const ApiException('Xabar yuborilmadi');
    }
    // Own outgoing messages stay unread until the peer opens the chat.
    return DirectMessage.fromJson(raw).copyWith(isPending: false, isRead: false);
  }

  @override
  Future<void> markRead(String conversationId, {String? messageId}) async {
    await _apiClient.post(
      '/messages/conversations/$conversationId/read',
      body: {
        if (messageId != null && messageId.isNotEmpty) 'messageId': messageId,
      },
    );
  }

  @override
  Future<void> setTyping(String conversationId, bool isTyping) async {
    await _apiClient.post(
      '/messages/conversations/$conversationId/typing',
      body: {'isTyping': isTyping},
    );
  }

  @override
  Future<DirectMessage> editMessage(
    String conversationId,
    String messageId,
    String content,
  ) async {
    final decoded = await _apiClient.patch(
      '/messages/conversations/$conversationId/messages/$messageId',
      body: {'content': content},
    );
    final data = decoded['data'] as Map<String, dynamic>? ?? const {};
    final raw = data['message'];
    if (raw is! Map<String, dynamic>) {
      throw const ApiException('Xabar tahrirlanmadi');
    }
    return DirectMessage.fromJson(raw);
  }

  @override
  Future<void> deleteMessage(String conversationId, String messageId) async {
    await _apiClient.delete(
      '/messages/conversations/$conversationId/messages/$messageId',
    );
  }

  @override
  Future<List<MessageReaction>> toggleReaction(
    String conversationId,
    String messageId,
    String emoji,
  ) async {
    final decoded = await _apiClient.post(
      '/messages/conversations/$conversationId/messages/$messageId/reactions',
      body: {'emoji': emoji},
    );
    final data = decoded['data'] as Map<String, dynamic>? ?? const {};
    final raw = data['reactions'] as List<dynamic>? ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(MessageReaction.fromJson)
        .where((r) => r.isValid)
        .toList();
  }

  @override
  Future<void> pinMessage(
    String conversationId,
    String messageId, {
    required bool pinned,
  }) async {
    if (pinned) {
      await _apiClient.post(
        '/messages/conversations/$conversationId/pin',
        body: {'messageId': messageId},
      );
    } else {
      await _apiClient.delete('/messages/conversations/$conversationId/pin');
    }
  }

  @override
  Future<int> forwardMessage(
    String conversationId,
    String messageId,
    List<String> targetConversationIds,
  ) async {
    final decoded = await _apiClient.post(
      '/messages/conversations/$conversationId/messages/$messageId/forward',
      body: {'conversationIds': targetConversationIds},
    );
    final data = decoded['data'] as Map<String, dynamic>? ?? const {};
    return (data['forwarded'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<List<DirectMessage>> searchMessages(
    String conversationId,
    String query,
  ) async {
    final decoded = await _apiClient.get(
      '/messages/conversations/$conversationId/search',
      queryParameters: {'q': query},
    );
    final data = decoded['data'] as Map<String, dynamic>? ?? const {};
    final raw = data['messages'] as List<dynamic>? ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(DirectMessage.fromJson)
        .toList();
  }

  static DateTime? _parseDate(Object? value) {
    final raw = value?.toString();
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }
}
