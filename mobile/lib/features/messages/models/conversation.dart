import '../../feed/models/author.dart';

class MessageReaction {
  final String emoji;
  final int count;
  final bool mine;

  const MessageReaction({
    required this.emoji,
    required this.count,
    required this.mine,
  });

  factory MessageReaction.fromJson(Map<String, dynamic> json) {
    return MessageReaction(
      emoji: json['emoji']?.toString() ?? '',
      count: (json['count'] as num?)?.toInt() ?? 0,
      mine: json['mine'] as bool? ?? false,
    );
  }

  bool get isValid => emoji.isNotEmpty && count > 0;
}

class MessageReply {
  final String id;
  final String content;
  final String senderId;
  final String? senderName;
  final bool isDeleted;

  const MessageReply({
    required this.id,
    required this.content,
    required this.senderId,
    this.senderName,
    this.isDeleted = false,
  });

  factory MessageReply.fromJson(Map<String, dynamic> json) {
    return MessageReply(
      id: json['id']?.toString() ?? '',
      content: json['content']?.toString() ?? '',
      senderId: json['senderId']?.toString() ?? '',
      senderName: json['senderName']?.toString(),
      isDeleted: json['isDeleted'] as bool? ?? false,
    );
  }

  String get preview => isDeleted || content.isEmpty ? 'O‘chirilgan xabar' : content;
}

class DirectMessage {
  final String id;
  final String conversationId;
  final String senderId;
  final String text;
  final DateTime createdAt;
  final bool isRead;
  final bool isPending;
  final bool isFailed;

  /// Echoed by the server so a realtime copy can replace the optimistic one
  /// instead of duplicating it.
  final String? clientMessageId;

  /// `text` | `image` | `video` | `audio` | `file` | `system`
  final String messageType;
  final List<String> mediaUrls;
  final String? replyToId;
  final MessageReply? replyTo;
  final DateTime? editedAt;
  final List<MessageReaction> reactions;
  final bool isPinned;
  final String? forwardedFromId;
  final String? forwardedFromName;

  const DirectMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.text,
    required this.createdAt,
    this.isRead = true,
    this.isPending = false,
    this.isFailed = false,
    this.clientMessageId,
    this.messageType = 'text',
    this.mediaUrls = const [],
    this.replyToId,
    this.replyTo,
    this.editedAt,
    this.reactions = const [],
    this.isPinned = false,
    this.forwardedFromId,
    this.forwardedFromName,
  });

  bool get isMedia => mediaUrls.isNotEmpty;
  bool get isImage => messageType == 'image' && mediaUrls.isNotEmpty;
  bool get isVideo => messageType == 'video' && mediaUrls.isNotEmpty;
  bool get isAudio => messageType == 'audio' && mediaUrls.isNotEmpty;
  bool get isEdited => editedAt != null;
  bool get hasReactions => reactions.isNotEmpty;
  bool get isForwarded =>
      forwardedFromName != null && forwardedFromName!.trim().isNotEmpty;

  String get previewText {
    if (text.trim().isNotEmpty) return text;
    switch (messageType) {
      case 'image':
        return '📷 Rasm';
      case 'video':
        return '🎥 Video';
      case 'audio':
        return '🎤 Ovozli xabar';
      case 'file':
        return '📎 Fayl';
      default:
        return '';
    }
  }

  DirectMessage copyWith({
    String? text,
    bool? isRead,
    bool? isPending,
    bool? isFailed,
    String? clientMessageId,
    String? replyToId,
    MessageReply? replyTo,
    List<MessageReaction>? reactions,
    DateTime? editedAt,
    bool? isPinned,
    String? forwardedFromId,
    String? forwardedFromName,
  }) {
    return DirectMessage(
      id: id,
      conversationId: conversationId,
      senderId: senderId,
      text: text ?? this.text,
      createdAt: createdAt,
      isRead: isRead ?? this.isRead,
      isPending: isPending ?? this.isPending,
      isFailed: isFailed ?? this.isFailed,
      clientMessageId: clientMessageId ?? this.clientMessageId,
      messageType: messageType,
      mediaUrls: mediaUrls,
      replyToId: replyToId ?? this.replyToId,
      replyTo: replyTo ?? this.replyTo,
      editedAt: editedAt ?? this.editedAt,
      reactions: reactions ?? this.reactions,
      isPinned: isPinned ?? this.isPinned,
      forwardedFromId: forwardedFromId ?? this.forwardedFromId,
      forwardedFromName: forwardedFromName ?? this.forwardedFromName,
    );
  }

  /// Merges a `message:updated` realtime payload without touching local flags.
  DirectMessage applyEdit({required String text, DateTime? editedAt}) {
    return DirectMessage(
      id: id,
      conversationId: conversationId,
      senderId: senderId,
      text: text,
      createdAt: createdAt,
      isRead: isRead,
      isPending: isPending,
      isFailed: isFailed,
      clientMessageId: clientMessageId,
      messageType: messageType,
      mediaUrls: mediaUrls,
      replyToId: replyToId,
      replyTo: replyTo,
      editedAt: editedAt ?? DateTime.now(),
      reactions: reactions,
      isPinned: isPinned,
      forwardedFromId: forwardedFromId,
      forwardedFromName: forwardedFromName,
    );
  }

  /// Maps a `MessageDTO` returned by `/api/messages/conversations/:id/messages`.
  factory DirectMessage.fromJson(Map<String, dynamic> json) {
    final rawMedia = json['mediaUrls'];
    final rawReply = json['replyTo'];
    final rawReactions = json['reactions'];
    final rawForwardedFrom = json['forwardedFrom'];
    final forwardedMap = rawForwardedFrom is Map
        ? rawForwardedFrom.cast<String, dynamic>()
        : null;

    return DirectMessage(
      id: json['id']?.toString() ?? '',
      conversationId: json['conversationId']?.toString() ?? '',
      senderId: json['senderId']?.toString() ?? '',
      text: json['content']?.toString() ?? '',
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
      clientMessageId: json['clientMessageId']?.toString(),
      messageType: json['messageType']?.toString() ?? 'text',
      mediaUrls: rawMedia is List
          ? rawMedia
              .map((e) => e.toString())
              .where((e) => e.isNotEmpty)
              .toList(growable: false)
          : const [],
      replyToId: json['replyToId']?.toString(),
      replyTo: rawReply is Map<String, dynamic>
          ? MessageReply.fromJson(rawReply)
          : null,
      editedAt: DateTime.tryParse(json['editedAt']?.toString() ?? ''),
      reactions: rawReactions is List
          ? rawReactions
              .whereType<Map<String, dynamic>>()
              .map(MessageReaction.fromJson)
              .where((r) => r.isValid)
              .toList(growable: false)
          : const [],
      isPinned: json['isPinned'] as bool? ?? false,
      forwardedFromId: forwardedMap?['id']?.toString(),
      forwardedFromName: forwardedMap?['name']?.toString(),
    );
  }
}

class Conversation {
  final String id;
  final Author peer;
  final String lastMessageText;
  final DateTime lastMessageAt;
  final int unreadCount;
  final bool isOnline;
  final DateTime? lastSeenAt;
  final bool isLastMessageFromMe;

  const Conversation({
    required this.id,
    required this.peer,
    required this.lastMessageText,
    required this.lastMessageAt,
    this.unreadCount = 0,
    this.isOnline = false,
    this.lastSeenAt,
    this.isLastMessageFromMe = false,
  });

  Conversation copyWith({
    String? lastMessageText,
    DateTime? lastMessageAt,
    int? unreadCount,
    bool? isOnline,
    DateTime? lastSeenAt,
    bool? isLastMessageFromMe,
  }) {
    return Conversation(
      id: id,
      peer: peer,
      lastMessageText: lastMessageText ?? this.lastMessageText,
      lastMessageAt: lastMessageAt ?? this.lastMessageAt,
      unreadCount: unreadCount ?? this.unreadCount,
      isOnline: isOnline ?? this.isOnline,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      isLastMessageFromMe: isLastMessageFromMe ?? this.isLastMessageFromMe,
    );
  }

  /// Maps a `ConversationDTO` returned by `/api/messages/conversations`.
  factory Conversation.fromJson(Map<String, dynamic> json) {
    final peerRaw = json['peerUser'];
    final peer =
        peerRaw is Map<String, dynamic> ? peerRaw : const <String, dynamic>{};
    final lastRaw = json['lastMessage'];
    final last = lastRaw is Map<String, dynamic> ? lastRaw : null;

    final lastAt = last?['createdAt']?.toString() ??
        json['updatedAt']?.toString() ??
        '';

    return Conversation(
      id: json['id']?.toString() ?? '',
      peer: Author(
        id: peer['id']?.toString() ?? '',
        name: peer['name']?.toString() ?? 'Foydalanuvchi',
        handle: peer['handle']?.toString() ?? 'user',
        role: peer['role']?.toString() ?? 'Go-getter',
        avatarUrl: peer['avatarUrl']?.toString(),
        verified: peer['verified'] as bool? ?? false,
      ),
      lastMessageText: last?['content']?.toString() ?? '',
      lastMessageAt: DateTime.tryParse(lastAt) ?? DateTime.now(),
      unreadCount: json['unreadCount'] as int? ?? 0,
      isOnline: peer['isOnline'] as bool? ?? false,
      lastSeenAt: DateTime.tryParse(peer['lastSeenAt']?.toString() ?? ''),
      isLastMessageFromMe: last?['isFromMe'] as bool? ?? false,
    );
  }
}
