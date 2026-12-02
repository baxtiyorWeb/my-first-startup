import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import '../../feed/models/author.dart';
import '../../settings/data/settings_repository.dart';
import '../models/conversation.dart';
import 'messages_repository.dart';
import 'messages_stream_client.dart';

/// Backend-backed direct-message state.
///
/// Conversations and history come from `/api/messages/*`. Sending is optimistic
/// with an idempotent `clientMessageId`; a failed send stays on screen as a
/// retryable bubble instead of silently disappearing. Live updates arrive over
/// the `/api/messages/stream` SSE endpoint, with a resync after every reconnect.
class MessagesController extends ChangeNotifier with WidgetsBindingObserver {
  static const int _maxCachedConversations = 20;

  final MessagesRepository? repository;
  final MessagesStream? stream;

  String? _currentUserId;
  String? _loadedUserId;
  String? _activeConversationId;

  final List<Conversation> _conversations = [];
  final Map<String, Conversation> _conversationsById = {};
  List<Conversation> _unmodifiableConversations = const [];
  int _totalUnreadCount = 0;

  final LinkedHashMap<String, List<DirectMessage>> _messagesByConv =
      LinkedHashMap<String, List<DirectMessage>>();
  final Map<String, List<DirectMessage>> _unmodifiableMessageViews = {};
  final Map<String, DateTime?> _peerLastReadAt = {};
  final Map<String, bool> _typingByConv = {};
  final Map<String, Timer> _typingTimers = {};
  final Map<String, Timer> _typingStopTimers = {};
  final Map<String, DateTime> _lastTypingSentAt = {};
  final Map<String, DirectMessage?> _pinnedByConv = {};
  final Map<String, bool> _hasMoreByConv = {};
  final Map<String, String?> _nextCursorByConv = {};
  final Map<String, bool> _loadingMoreByConv = {};

  final ValueNotifier<int> _conversationsVersion = ValueNotifier<int>(0);
  final Map<String, ValueNotifier<int>> _headerVersions = {};
  final Map<String, ValueNotifier<int>> _messagesVersions = {};

  int _userEpoch = 0;
  Future<void>? _conversationsInFlight;
  final Map<String, Future<void>> _messagesInFlight = {};
  final Map<String, Future<Conversation>> _openConvInFlight = {};

  bool _isLoading = false;
  bool _hasConnectedOnce = false;
  String? _errorMessage;
  String? _lastSendError;
  DateTime? _lastSyncAt;
  int _tempSeq = 0;
  bool _observerAttached = false;
  bool _disposed = false;
  void Function(Map<String, dynamic> data)? onCallEvent;

  MessagesController({this.repository, this.stream}) {
    stream
      ?..onEvent = _handleStreamEvent
      ..onConnected = _handleStreamConnected
      ..onDisconnected = _handleStreamDisconnected;
    try {
      WidgetsBinding.instance.addObserver(this);
      _observerAttached = true;
    } catch (_) {
      // No bindings (unit tests) — live updates simply stay manual.
    }
  }

  List<Conversation> get conversations => _unmodifiableConversations;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  String? get lastSendError => _lastSendError;
  bool get isLive => stream?.isConnected ?? false;
  int get totalUnreadCount => _totalUnreadCount;
  String? get activeConversationId => _activeConversationId;
  ValueListenable<int> get conversationsListenable => _conversationsVersion;

  ValueListenable<int> headerListenableFor(String conversationId) =>
      _headerVersions.putIfAbsent(conversationId, () => ValueNotifier<int>(0));

  ValueListenable<int> messagesListenableFor(String conversationId) =>
      _messagesVersions.putIfAbsent(conversationId, () => ValueNotifier<int>(0));

  bool isPeerTyping(String conversationId) =>
      _typingByConv[conversationId] ?? false;

  /// Throttled outbound typing signal: at most one request every 2 seconds,
  /// plus an automatic stop after the user pauses.
  void notifyTyping(String conversationId) {
    if (!ChatPreferencesStore.notifier.value.typingIndicators) return;
    final repo = repository;
    if (repo == null || conversationId.isEmpty) return;

    final now = DateTime.now();
    final last = _lastTypingSentAt[conversationId];
    if (last == null || now.difference(last).inMilliseconds > 2000) {
      _lastTypingSentAt[conversationId] = now;
      repo.setTyping(conversationId, true).catchError((_) {});
    }

    _typingStopTimers[conversationId]?.cancel();
    _typingStopTimers[conversationId] = Timer(const Duration(seconds: 2), () {
      _typingStopTimers.remove(conversationId);
      _lastTypingSentAt.remove(conversationId);
      repo.setTyping(conversationId, false).catchError((_) {});
    });
  }

  void stopTyping(String conversationId) {
    _typingStopTimers.remove(conversationId)?.cancel();
    _lastTypingSentAt.remove(conversationId);
    repository?.setTyping(conversationId, false).catchError((_) {});
  }

  bool hasMoreMessages(String conversationId) =>
      _hasMoreByConv[conversationId] ?? false;

  bool isLoadingMoreMessages(String conversationId) =>
      _loadingMoreByConv[conversationId] ?? false;

  DirectMessage? pinnedMessageFor(String conversationId) =>
      _pinnedByConv[conversationId];

  /// Latest known snapshot of a conversation (presence and unread counts move
  /// with live events, so screens must not keep their own stale copy).
  Conversation? conversationById(String conversationId) =>
      _conversationsById[conversationId];

  /// True when the signed-in user authored [message].
  bool isMine(DirectMessage message) =>
      _currentUserId != null && message.senderId == _currentUserId;

  void _rebuildConversationIndices() {
    _conversationsById.clear();
    var unread = 0;
    for (final c in _conversations) {
      _conversationsById[c.id] = c;
      unread += c.unreadCount;
    }
    _totalUnreadCount = unread;
    _unmodifiableConversations = List.unmodifiable(_conversations);
  }

  void _invalidateMessagesView(String conversationId) {
    final list = _messagesByConv.remove(conversationId);
    if (list != null) {
      _messagesByConv[conversationId] = list;
      _unmodifiableMessageViews[conversationId] = List.unmodifiable(list);
    } else {
      _unmodifiableMessageViews.remove(conversationId);
    }
    while (_messagesByConv.length > _maxCachedConversations) {
      String? evictKey;
      for (final k in _messagesByConv.keys) {
        if (k != _activeConversationId) {
          evictKey = k;
          break;
        }
      }
      if (evictKey == null) break;
      _messagesByConv.remove(evictKey);
      _unmodifiableMessageViews.remove(evictKey);
      _peerLastReadAt.remove(evictKey);
      _pinnedByConv.remove(evictKey);
      _hasMoreByConv.remove(evictKey);
      _nextCursorByConv.remove(evictKey);
      _loadingMoreByConv.remove(evictKey);
      final headerN = _headerVersions[evictKey];
      if (headerN != null && !headerN.hasListeners) {
        _headerVersions.remove(evictKey)?.dispose();
      }
      final msgN = _messagesVersions[evictKey];
      if (msgN != null && !msgN.hasListeners) {
        _messagesVersions.remove(evictKey)?.dispose();
      }
    }
  }

  void clearError() {
    if (_errorMessage == null && _lastSendError == null) return;
    _errorMessage = null;
    _lastSendError = null;
    _emitAll();
  }

  /// Marks which chat is on screen, so incoming messages for it are not
  /// counted as unread.
  void setActiveConversation(String? conversationId) {
    _activeConversationId = conversationId;
  }

  /// Switches the controller to a user scope. Passing `null` (sign-out) drops
  /// all cached conversations so another account can never see them.
  Future<void> setActiveUser(String? userId) async {
    if (_loadedUserId == userId && userId != null && _conversations.isNotEmpty) {
      return;
    }
    final changed = _loadedUserId != userId;
    _loadedUserId = userId;
    _currentUserId = userId;

    if (changed) {
      _userEpoch++;
      _conversationsInFlight = null;
      _messagesInFlight.clear();
      _openConvInFlight.clear();
      _conversations.clear();
      _rebuildConversationIndices();
      _messagesByConv.clear();
      _unmodifiableMessageViews.clear();
      _peerLastReadAt.clear();
      _pinnedByConv.clear();
      _hasMoreByConv.clear();
      _nextCursorByConv.clear();
      _loadingMoreByConv.clear();
      _clearTyping();
      _lastSyncAt = null;
      _hasConnectedOnce = false;
      _errorMessage = null;
    }
    _emitAll();

    if (userId == null || userId.isEmpty) {
      stopLiveUpdates();
      return;
    }

    final epoch = _userEpoch;
    await loadConversations();
    if (_disposed || epoch != _userEpoch) return;
    startLiveUpdates();
  }

  // ---------------------------------------------------------------- loading

  Future<void> loadConversations() {
    final repo = repository;
    if (repo == null || _currentUserId == null) {
      return Future<void>.value();
    }
    if (_conversationsInFlight != null) {
      return _conversationsInFlight!;
    }
    final epoch = _userEpoch;
    final future = _doLoadConversations(repo, epoch);
    _conversationsInFlight = future;
    future.whenComplete(() {
      if (identical(_conversationsInFlight, future)) {
        _conversationsInFlight = null;
      }
    });
    return future;
  }

  Future<void> _doLoadConversations(
    MessagesRepository repo,
    int epoch,
  ) async {
    if (_conversations.isEmpty) {
      _isLoading = true;
      _emitList();
    }
    try {
      final remote = await repo.getConversations();
      if (_disposed || epoch != _userEpoch) return;
      _conversations
        ..clear()
        ..addAll(remote);
      _rebuildConversationIndices();
      _errorMessage = null;
    } catch (e) {
      if (_disposed || epoch != _userEpoch) return;
      _errorMessage = e.toString();
    } finally {
      if (!_disposed && epoch == _userEpoch) {
        _isLoading = false;
        _emitAll();
      }
    }
  }

  List<DirectMessage> messagesFor(String conversationId) {
    return _unmodifiableMessageViews[conversationId] ?? const [];
  }

  Future<void> loadMessages(
    String conversationId, {
    bool forceRefresh = false,
  }) {
    final repo = repository;
    if (repo == null || conversationId.isEmpty) {
      return Future<void>.value();
    }
    if (!forceRefresh && _messagesByConv.containsKey(conversationId)) {
      return Future<void>.value();
    }
    final existingFlight = _messagesInFlight[conversationId];
    if (existingFlight != null) {
      return existingFlight;
    }
    final epoch = _userEpoch;
    final future = _doLoadMessages(repo, conversationId, epoch);
    _messagesInFlight[conversationId] = future;
    future.whenComplete(() {
      if (identical(_messagesInFlight[conversationId], future)) {
        _messagesInFlight.remove(conversationId);
      }
    });
    return future;
  }

  Future<void> _doLoadMessages(
    MessagesRepository repo,
    String conversationId,
    int epoch,
  ) async {
    try {
      final page = await repo.getMessages(conversationId);
      if (_disposed || epoch != _userEpoch) return;
      final prevReadAt = _peerLastReadAt[conversationId];
      final prevPinnedId = _pinnedByConv[conversationId]?.id;
      final nextPinnedId = page.pinnedMessage?.id;
      _peerLastReadAt[conversationId] = page.peerLastReadAt;
      _pinnedByConv[conversationId] = page.pinnedMessage;
      _hasMoreByConv[conversationId] = page.hasMore;
      _nextCursorByConv[conversationId] = page.nextCursor;

      final existing = _messagesByConv[conversationId];
      final localUnsent = existing == null
          ? const <DirectMessage>[]
          : existing.where((m) => m.isPending || m.isFailed).toList();

      final merged = page.messages
          .map(_applyReadState)
          .map((m) {
            final match = existing?.cast<DirectMessage?>().firstWhere(
              (old) =>
                  old != null &&
                  (old.id == m.id ||
                      (m.clientMessageId != null &&
                          old.clientMessageId == m.clientMessageId)),
              orElse: () => null,
            );
            return _hydrateReply(conversationId, m, existing: match);
          })
          .toList();
      for (final local in localUnsent) {
        final matched = merged.any(
          (m) =>
              m.id == local.id ||
              (local.clientMessageId != null &&
                  m.clientMessageId == local.clientMessageId),
        );
        if (!matched) merged.add(local);
      }
      if (localUnsent.isNotEmpty && merged.length >= 2) {
        merged.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      }

      if (existing != null &&
          prevReadAt == page.peerLastReadAt &&
          prevPinnedId == nextPinnedId &&
          _sameMessageList(existing, merged)) {
        return;
      }

      _messagesByConv[conversationId] = merged;
      _invalidateMessagesView(conversationId);
      _emitFor(
        conversationId,
        header: prevPinnedId != nextPinnedId,
        messages: true,
      );
    } catch (e) {
      if (_disposed || epoch != _userEpoch) return;
      _errorMessage = e.toString();
      _emitFor(conversationId, list: true, messages: true);
    }
  }

  bool _sameMessageList(List<DirectMessage> a, List<DirectMessage> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i];
      final y = b[i];
      if (x.id != y.id ||
          x.isRead != y.isRead ||
          x.isPending != y.isPending ||
          x.isFailed != y.isFailed ||
          x.text != y.text ||
          x.editedAt != y.editedAt ||
          x.isPinned != y.isPinned ||
          x.reactions.length != y.reactions.length ||
          x.replyTo?.id != y.replyTo?.id ||
          x.replyTo?.content != y.replyTo?.content) {
        return false;
      }
    }
    return true;
  }

  /// Loads one older page and prepends it without rebuilding the whole list.
  Future<void> loadMoreMessages(String conversationId) async {
    final repo = repository;
    if (repo == null || conversationId.isEmpty) return;
    if (_hasMoreByConv[conversationId] != true) return;
    if (_loadingMoreByConv[conversationId] == true) return;

    final cursor = _nextCursorByConv[conversationId];
    if (cursor == null || cursor.isEmpty) return;

    _loadingMoreByConv[conversationId] = true;
    final epoch = _userEpoch;
    _emitFor(conversationId, messages: true);

    try {
      final page = await repo.getMessages(
        conversationId,
        cursor: cursor,
        limit: 30,
      );
      if (_disposed || epoch != _userEpoch) return;

      final existing = _messagesByConv[conversationId] ?? <DirectMessage>[];
      final knownIds = existing.map((m) => m.id).toSet();
      final older = page.messages
          .where((m) => m.id.isNotEmpty && !knownIds.contains(m.id))
          .map((m) => _hydrateReply(conversationId, m))
          .toList();

      if (older.isNotEmpty) {
        _messagesByConv[conversationId] = [...older, ...existing];
        _invalidateMessagesView(conversationId);
      }
      _hasMoreByConv[conversationId] = page.hasMore;
      _nextCursorByConv[conversationId] = page.nextCursor;
      if (page.pinnedMessage != null) {
        _pinnedByConv[conversationId] = page.pinnedMessage;
      }
    } catch (_) {
      // Keep the cursor so the user can retry by scrolling again.
    } finally {
      _loadingMoreByConv[conversationId] = false;
      if (!_disposed) _emitFor(conversationId, messages: true);
    }
  }

  Future<void> markConversationRead(String conversationId) async {
    final idx = _conversations.indexWhere((c) => c.id == conversationId);
    if (idx != -1 && _conversations[idx].unreadCount > 0) {
      _conversations[idx] = _conversations[idx].copyWith(unreadCount: 0);
      _rebuildConversationIndices();
      _emitFor(conversationId, list: true, header: true);
    }

    try {
      final list = _messagesByConv[conversationId];
      String? lastPersistedId;
      if (list != null) {
        for (var i = list.length - 1; i >= 0; i--) {
          if (!list[i].isPending && !list[i].isFailed && list[i].id.isNotEmpty) {
            lastPersistedId = list[i].id;
            break;
          }
        }
      }
      await repository?.markRead(conversationId, messageId: lastPersistedId);
    } catch (_) {
      // Read receipts are best-effort; a failed call must not break the UI.
    }
  }

  // ------------------------------------------------------------ live updates

  void startLiveUpdates() {
    if (_currentUserId == null) return;
    _lastSyncAt ??= DateTime.now();
    stream?.start();
  }

  void stopLiveUpdates() {
    stream?.stop();
  }

  void _handleStreamConnected() {
    // Initial connect immediately follows loadConversations(); only run catch-up
    // sync on subsequent reconnects or if initial conversations never loaded.
    if (_hasConnectedOnce || _conversations.isEmpty) {
      _syncMissedMessages();
    }
    _hasConnectedOnce = true;
    _emitAll();
  }

  void _handleStreamDisconnected() {
    _emitAll();
  }

  void _handleStreamEvent(String type, Map<String, dynamic> data) {
    switch (type) {
      case 'message:new':
        _onMessageNew(data);
        break;
      case 'message:read':
        _onMessageRead(data);
        break;
      case 'presence:update':
        _onPresence(data);
        break;
      case 'typing:update':
        _onTyping(data);
        break;
      case 'message:updated':
        _onMessageUpdated(data);
        break;
      case 'message:deleted':
        _onMessageDeleted(data);
        break;
      case 'message:reaction':
        _onMessageReaction(data);
        break;
      case 'message:pin':
        _onMessagePin(data);
        break;
      case 'call:update':
        onCallEvent?.call(data);
        break;
      case 'connection:ack':
        _onConnectedAck(data);
        break;
    }
  }

  void _onConnectedAck(Map<String, dynamic> data) {
    bool changed = false;
    final online = data['onlineUserIds'];
    if (online is List) {
      final ids = online.map((e) => e.toString()).toSet();
      for (var i = 0; i < _conversations.length; i++) {
        final conv = _conversations[i];
        final isOnline = ids.contains(conv.peer.id);
        if (conv.isOnline != isOnline) {
          _conversations[i] = conv.copyWith(isOnline: isOnline);
          changed = true;
        }
      }
      if (changed) _rebuildConversationIndices();
    }
    _lastSyncAt ??= DateTime.now();
    if (changed) _emitAll();
  }

  void _onMessageNew(Map<String, dynamic> data) {
    final conversationId = data['conversationId']?.toString() ?? '';
    final raw = data['message'];
    if (conversationId.isEmpty || raw is! Map<String, dynamic>) return;

    final incoming = DirectMessage.fromJson(raw);
    final mine = isMine(incoming);
    _upsertMessage(
      conversationId,
      incoming.copyWith(isRead: mine ? incoming.isRead : true),
    );
    _bumpConversation(conversationId, incoming.text, incrementUnread: !mine);
    _touchSyncCursor(incoming.createdAt);
    if (!mine && _activeConversationId == conversationId) {
      markConversationRead(conversationId);
    }
    _emitFor(conversationId, list: true, messages: true);
  }

  void _onMessageRead(Map<String, dynamic> data) {
    final conversationId = data['conversationId']?.toString() ?? '';
    if (conversationId.isEmpty) return;

    final rawAt = data['lastReadAt']?.toString();
    final readAt =
        (rawAt == null || rawAt.isEmpty) ? null : DateTime.tryParse(rawAt);
    _peerLastReadAt[conversationId] = readAt;
    if (readAt == null) return;

    final list = _messagesByConv[conversationId];
    if (list == null) return;
    bool changed = false;
    for (var i = 0; i < list.length; i++) {
      final message = list[i];
      if (!isMine(message) || message.isPending) continue;
      final isRead = !message.createdAt.isAfter(readAt);
      if (message.isRead != isRead) {
        list[i] = message.copyWith(isRead: isRead);
        changed = true;
      }
    }
    if (changed) {
      _invalidateMessagesView(conversationId);
      _emitFor(conversationId, messages: true);
    }
  }

  void _onPresence(Map<String, dynamic> data) {
    final userId = data['userId']?.toString() ?? '';
    if (userId.isEmpty) return;
    final isOnline = data['status']?.toString() == 'online';

    final affectedConvIds = <String>[];
    for (var i = 0; i < _conversations.length; i++) {
      final conv = _conversations[i];
      if (conv.peer.id == userId && conv.isOnline != isOnline) {
        _conversations[i] = conv.copyWith(isOnline: isOnline);
        affectedConvIds.add(conv.id);
      }
    }
    if (affectedConvIds.isNotEmpty) {
      _rebuildConversationIndices();
      if (_disposed) return;
      _conversationsVersion.value++;
      for (final cid in affectedConvIds) {
        _headerVersions[cid]?.value++;
      }
      notifyListeners();
    }
  }

  void _onTyping(Map<String, dynamic> data) {
    final conversationId = data['conversationId']?.toString() ?? '';
    final userId = data['userId']?.toString() ?? '';
    if (conversationId.isEmpty || userId == _currentUserId) return;

    final isTyping = data['isTyping'] == true;
    final wasTyping = _typingByConv[conversationId] ?? false;
    if (isTyping) {
      _typingByConv[conversationId] = true;
    } else {
      _typingByConv.remove(conversationId);
    }

    _typingTimers.remove(conversationId)?.cancel();
    if (isTyping) {
      // Server expires typing after 3.5s; this guards against a lost stop event.
      _typingTimers[conversationId] = Timer(const Duration(seconds: 5), () {
        _typingTimers.remove(conversationId);
        if (_typingByConv.remove(conversationId) != null) {
          _emitFor(conversationId, list: true, header: true);
        }
      });
    }
    if (wasTyping != isTyping) {
      _emitFor(conversationId, list: true, header: true);
    }
  }

  void _onMessageUpdated(Map<String, dynamic> data) {
    final conversationId = data['conversationId']?.toString() ?? '';
    final raw = data['message'];
    if (conversationId.isEmpty || raw is! Map<String, dynamic>) return;

    final messageId = raw['id']?.toString() ?? '';
    final list = _messagesByConv[conversationId];
    if (list == null || messageId.isEmpty) return;

    final idx = list.indexWhere((m) => m.id == messageId);
    if (idx < 0) return;

    final editedAt =
        DateTime.tryParse(raw['editedAt']?.toString() ?? '') ?? DateTime.now();
    list[idx] = list[idx].applyEdit(
      text: raw['content']?.toString() ?? list[idx].text,
      editedAt: editedAt,
    );
    _invalidateMessagesView(conversationId);
    _emitFor(conversationId, list: true, messages: true);
  }

  void _onMessageDeleted(Map<String, dynamic> data) {
    final conversationId = data['conversationId']?.toString() ?? '';
    final messageId = data['messageId']?.toString() ?? '';
    if (conversationId.isEmpty || messageId.isEmpty) return;

    final list = _messagesByConv[conversationId];
    if (list != null) {
      list.removeWhere((m) => m.id == messageId);
      _invalidateMessagesView(conversationId);
    }
    if (_pinnedByConv[conversationId]?.id == messageId) {
      _pinnedByConv[conversationId] = null;
    }
    _emitFor(conversationId, list: true, header: true, messages: true);
    loadConversations();
  }

  void _onMessageReaction(Map<String, dynamic> data) {
    final conversationId = data['conversationId']?.toString() ?? '';
    final messageId = data['messageId']?.toString() ?? '';
    final raw = data['reactions'];
    if (conversationId.isEmpty || messageId.isEmpty) return;

    final list = _messagesByConv[conversationId];
    if (list == null) return;
    final idx = list.indexWhere((m) => m.id == messageId);
    if (idx < 0) return;

    final reactions = raw is List
        ? raw
            .whereType<Map<String, dynamic>>()
            .map(MessageReaction.fromJson)
            .where((r) => r.isValid)
            .toList()
        : <MessageReaction>[];

    list[idx] = list[idx].copyWith(reactions: reactions);
    _invalidateMessagesView(conversationId);
    _emitFor(conversationId, messages: true);
  }

  void _onMessagePin(Map<String, dynamic> data) {
    final conversationId = data['conversationId']?.toString() ?? '';
    if (conversationId.isEmpty) return;

    final raw = data['message'];
    final pinned = raw is Map<String, dynamic>
        ? DirectMessage.fromJson(raw)
        : null;
    _pinnedByConv[conversationId] = pinned;

    final list = _messagesByConv[conversationId];
    if (list != null) {
      for (var i = 0; i < list.length; i++) {
        final shouldPin = pinned != null && list[i].id == pinned.id;
        if (list[i].isPinned != shouldPin) {
          list[i] = list[i].copyWith(isPinned: shouldPin);
        }
      }
      _invalidateMessagesView(conversationId);
    }
    _emitFor(conversationId, list: true, header: true, messages: true);
  }

  Future<void> _syncMissedMessages() async {
    final repo = repository;
    final since = _lastSyncAt;
    if (repo == null || since == null) return;
    final epoch = _userEpoch;

    try {
      final missed =
          await repo.syncMissedMessages(since.toUtc().toIso8601String());
      if (_disposed || epoch != _userEpoch || missed.isEmpty) return;

      final affected = <String>{};
      for (final message in missed) {
        if (message.conversationId.isEmpty) continue;
        _upsertMessage(message.conversationId, message);
        _touchSyncCursor(message.createdAt);
        affected.add(message.conversationId);
      }
      for (final cid in affected) {
        _messagesVersions[cid]?.value++;
      }
      await loadConversations();
    } catch (_) {
      // The poll fallback and the next reconnect will cover this.
    }
  }

  // ---------------------------------------------------------------- sending

  /// Optimistically appends [text] and persists it to the backend.
  Future<bool> sendMessage(
    String conversationId,
    String text, {
    String? replyToId,
    String messageType = 'text',
    List<String> mediaUrls = const [],
  }) async {
    final clean = text.trim();
    if ((clean.isEmpty && mediaUrls.isEmpty) || conversationId.isEmpty) {
      return false;
    }

    _tempSeq += 1;
    final tempId = 'pending_${DateTime.now().microsecondsSinceEpoch}_$_tempSeq';

    final optimistic = DirectMessage(
      id: tempId,
      conversationId: conversationId,
      senderId: _currentUserId ?? '',
      text: clean,
      createdAt: DateTime.now(),
      isRead: false,
      isPending: true,
      clientMessageId: tempId,
      messageType: messageType,
      mediaUrls: List.unmodifiable(mediaUrls),
      replyToId: replyToId,
      replyTo: _replyPreviewFor(conversationId, replyToId),
    );

    _messagesByConv.putIfAbsent(conversationId, () => []).add(optimistic);
    _invalidateMessagesView(conversationId);
    _bumpConversation(conversationId, clean, incrementUnread: false);
    _lastSendError = null;
    _emitFor(conversationId, list: true, messages: true);

    return _deliver(conversationId, tempId);
  }

  /// Re-sends a bubble that previously failed.
  Future<bool> retryMessage(String conversationId, String messageId) async {
    final list = _messagesByConv[conversationId];
    if (list == null) return false;

    final idx = list.indexWhere((m) => m.id == messageId);
    if (idx < 0) return false;

    list[idx] = list[idx].copyWith(isPending: true, isFailed: false);
    _invalidateMessagesView(conversationId);
    _lastSendError = null;
    _emitFor(conversationId, messages: true);
    return _deliver(conversationId, messageId);
  }

  Future<bool> _deliver(String conversationId, String tempId) async {
    final repo = repository;
    final list = _messagesByConv[conversationId];
    if (repo == null || list == null) return false;

    final idx = list.indexWhere((m) => m.id == tempId);
    if (idx < 0) return false;
    final pending = list[idx];
    final epoch = _userEpoch;

    try {
      final saved = await repo.sendMessage(
        conversationId,
        pending.text,
        clientMessageId: pending.clientMessageId ?? tempId,
        replyToId: pending.replyToId,
        messageType: pending.messageType,
        mediaUrls: pending.mediaUrls,
      );
      if (_disposed || epoch != _userEpoch) return false;
      final currentList = _messagesByConv[conversationId];
      if (currentList != null) {
        final at = currentList.indexWhere(
          (m) =>
              m.id == tempId ||
              (saved.clientMessageId != null &&
                  m.clientMessageId == saved.clientMessageId),
        );
        if (at >= 0) {
          currentList[at] = _hydrateReply(
            conversationId,
            saved,
            existing: currentList[at],
          );
        } else {
          currentList.add(_hydrateReply(conversationId, saved));
        }
        _invalidateMessagesView(conversationId);
      }
      _emitFor(conversationId, messages: true);
      return true;
    } catch (e) {
      if (_disposed || epoch != _userEpoch) return false;
      final currentList = _messagesByConv[conversationId];
      if (currentList != null) {
        final at = currentList.indexWhere((m) => m.id == tempId);
        if (at >= 0) {
          currentList[at] =
              currentList[at].copyWith(isPending: false, isFailed: true);
          _invalidateMessagesView(conversationId);
        }
      }
      _lastSendError = e.toString();
      _emitFor(conversationId, messages: true);
      return false;
    }
  }

  MessageReply? _replyPreviewFor(String conversationId, String? replyToId) {
    if (replyToId == null || replyToId.isEmpty) return null;
    final list = _messagesByConv[conversationId];
    if (list == null) return null;
    for (final message in list) {
      if (message.id == replyToId) {
        return MessageReply(
          id: message.id,
          content: message.text,
          senderId: message.senderId,
          senderName: isMine(message) ? 'Siz' : null,
        );
      }
    }
    return null;
  }

  /// Optimistically edits an own message and rolls back if the server fails.
  Future<bool> editMessage(
    String conversationId,
    String messageId,
    String newText,
  ) async {
    final repo = repository;
    final clean = newText.trim();
    if (repo == null || clean.isEmpty) return false;

    final list = _messagesByConv[conversationId];
    DirectMessage? before;
    if (list != null) {
      final idx = list.indexWhere((m) => m.id == messageId);
      if (idx >= 0) {
        before = list[idx];
        list[idx] = before.applyEdit(text: clean, editedAt: DateTime.now());
        _invalidateMessagesView(conversationId);
        _lastSendError = null;
        _emitFor(conversationId, list: true, messages: true);
      }
    }

    try {
      final updated = await repo.editMessage(conversationId, messageId, clean);
      if (_disposed) return false;
      final currentList = _messagesByConv[conversationId];
      if (currentList != null) {
        final idx = currentList.indexWhere((m) => m.id == messageId);
        final reconciled = updated.copyWith(
          replyTo: updated.replyTo ?? before?.replyTo,
          replyToId: updated.replyToId ?? before?.replyToId,
          reactions: updated.reactions.isNotEmpty
              ? updated.reactions
              : (before?.reactions ?? const []),
          isPinned: updated.isPinned || (before?.isPinned ?? false),
        );
        final hydrated = _hydrateReply(
          conversationId,
          reconciled,
          existing: before,
        );
        if (idx >= 0) currentList[idx] = hydrated;
        _invalidateMessagesView(conversationId);
      }
      _lastSendError = null;
      _emitFor(conversationId, list: true, messages: true);
      return true;
    } catch (e) {
      if (before != null && !_disposed) {
        final currentList = _messagesByConv[conversationId];
        if (currentList != null) {
          final idx = currentList.indexWhere((m) => m.id == messageId);
          if (idx >= 0) {
            currentList[idx] = before;
            _invalidateMessagesView(conversationId);
          }
        }
      }
      _lastSendError = e.toString();
      _emitFor(conversationId, list: true, messages: true);
      return false;
    }
  }

  /// Deletes an own message optimistically, restoring it if the server fails.
  Future<bool> deleteMessage(String conversationId, String messageId) async {
    final repo = repository;
    if (repo == null) return false;

    final list = _messagesByConv[conversationId];
    DirectMessage? removed;
    int? removedAt;
    if (list != null) {
      final idx = list.indexWhere((m) => m.id == messageId);
      if (idx >= 0) {
        removedAt = idx;
        removed = list.removeAt(idx);
        _invalidateMessagesView(conversationId);
        _emitFor(conversationId, messages: true);
      }
    }

    try {
      await repo.deleteMessage(conversationId, messageId);
      if (_pinnedByConv[conversationId]?.id == messageId) {
        _pinnedByConv[conversationId] = null;
      }
      loadConversations();
      _emitFor(conversationId, list: true, header: true, messages: true);
      return true;
    } catch (e) {
      if (removed != null && removedAt != null && !_disposed) {
        final current = _messagesByConv[conversationId];
        if (current != null) {
          current.insert(removedAt.clamp(0, current.length), removed);
          _invalidateMessagesView(conversationId);
        }
      }
      _lastSendError = e.toString();
      _emitFor(conversationId, messages: true);
      return false;
    }
  }

  /// Toggles a reaction optimistically and reconciles with the server list.
  Future<bool> toggleReaction(
    String conversationId,
    String messageId,
    String emoji,
  ) async {
    final repo = repository;
    if (repo == null) return false;

    final list = _messagesByConv[conversationId];
    if (list == null) return false;
    final idx = list.indexWhere((m) => m.id == messageId);
    if (idx < 0) return false;

    final before = list[idx].reactions;
    list[idx] = list[idx].copyWith(
      reactions: _optimisticReactions(before, emoji),
    );
    _invalidateMessagesView(conversationId);
    _emitFor(conversationId, messages: true);

    try {
      final reactions = await repo.toggleReaction(conversationId, messageId, emoji);
      if (_disposed) return false;
      final current = _messagesByConv[conversationId];
      final at = current?.indexWhere((m) => m.id == messageId) ?? -1;
      if (current != null && at >= 0) {
        current[at] = current[at].copyWith(reactions: reactions);
        _invalidateMessagesView(conversationId);
      }
      _emitFor(conversationId, messages: true);
      return true;
    } catch (_) {
      final current = _messagesByConv[conversationId];
      final at = current?.indexWhere((m) => m.id == messageId) ?? -1;
      if (current != null && at >= 0) {
        current[at] = current[at].copyWith(reactions: before);
        _invalidateMessagesView(conversationId);
      }
      _emitFor(conversationId, messages: true);
      return false;
    }
  }

  List<MessageReaction> _optimisticReactions(
    List<MessageReaction> current,
    String emoji,
  ) {
    final next = <String, MessageReaction>{
      for (final r in current) r.emoji: r,
    };

    String? myEmoji;
    for (final r in current) {
      if (r.mine) {
        myEmoji = r.emoji;
        break;
      }
    }

    if (myEmoji != null) {
      final mine = next[myEmoji];
      if (mine != null) {
        if (mine.count <= 1) {
          next.remove(myEmoji);
        } else {
          next[myEmoji] = MessageReaction(
            emoji: mine.emoji,
            count: mine.count - 1,
            mine: false,
          );
        }
      }
      if (myEmoji == emoji) {
        final result = next.values.toList();
        result.sort((a, b) => b.count.compareTo(a.count));
        return result;
      }
    }

    final target = next[emoji];
    next[emoji] = MessageReaction(
      emoji: emoji,
      count: (target?.count ?? 0) + 1,
      mine: true,
    );
    return next.values.toList()..sort((a, b) => b.count.compareTo(a.count));
  }

  Future<bool> pinMessage(
    String conversationId,
    DirectMessage message, {
    required bool pinned,
  }) async {
    final repo = repository;
    if (repo == null) return false;

    final prevPinned = _pinnedByConv[conversationId];
    final list = _messagesByConv[conversationId];
    final prevPinStates = list?.map((m) => m.isPinned).toList(growable: false);

    _pinnedByConv[conversationId] =
        pinned ? message.copyWith(isPinned: true) : null;
    if (list != null) {
      for (var i = 0; i < list.length; i++) {
        list[i] = list[i].copyWith(isPinned: pinned && list[i].id == message.id);
      }
      _invalidateMessagesView(conversationId);
    }
    _lastSendError = null;
    _emitFor(conversationId, list: true, header: true, messages: true);

    try {
      await repo.pinMessage(conversationId, message.id, pinned: pinned);
      if (_disposed) return false;
      return true;
    } catch (e) {
      if (!_disposed) {
        _pinnedByConv[conversationId] = prevPinned;
        final currentList = _messagesByConv[conversationId];
        if (currentList != null &&
            prevPinStates != null &&
            currentList.length == prevPinStates.length) {
          for (var i = 0; i < currentList.length; i++) {
            currentList[i] =
                currentList[i].copyWith(isPinned: prevPinStates[i]);
          }
          _invalidateMessagesView(conversationId);
        }
      }
      _lastSendError = e.toString();
      _emitFor(conversationId, header: true, messages: true);
      return false;
    }
  }

  Future<int> forwardMessage(
    String conversationId,
    String messageId,
    List<String> targetConversationIds,
  ) async {
    final repo = repository;
    if (repo == null) return 0;
    try {
      final count = await repo.forwardMessage(
        conversationId,
        messageId,
        targetConversationIds,
      );
      if (!_disposed) loadConversations();
      return count;
    } catch (e) {
      _lastSendError = e.toString();
      return 0;
    }
  }

  Future<List<DirectMessage>> searchMessages(
    String conversationId,
    String query,
  ) async {
    final repo = repository;
    if (repo == null || query.trim().length < 2) return const [];
    try {
      return await repo.searchMessages(conversationId, query.trim());
    } catch (_) {
      return const [];
    }
  }

  // --------------------------------------------------------- conversations

  /// Finds the existing direct conversation with [peer] or creates one on the
  /// server. Throws [ApiException] when the peer forbids DMs so the caller can
  /// show the reason instead of opening a dead chat screen.
  Future<Conversation> startOrOpenConversation(Author peer) async {
    final cleanHandle = peer.handle.replaceFirst('@', '').trim().toLowerCase();

    for (final conv in _conversations) {
      if (conv.peer.handle.replaceFirst('@', '').trim().toLowerCase() ==
          cleanHandle) {
        return conv;
      }
    }

    final repo = repository;
    if (repo == null) {
      throw StateError('Messaging is not configured');
    }

    final existingFlight = _openConvInFlight[cleanHandle];
    if (existingFlight != null) {
      return existingFlight;
    }

    final epoch = _userEpoch;
    final future = () async {
      final conversation = await repo.getOrCreateDirectConversation(cleanHandle);
      if (!_disposed && epoch == _userEpoch) {
        _conversations.removeWhere((c) => c.id == conversation.id);
        _conversations.insert(0, conversation);
        _rebuildConversationIndices();
        _emitList();
      }
      return conversation;
    }();

    _openConvInFlight[cleanHandle] = future;
    future.whenComplete(() {
      if (identical(_openConvInFlight[cleanHandle], future)) {
        _openConvInFlight.remove(cleanHandle);
      }
    });
    return future;
  }

  // ------------------------------------------------------------- internals

  DirectMessage _hydrateReply(
    String conversationId,
    DirectMessage message, {
    DirectMessage? existing,
  }) {
    if (message.replyTo != null) return message;
    final exReply = existing?.replyTo;
    if (exReply != null &&
        (message.replyToId == null || message.replyToId == exReply.id)) {
      return message.copyWith(
        replyTo: exReply,
        replyToId: message.replyToId ?? existing?.replyToId,
      );
    }
    final targetId = message.replyToId;
    if (targetId != null && targetId.isNotEmpty) {
      final localReply = _replyPreviewFor(conversationId, targetId);
      if (localReply != null) {
        return message.copyWith(replyTo: localReply);
      }
    }
    return message;
  }

  void _upsertMessage(String conversationId, DirectMessage message) {
    final list =
        _messagesByConv.putIfAbsent(conversationId, () => <DirectMessage>[]);

    final idx = list.indexWhere(
      (m) =>
          m.id == message.id ||
          (message.clientMessageId != null &&
              m.clientMessageId == message.clientMessageId) ||
          (message.clientMessageId != null && m.id == message.clientMessageId),
    );

    if (idx >= 0) {
      list[idx] = _hydrateReply(conversationId, message, existing: list[idx]);
      _invalidateMessagesView(conversationId);
      return;
    }

    list.add(_hydrateReply(conversationId, message));
    final prev = list.length >= 2 ? list[list.length - 2] : null;
    if (prev != null && prev.createdAt.isAfter(message.createdAt)) {
      list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    }
    _invalidateMessagesView(conversationId);
  }

  DirectMessage _applyReadState(DirectMessage message) {
    if (!isMine(message) || message.isPending) return message;
    final readAt = _peerLastReadAt[message.conversationId];
    if (readAt == null) return message.copyWith(isRead: false);
    return message.copyWith(isRead: !message.createdAt.isAfter(readAt));
  }

  void _bumpConversation(
    String conversationId,
    String lastText, {
    required bool incrementUnread,
  }) {
    final idx = _conversations.indexWhere((c) => c.id == conversationId);
    if (idx == -1) {
      // Conversation we have never listed (e.g. peer started it).
      loadConversations();
      return;
    }

    final existing = _conversations.removeAt(idx);
    final shouldCountUnread =
        incrementUnread && _activeConversationId != conversationId;
    _conversations.insert(
      0,
      existing.copyWith(
        lastMessageText: lastText,
        lastMessageAt: DateTime.now(),
        unreadCount: shouldCountUnread
            ? existing.unreadCount + 1
            : existing.unreadCount,
      ),
    );
    _rebuildConversationIndices();
  }

  void _touchSyncCursor(DateTime createdAt) {
    final current = _lastSyncAt;
    if (current == null || createdAt.isAfter(current)) {
      _lastSyncAt = createdAt;
    }
  }

  void _clearTyping() {
    for (final timer in _typingTimers.values) {
      timer.cancel();
    }
    for (final timer in _typingStopTimers.values) {
      timer.cancel();
    }
    _typingTimers.clear();
    _typingStopTimers.clear();
    _lastTypingSentAt.clear();
    _typingByConv.clear();
  }

  void _emitList() {
    if (_disposed) return;
    _conversationsVersion.value++;
    notifyListeners();
  }

  void _emitFor(
    String conversationId, {
    bool list = false,
    bool header = false,
    bool messages = false,
  }) {
    if (_disposed) return;
    if (list) _conversationsVersion.value++;
    if (header) _headerVersions[conversationId]?.value++;
    if (messages) _messagesVersions[conversationId]?.value++;
    notifyListeners();
  }

  void _emitAll() {
    if (_disposed) return;
    _conversationsVersion.value++;
    for (final n in _headerVersions.values) {
      n.value++;
    }
    for (final n in _messagesVersions.values) {
      n.value++;
    }
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_currentUserId == null || _disposed) return;
    if (state == AppLifecycleState.resumed) {
      startLiveUpdates();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      // Backgrounding drops the socket; the next resume resyncs.
      stopLiveUpdates();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _clearTyping();
    if (_observerAttached) {
      try {
        WidgetsBinding.instance.removeObserver(this);
      } catch (_) {}
    }
    _conversationsVersion.dispose();
    for (final n in _headerVersions.values) {
      n.dispose();
    }
    _headerVersions.clear();
    for (final n in _messagesVersions.values) {
      n.dispose();
    }
    _messagesVersions.clear();
    stream?.dispose();
    super.dispose();
  }
}
