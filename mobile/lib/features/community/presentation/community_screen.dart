import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../../core/widgets/app_media_image.dart';
import '../../../core/widgets/chat_message_action_overlay.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../../core/widgets/keyboard_inset_padding.dart';
import '../../../core/widgets/liquid_glass.dart';
import '../../../core/widgets/media_lightbox.dart';
import '../../../core/widgets/report_bottom_sheet.dart';
import '../../../core/widgets/swipe_to_reply_wrapper.dart';
import '../../../core/widgets/verified_badge.dart';
import '../../settings/data/settings_repository.dart';
import '../data/community_repository.dart';

const List<String> kCommunityReactionOptions = [
  '❤️',
  '👍',
  '🔥',
  '😂',
  '🎉',
  '🙏',
  '😮',
  '😢',
  '👏',
  '💯',
];

const List<String> _kQuickCommunityReactions = [
  '❤️',
  '👍',
  '🔥',
  '😂',
  '🎉',
  '🙏',
  '😮',
];

/// Single shared public community chat ("Guruh").
class CommunityScreen extends StatefulWidget {
  final CommunityRepository repository;
  final CommunityStreamClient Function()? streamFactory;
  final String currentUserId;
  final String currentUserName;

  const CommunityScreen({
    super.key,
    required this.repository,
    required this.currentUserId,
    required this.currentUserName,
    this.streamFactory,
  });

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen>
    with WidgetsBindingObserver {
  static const int _maxInMemoryMessages = 300;

  late final CommunityStreamClient _stream = widget.streamFactory != null
      ? widget.streamFactory!()
      : CommunityStreamClient(
          baseUrl: ApiConstants.baseUrl,
          tokenProvider: () => widget.repository.apiToken,
        );

  final TextEditingController _textController = TextEditingController();
  final ValueNotifier<bool> _hasComposerText = ValueNotifier<bool>(false);
  final ScrollController _scrollController = ScrollController();
  final FocusNode _focusNode = FocusNode();
  final ImagePicker _picker = ImagePicker();
  final Set<String> _pendingReactions = {};
  final Set<String> _deletingIds = {};

  final ValueNotifier<bool> _isConnectedNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<String?> _typingLabelNotifier = ValueNotifier<String?>(
    null,
  );
  final ValueNotifier<String?> _highlightIdNotifier = ValueNotifier<String?>(
    null,
  );
  final ValueNotifier<CommunityMessage?> _replyToNotifier =
      ValueNotifier<CommunityMessage?>(null);
  final ValueNotifier<CommunityMessage?> _editingNotifier =
      ValueNotifier<CommunityMessage?>(null);
  final ValueNotifier<int> _messagesVersion = ValueNotifier<int>(0);
  final ValueNotifier<bool> _isUploadingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _isLoadingMoreNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _showJumpToLatest = ValueNotifier<bool>(false);

  CommunityOverview? _overview;
  final List<CommunityMessage> _messages = [];
  int _cachedVersion = -1;
  List<_CommunityItem> _cachedItems = const [];

  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _hasMore = false;
  String? _nextCursor;
  String? _error;
  Timer? _highlightTimer;
  Timer? _typingTimer;
  DateTime _lastTypingSent = DateTime.fromMillisecondsSinceEpoch(0);
  final Map<String, Timer> _typingTimers = {};
  final Map<String, String> _typingUsers = {};
  bool _scrollQueued = false;
  bool _pendingAnimateScroll = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _textController.addListener(_onComposerTextChanged);
    _scrollController.addListener(_onScroll);
    _stream.onConnected = () {
      if (mounted) _isConnectedNotifier.value = true;
    };
    _stream.onDisconnected = () {
      if (mounted) _isConnectedNotifier.value = false;
    };
    _stream.onEvent = _handleStreamEvent;
    _stream.start();
    _loadInitial();
  }

  void _onComposerTextChanged() {
    final hasText = _textController.text.trim().isNotEmpty;
    if (_hasComposerText.value != hasText) {
      _hasComposerText.value = hasText;
    }
  }

  void _syncTypingLabel() {
    if (_typingUsers.isEmpty) {
      _typingLabelNotifier.value = null;
    } else if (_typingUsers.length == 1) {
      _typingLabelNotifier.value = '${_typingUsers.values.first} yozmoqda';
    } else {
      _typingLabelNotifier.value = '${_typingUsers.length} kishi yozmoqda';
    }
  }

  void _notifyMessagesChanged() {
    _messagesVersion.value++;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _stream.stop();
    } else if (state == AppLifecycleState.resumed) {
      _stream.start();
      _loadInitial(silent: _messages.isNotEmpty);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _highlightTimer?.cancel();
    _typingTimer?.cancel();
    for (final timer in _typingTimers.values) {
      timer.cancel();
    }
    _typingTimers.clear();
    _typingUsers.clear();
    _textController.removeListener(_onComposerTextChanged);
    _scrollController.removeListener(_onScroll);
    _hasComposerText.dispose();
    _isConnectedNotifier.dispose();
    _typingLabelNotifier.dispose();
    _highlightIdNotifier.dispose();
    _replyToNotifier.dispose();
    _editingNotifier.dispose();
    _messagesVersion.dispose();
    _isUploadingNotifier.dispose();
    _isLoadingMoreNotifier.dispose();
    _showJumpToLatest.dispose();
    _stream.dispose();
    _textController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _loadInitial({bool silent = false}) async {
    if (_isRefreshing) return;
    _isRefreshing = true;
    if (!silent) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    try {
      final results = await Future.wait<dynamic>([
        widget.repository.getMessages(limit: 30),
        widget.repository.getOverview(),
      ]);
      final page = results[0] as CommunityPage;
      final overview = results[1] as CommunityOverview;
      if (!mounted) return;
      final shouldScrollBottom = !silent || _messages.isEmpty;
      final localUnsent =
          _messages.where((m) => m.pending || m.failed).toList();
      final wasEmpty = _messages.isEmpty;

      if (silent && _messages.length > page.messages.length) {
        for (final msg in page.messages) {
          _mergeMessage(msg);
        }
      } else {
        _messages
          ..clear()
          ..addAll(page.messages);
        for (final local in localUnsent) {
          final matched = _messages.any(
            (m) =>
                m.id == local.id ||
                (local.clientMessageId != null &&
                    m.clientMessageId == local.clientMessageId),
          );
          if (!matched) _mergeMessage(local);
        }
        _hasMore = page.hasMore;
        _nextCursor = page.nextCursor;
      }

      if (_isLoading || wasEmpty != _messages.isEmpty || _overview == null) {
        setState(() {
          _overview = overview;
          _isLoading = false;
          _error = null;
        });
      } else {
        _overview = overview;
        _error = null;
      }
      _notifyMessagesChanged();
      if (shouldScrollBottom) {
        _scrollToBottom(animated: false);
      }
      _markRead();
    } catch (error) {
      if (!mounted) return;
      if (!silent) {
        setState(() {
          _error = error.toString();
          _isLoading = false;
        });
      }
    } finally {
      _isRefreshing = false;
    }
  }

  Future<void> _loadMore() async {
    if (_isLoadingMoreNotifier.value || !_hasMore || _nextCursor == null) {
      return;
    }
    if (_messages.length >= _maxInMemoryMessages) {
      _hasMore = false;
      _notifyMessagesChanged();
      return;
    }
    _isLoadingMoreNotifier.value = true;
    try {
      final page = await widget.repository.getMessages(cursor: _nextCursor);
      if (!mounted) return;
      final existingIds = _messages.map((m) => m.id).toSet();
      final older =
          page.messages.where((m) => !existingIds.contains(m.id)).toList();
      final available = _maxInMemoryMessages - _messages.length;
      if (available <= 0) {
        _hasMore = false;
      } else if (older.length > available) {
        _messages.insertAll(0, older.sublist(older.length - available));
        _hasMore = false;
      } else {
        _messages.insertAll(0, older);
        _hasMore = page.hasMore;
      }
      _nextCursor = page.nextCursor;
      _notifyMessagesChanged();
    } catch (error) {
      if (mounted) _showSnack(error.toString());
    } finally {
      if (mounted) _isLoadingMoreNotifier.value = false;
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final shouldShowJump = pos.pixels > 110;
    if (shouldShowJump != _showJumpToLatest.value) {
      _showJumpToLatest.value = shouldShowJump;
    }
    if (pos.pixels >= pos.maxScrollExtent - 100 &&
        _hasMore &&
        !_isLoadingMoreNotifier.value) {
      _loadMore();
    }
  }

  void _scrollToBottom({bool animated = true}) {
    if (animated) _pendingAnimateScroll = true;
    if (_scrollQueued) return;
    _scrollQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollQueued = false;
      final shouldAnimate = _pendingAnimateScroll;
      _pendingAnimateScroll = false;
      if (!mounted || !_scrollController.hasClients) return;
      final current = _scrollController.position.pixels;
      if (shouldAnimate) {
        if (current.abs() < 4) return;
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      } else if (current.abs() >= 2) {
        _scrollController.jumpTo(0);
      }
    });
  }

  void _markRead() {
    if (_messages.isEmpty) return;
    widget.repository.markRead(messageId: _messages.last.id).catchError((_) {});
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  void _handleStreamEvent(String type, Map<String, dynamic> data) {
    if (!mounted) return;
    switch (type) {
      case 'message:new':
      case 'message:updated':
        final raw = data['message'];
        if (raw is Map<String, dynamic>) {
          final message = CommunityMessage.fromJson(raw);
          final wasEmpty = _messages.isEmpty;
          final wasAtBottom =
              !_scrollController.hasClients ||
              _scrollController.position.pixels <= 140;
          _mergeMessage(message);
          if (wasEmpty) {
            setState(() {});
          }
          _notifyMessagesChanged();
          if (wasAtBottom || message.isMine) _scrollToBottom();
          _markRead();
        }
        break;
      case 'message:deleted':
        final id = data['messageId']?.toString();
        if (id != null) {
          final before = _messages.length;
          _messages.removeWhere((item) => item.id == id);
          if (_messages.length != before) {
            if (_messages.isEmpty) {
              setState(() {});
            }
            _notifyMessagesChanged();
          }
        }
        break;
      case 'message:reaction':
        final id = data['messageId']?.toString();
        final emoji = data['emoji']?.toString();
        final userId = data['userId']?.toString();
        final added = data['added'] == true;
        final rawList = data['reactions'] as List<dynamic>? ?? const [];
        if (id == null) break;
        final isMyReaction = userId == widget.currentUserId;
        var changed = false;
        for (var i = 0; i < _messages.length; i++) {
          if (_messages[i].id != id) continue;
          final current = _messages[i];
          final updated = rawList
              .whereType<Map<String, dynamic>>()
              .map((entry) {
                final entryEmoji = entry['emoji']?.toString() ?? '';
                final existing = current.reactions
                    .where((r) => r.emoji == entryEmoji)
                    .toList();
                final reacted = isMyReaction && entryEmoji == emoji
                    ? added
                    : (existing.isNotEmpty && existing.first.reacted);
                return CommunityReaction(
                  emoji: entryEmoji,
                  count: (entry['count'] as num?)?.toInt() ?? 0,
                  reacted: reacted,
                );
              })
              .toList();
          _messages[i] = current.copyWith(reactions: updated);
          changed = true;
          break;
        }
        if (changed) _notifyMessagesChanged();
        break;
      case 'typing:start':
        final userId = data['userId']?.toString();
        final name = data['name']?.toString() ?? 'Foydalanuvchi';
        if (userId == null || userId == widget.currentUserId) break;
        _typingTimers[userId]?.cancel();
        _typingUsers[userId] = name;
        _typingTimers[userId] = Timer(const Duration(seconds: 6), () {
          _typingTimers.remove(userId);
          _typingUsers.remove(userId);
          if (mounted) _syncTypingLabel();
        });
        _syncTypingLabel();
        break;
      case 'typing:stop':
        final userId = data['userId']?.toString();
        if (userId != null) {
          _typingTimers.remove(userId)?.cancel();
          _typingUsers.remove(userId);
        } else {
          for (final t in _typingTimers.values) {
            t.cancel();
          }
          _typingTimers.clear();
          _typingUsers.clear();
        }
        _syncTypingLabel();
        break;
      default:
        break;
    }
  }

  void _mergeMessage(CommunityMessage message) {
    CommunityReplyPreview? preservedReply;
    _messages.removeWhere((item) {
      final matches =
          item.id == message.id ||
          (message.clientMessageId != null &&
              item.clientMessageId == message.clientMessageId);
      if (matches && preservedReply == null && item.replyTo != null) {
        preservedReply = item.replyTo;
      }
      return matches;
    });
    final resolved = (message.replyTo == null && preservedReply != null)
        ? message.copyWith(replyTo: preservedReply)
        : message;
    if (_messages.isEmpty ||
        !resolved.createdAt.isBefore(_messages.last.createdAt)) {
      _messages.add(resolved);
    } else {
      _messages.add(resolved);
      _messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    }
    if (_messages.length > _maxInMemoryMessages) {
      _messages.removeRange(0, _messages.length - _maxInMemoryMessages);
      _hasMore = false;
    }
  }

  void _notifyTyping() {
    if (!ChatPreferencesStore.notifier.value.typingIndicators) return;
    final now = DateTime.now();
    if (now.difference(_lastTypingSent).inMilliseconds > 2500) {
      _lastTypingSent = now;
      widget.repository.sendTyping(true).catchError((_) {});
    }
    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(milliseconds: 2500), () {
      widget.repository.sendTyping(false).catchError((_) {});
    });
  }

  void _startReply(CommunityMessage message) {
    _editingNotifier.value = null;
    _replyToNotifier.value = message;
    _focusNode.requestFocus();
  }

  void _startEdit(CommunityMessage message) {
    _replyToNotifier.value = null;
    _editingNotifier.value = message;
    _textController.text = message.content;
    _textController.selection = TextSelection.collapsed(
      offset: _textController.text.length,
    );
    _focusNode.requestFocus();
  }

  void _cancelComposerContext() {
    _replyToNotifier.value = null;
    if (_editingNotifier.value != null) {
      _editingNotifier.value = null;
      _textController.clear();
    }
  }

  Future<void> _send() async {
    final content = _textController.text.trim();
    if (content.isEmpty) return;

    final editingTarget = _editingNotifier.value;
    if (editingTarget != null) {
      _editingNotifier.value = null;
      _textController.clear();
      if (content == editingTarget.content) return;

      final editIdx = _messages.indexWhere((m) => m.id == editingTarget.id);
      CommunityMessage? previous;
      if (editIdx >= 0) {
        previous = _messages[editIdx];
        _messages[editIdx] = previous.copyWith(
          content: content,
          editedAt: DateTime.now(),
        );
        _notifyMessagesChanged();
      }
      try {
        final updated =
            await widget.repository.editMessage(editingTarget.id, content);
        if (!mounted) return;
        _mergeMessage(updated);
        _notifyMessagesChanged();
      } catch (error) {
        if (!mounted) return;
        if (previous != null) {
          final currentIdx =
              _messages.indexWhere((m) => m.id == editingTarget.id);
          if (currentIdx >= 0) {
            _messages[currentIdx] = previous;
            _notifyMessagesChanged();
          }
        }
        _showSnack(error.toString());
      }
      return;
    }

    final replyTarget = _replyToNotifier.value;
    final clientMessageId =
        'm_${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(9999)}';
    final optimistic = CommunityMessage(
      id: 'pending_$clientMessageId',
      content: content,
      messageType: 'text',
      attachments: const [],
      clientMessageId: clientMessageId,
      replyTo: replyTarget == null
          ? null
          : CommunityReplyPreview(
              id: replyTarget.id,
              content: replyTarget.content,
              messageType: replyTarget.messageType,
              senderName: replyTarget.sender.name,
            ),
      sender: CommunitySender(
        id: widget.currentUserId,
        name: widget.currentUserName,
        handle: '',
      ),
      isMine: true,
      canEdit: true,
      canDelete: true,
      createdAt: DateTime.now(),
      pending: true,
    );

    final wasEmpty = _messages.isEmpty;
    _messages.add(optimistic);
    _replyToNotifier.value = null;
    if (wasEmpty) {
      setState(() {});
    }
    _notifyMessagesChanged();
    _textController.clear();
    _scrollToBottom();

    try {
      final saved = await widget.repository.sendMessage(
        content: content,
        replyToId: replyTarget?.id,
        clientMessageId: clientMessageId,
      );
      if (!mounted) return;
      _mergeMessage(saved);
      _notifyMessagesChanged();
      _markRead();
    } catch (error) {
      if (!mounted) return;
      final index = _messages.indexWhere((item) => item.id == optimistic.id);
      if (index >= 0) {
        _messages[index] = _messages[index].copyWith(
          pending: false,
          failed: true,
        );
        _notifyMessagesChanged();
      }
      _showSnack(error.toString());
    }
  }

  Future<void> _pickAttachment({required bool video}) async {
    if (_isUploadingNotifier.value) return;
    CommunityMessage? optimistic;
    try {
      final XFile? picked = video
          ? await _picker.pickVideo(
              source: ImageSource.gallery,
              maxDuration: const Duration(minutes: 3),
            )
          : await _picker.pickImage(
              source: ImageSource.gallery,
              imageQuality: 85,
            );
      if (picked == null || !mounted) return;

      _isUploadingNotifier.value = true;
      final attachment =
          await widget.repository.uploadFile(File(picked.path));
      if (!mounted) return;

      final clientMessageId =
          'm_${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(9999)}';
      final replyTarget = _replyToNotifier.value;
      optimistic = CommunityMessage(
        id: 'pending_$clientMessageId',
        content: '',
        messageType: attachment.kind,
        attachments: [attachment],
        clientMessageId: clientMessageId,
        replyTo: replyTarget == null
            ? null
            : CommunityReplyPreview(
                id: replyTarget.id,
                content: replyTarget.content,
                messageType: replyTarget.messageType,
                senderName: replyTarget.sender.name,
              ),
        sender: CommunitySender(
          id: widget.currentUserId,
          name: widget.currentUserName,
          handle: '',
        ),
        isMine: true,
        canDelete: true,
        createdAt: DateTime.now(),
        pending: true,
      );
      final wasEmpty = _messages.isEmpty;
      _messages.add(optimistic);
      _replyToNotifier.value = null;
      if (wasEmpty) {
        setState(() {});
      }
      _notifyMessagesChanged();
      _scrollToBottom();

      final saved = await widget.repository.sendMessage(
        content: '',
        attachments: [attachment],
        replyToId: replyTarget?.id,
        clientMessageId: clientMessageId,
      );
      if (!mounted) return;
      _mergeMessage(saved);
      _notifyMessagesChanged();
      _markRead();
    } catch (error) {
      if (!mounted) return;
      if (optimistic != null) {
        final index =
            _messages.indexWhere((item) => item.id == optimistic!.id);
        if (index >= 0) {
          _messages[index] = _messages[index].copyWith(
            pending: false,
            failed: true,
          );
          _notifyMessagesChanged();
        }
      }
      _showSnack(error.toString());
    } finally {
      if (mounted) _isUploadingNotifier.value = false;
    }
  }

  Future<void> _retryFailedMessage(CommunityMessage message) async {
    if (!message.failed) return;
    final clientMessageId = message.clientMessageId ??
        'm_${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(9999)}';
    final index = _messages.indexWhere((item) => item.id == message.id);
    if (index >= 0) {
      _messages[index] = _messages[index].copyWith(
        pending: true,
        failed: false,
      );
      _notifyMessagesChanged();
    }
    try {
      final saved = await widget.repository.sendMessage(
        content: message.content,
        attachments: message.attachments,
        replyToId: message.replyTo?.id,
        clientMessageId: clientMessageId,
      );
      if (!mounted) return;
      _messages.removeWhere((item) => item.id == message.id);
      _mergeMessage(saved);
      _notifyMessagesChanged();
      _markRead();
    } catch (error) {
      if (!mounted) return;
      final failIdx = _messages.indexWhere((item) => item.id == message.id);
      if (failIdx >= 0) {
        _messages[failIdx] = _messages[failIdx].copyWith(
          pending: false,
          failed: true,
        );
        _notifyMessagesChanged();
      }
      _showSnack(error.toString());
    }
  }

  List<CommunityReaction> _optimisticReactions(
    List<CommunityReaction> current,
    String emoji,
  ) {
    final next = <String, CommunityReaction>{
      for (final r in current) r.emoji: r,
    };
    final existing = next[emoji];
    if (existing != null && existing.reacted) {
      if (existing.count <= 1) {
        next.remove(emoji);
      } else {
        next[emoji] = CommunityReaction(
          emoji: existing.emoji,
          count: existing.count - 1,
          reacted: false,
        );
      }
    } else {
      next[emoji] = CommunityReaction(
        emoji: emoji,
        count: (existing?.count ?? 0) + 1,
        reacted: true,
      );
    }
    return next.values.toList()..sort((a, b) => b.count.compareTo(a.count));
  }

  Future<void> _toggleReaction(CommunityMessage message, String emoji) async {
    final opKey = '${message.id}|$emoji';
    if (!_pendingReactions.add(opKey)) return;

    final idx = _messages.indexWhere((item) => item.id == message.id);
    List<CommunityReaction>? before;
    if (idx >= 0) {
      before = _messages[idx].reactions;
      _messages[idx] = _messages[idx].copyWith(
        reactions: _optimisticReactions(before, emoji),
      );
      _notifyMessagesChanged();
    }

    try {
      final reactions =
          await widget.repository.toggleReaction(message.id, emoji);
      if (!mounted) return;
      final currentIdx = _messages.indexWhere((item) => item.id == message.id);
      if (currentIdx >= 0) {
        _messages[currentIdx] =
            _messages[currentIdx].copyWith(reactions: reactions);
        _notifyMessagesChanged();
      }
    } catch (error) {
      if (!mounted) return;
      if (before != null) {
        final currentIdx =
            _messages.indexWhere((item) => item.id == message.id);
        if (currentIdx >= 0) {
          _messages[currentIdx] =
              _messages[currentIdx].copyWith(reactions: before);
          _notifyMessagesChanged();
        }
      }
      _showSnack(error.toString());
    } finally {
      _pendingReactions.remove(opKey);
    }
  }

  Future<void> _deleteMessage(CommunityMessage message) async {
    if (_deletingIds.contains(message.id)) return;
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Xabarni o\'chirish?',
      message: 'Bu xabar guruhdagi barcha uchun o\'chiriladi.',
      confirmLabel: 'O\'chirish',
      isDanger: true,
    );
    if (!confirmed || !mounted) return;

    _deletingIds.add(message.id);
    final idx = _messages.indexWhere((item) => item.id == message.id);
    CommunityMessage? removed;
    if (idx >= 0) {
      removed = _messages.removeAt(idx);
      if (_messages.isEmpty) setState(() {});
      _notifyMessagesChanged();
    }

    try {
      await widget.repository.deleteMessage(message.id);
    } catch (error) {
      if (!mounted) return;
      if (removed != null) {
        _messages.insert(idx.clamp(0, _messages.length), removed);
        if (_messages.length == 1) setState(() {});
        _notifyMessagesChanged();
      }
      _showSnack(error.toString());
    } finally {
      _deletingIds.remove(message.id);
    }
  }

  void _scrollToMessage(String messageId) {
    final idx = _messages.indexWhere((m) => m.id == messageId);
    if (idx < 0) {
      _showSnack('Xabar hozir yuklangan sahifada topilmadi');
      return;
    }
    if (_scrollController.hasClients && _messages.length > 1) {
      final revIdx = _messages.length - 1 - idx;
      final maxExtent = _scrollController.position.maxScrollExtent;
      final target = (maxExtent * (revIdx / (_messages.length - 1))).clamp(
        0.0,
        maxExtent,
      );
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
    _highlightIdNotifier.value = messageId;
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(milliseconds: 2000), () {
      if (mounted && _highlightIdNotifier.value == messageId) {
        _highlightIdNotifier.value = null;
      }
    });
  }

  Future<void> _showMessageActions(
    CommunityMessage message, {
    BuildContext? anchorContext,
  }) async {
    final canCopy = message.content.trim().isNotEmpty;
    final canReport = !message.isMine && !message.pending && !message.failed;

    final actions = <ChatActionItem>[
      const ChatActionItem(
        id: 'reply',
        label: 'Javob berish',
        icon: Icons.reply_rounded,
      ),
      if (canCopy)
        const ChatActionItem(
          id: 'copy',
          label: 'Nusxa olish',
          icon: Icons.copy_rounded,
        ),
      if (message.canEdit && message.messageType == 'text')
        const ChatActionItem(
          id: 'edit',
          label: 'Tahrirlash',
          icon: Icons.edit_outlined,
        ),
      if (message.canDelete)
        const ChatActionItem(
          id: 'delete',
          label: 'O‘chirish',
          icon: Icons.delete_outline_rounded,
          isDanger: true,
          dividerBefore: true,
        ),
      if (canReport) ...[
        ChatActionItem(
          id: 'report_msg',
          label: 'Xabar ustidan shikoyat',
          icon: Icons.flag_outlined,
          isDanger: true,
          dividerBefore: !message.canDelete,
        ),
        if (message.sender.id.isNotEmpty)
          const ChatActionItem(
            id: 'report_user',
            label: 'Foydalanuvchiga shikoyat',
            icon: Icons.person_off_outlined,
            isDanger: true,
          ),
      ],
    ];

    final preview = message.content.trim().isNotEmpty
        ? message.content.trim()
        : (message.attachments.isNotEmpty
              ? '[${message.attachments.length} ta media]'
              : 'Xabar');

    final result = await ChatMessageActionOverlay.show(
      context,
      anchorContext: anchorContext,
      isMine: message.isMine,
      previewText: preview,
      previewSender: message.isMine ? null : message.sender.name,
      previewTime: _formatTime(message.createdAt),
      quickReactions: _kQuickCommunityReactions,
      activeReactions: {
        for (final r in message.reactions)
          if (r.reacted) r.emoji,
      },
      actions: actions,
    );

    if (result == null || !mounted) return;

    if (result.emoji != null) {
      await _toggleReaction(message, result.emoji!);
      return;
    }

    switch (result.actionId) {
      case 'reply':
        _startReply(message);
        break;
      case 'copy':
        await Clipboard.setData(ClipboardData(text: message.content));
        _showSnack('Nusxa olindi');
        break;
      case 'edit':
        _startEdit(message);
        break;
      case 'delete':
        await _deleteMessage(message);
        break;
      case 'report_msg':
        ReportBottomSheet.show(
          context,
          targetId: message.id,
          targetType: 'community_message',
          authorName: message.sender.name,
          snippet: preview,
          apiClient: widget.repository.apiClient,
        );
        break;
      case 'report_user':
        ReportBottomSheet.show(
          context,
          targetId: message.sender.id,
          targetType: 'user',
          authorName: message.sender.name,
          snippet: '@${message.sender.handle}',
          apiClient: widget.repository.apiClient,
        );
        break;
    }
  }

  void _openCommunityInfo() {
    final overview = _overview;
    if (overview == null) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final handleColor = isDark
        ? AppColors.borderDarkElevated
        : AppColors.surfaceLightSubtle;
    final membersFuture = widget.repository.getMembers(limit: 20);
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: isDark
          ? AppColors.surfaceDarkElevated
          : AppColors.surfaceLight,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.74,
        maxChildSize: 0.92,
        minChildSize: 0.42,
        builder: (context, scrollController) => ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(bottom: 16),
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: handleColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: AppColors.slateAccent,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Image.asset(
                    'assets/images/logo.png',
                    cacheWidth: 144,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.groups_rounded,
                      size: 24,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              overview.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (overview.verified) ...[
                            const SizedBox(width: 5),
                            const VerifiedBadge(size: 16),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Ommaviy hamjamiyat guruhi',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? AppColors.textMutedDark
                              : AppColors.textMutedLight,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _GroupStatTile(
                    label: 'A\'zolar',
                    value: '${overview.memberCount}',
                    isDark: isDark,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _GroupStatTile(
                    label: 'Onlayn',
                    value: '${overview.onlineCount}',
                    accentColor: AppColors.success,
                    isDark: isDark,
                  ),
                ),
              ],
            ),
            if (overview.description.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.cardSurface(isDark),
                  borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                ),
                child: Text(
                  overview.description,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: isDark
                        ? AppColors.textSecondaryDark
                        : AppColors.textSecondaryLight,
                  ),
                ),
              ),
            ],
            if (overview.rules.isNotEmpty) ...[
              const SizedBox(height: 18),
              const Text(
                'Guruh qoidalari',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.cardSurface(isDark),
                  borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                ),
                child: Column(
                  children: overview.rules.asMap().entries.map((entry) {
                    return Padding(
                      padding: EdgeInsets.only(
                        bottom: entry.key == overview.rules.length - 1 ? 0 : 8,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 20,
                            height: 20,
                            margin: const EdgeInsets.only(right: 8, top: 1),
                            decoration: BoxDecoration(
                              color: AppColors.accentSurface(isDark),
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '${entry.key + 1}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppColors.accent(isDark),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              entry.value,
                              style: const TextStyle(
                                fontSize: 13,
                                height: 1.42,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
            const SizedBox(height: 18),
            const Text(
              'A\'zolar',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            FutureBuilder<List<CommunityMember>>(
              future: membersFuture,
              builder: (context, snapshot) {
                final members = snapshot.data ?? const <CommunityMember>[];
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                }
                if (members.isEmpty) {
                  return Text(
                    'A\'zolar yuklanmadi',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: isDark
                          ? AppColors.textMutedDark
                          : AppColors.textMutedLight,
                    ),
                  );
                }
                return Column(
                  children: members
                      .map(
                        (member) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              AppAvatar(
                                imageUrl: member.avatarUrl,
                                name: member.name,
                                size: 36,
                                isOnline: member.isOnline,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      member.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      '@${member.handle}',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: isDark
                                            ? AppColors.textMutedDark
                                            : AppColors.textMutedLight,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  String _formatTime(DateTime date) {
    final local = date.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  bool _sameRun(int a, int b) {
    if (a < 0 || b >= _messages.length) return false;
    final first = _messages[a];
    final second = _messages[b];
    if (first.sender.id != second.sender.id) return false;
    if (first.isMine != second.isMine) return false;
    if (!_sameDay(first.createdAt, second.createdAt)) return false;
    return second.createdAt.difference(first.createdAt).inMinutes < 5;
  }

  List<_CommunityItem> _itemsForCurrentVersion() {
    final version = _messagesVersion.value;
    if (_cachedVersion == version) return _cachedItems;

    final items = <_CommunityItem>[];
    DateTime? previousDay;
    for (var i = 0; i < _messages.length; i++) {
      final msg = _messages[i];
      final local = msg.createdAt.toLocal();
      final day = DateTime(local.year, local.month, local.day);
      if (previousDay == null || day != previousDay) {
        items.add(_CommunityDayItem(day));
        previousDay = day;
      }
      items.add(
        _CommunityMessageItem(
          msg,
          isFirstInRun: !_sameRun(i - 1, i),
          isLastInRun: !_sameRun(i, i + 1),
        ),
      );
    }
    _cachedVersion = version;
    _cachedItems = items;
    return items;
  }

  String _formatDayLabel(DateTime day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'Bugun';
    if (diff == 1) return 'Kecha';

    const months = [
      'yanvar',
      'fevral',
      'mart',
      'aprel',
      'may',
      'iyun',
      'iyul',
      'avgust',
      'sentabr',
      'oktabr',
      'noyabr',
      'dekabr',
    ];
    final base = '${day.day}-${months[day.month - 1]}';
    return day.year == now.year ? base : '$base, ${day.year}';
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB'];
    var value = bytes.toDouble();
    var index = 0;
    while (value >= 1024 && index < units.length - 1) {
      value /= 1024;
      index++;
    }
    return '${value.toStringAsFixed(index == 0 ? 0 : 1)} ${units[index]}';
  }

  Future<void> _openExternalUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened) _showSnack('Havolani ochib bo‘lmadi');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final overview = _overview;
    final maxBubbleWidth = MediaQuery.sizeOf(context).width * 0.76;
    final pillBg = AppColors.inputSurface(isDark);
    final iconColor = isDark
        ? AppColors.textPrimaryDark
        : AppColors.textPrimaryLight;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor:
          isDark ? AppColors.backgroundDark : AppColors.backgroundLight,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        titleSpacing: 0,
        title: InkWell(
          onTap: overview == null ? null : _openCommunityInfo,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(11),
                    color: AppColors.slateAccent,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Image.asset(
                    'assets/images/logo.png',
                    cacheWidth: 108,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.groups_rounded,
                      size: 20,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              overview?.name ?? 'Geters Community',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (overview?.verified ?? true) ...[
                            const SizedBox(width: 4),
                            const VerifiedBadge(size: 14),
                          ],
                        ],
                      ),
                      const SizedBox(height: 1),
                      ValueListenableBuilder<String?>(
                        valueListenable: _typingLabelNotifier,
                        builder: (context, typingLabel, _) {
                          if (typingLabel != null) {
                            return Text(
                              '$typingLabel...',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: AppColors.accent(isDark),
                              ),
                            );
                          }
                          return Row(
                            children: [
                              ValueListenableBuilder<bool>(
                                valueListenable: _isConnectedNotifier,
                                builder: (context, connected, _) => Container(
                                  width: 6.5,
                                  height: 6.5,
                                  margin: const EdgeInsets.only(right: 5),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: connected
                                        ? AppColors.success
                                        : AppColors.warning,
                                  ),
                                ),
                              ),
                              Flexible(
                                child: Text(
                                  overview == null
                                      ? 'Yuklanmoqda...'
                                      : '${overview.memberCount} a\'zo · ${overview.onlineCount} onlayn',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: isDark
                                        ? AppColors.textMutedDark
                                        : AppColors.textMutedLight,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          LiquidGlassDropdown<String>(
            optionsBuilder: () => [
              if (_overview != null)
                const LiquidGlassMenuOption(
                  value: 'info',
                  label: 'Guruh haqida',
                  icon: Icons.info_outline_rounded,
                ),
              const LiquidGlassMenuOption(
                value: 'refresh',
                label: 'Yangilash',
                icon: Icons.refresh_rounded,
              ),
            ],
            onSelected: (value) {
              if (value == 'info') {
                _openCommunityInfo();
              } else if (value == 'refresh' && !_isRefreshing) {
                _loadInitial();
              }
            },
            child: Tooltip(
              message: 'Boshqa amallar',
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: pillBg,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.more_vert_rounded,
                  size: 20,
                  color: iconColor,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: Column(
        children: [
          Divider(color: AppColors.hairline(isDark), height: 1),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _error != null && _messages.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 13),
                              ),
                              const SizedBox(height: 12),
                              FilledButton(
                                onPressed: _loadInitial,
                                child: const Text('Qayta urinish'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _messages.isEmpty
                        ? Center(
                            child: Text(
                              'Hozircha xabarlar yo\'q.\nBirinchi bo\'lib yozing!',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: isDark
                                    ? AppColors.textMutedDark
                                    : AppColors.textMutedLight,
                              ),
                            ),
                          )
                        : Stack(
                            children: [
                              ListenableBuilder(
                                listenable: Listenable.merge(
                                  [_messagesVersion, _isLoadingMoreNotifier],
                                ),
                                builder: (context, _) {
                                  if (_messages.isEmpty) {
                                    return Center(
                                      child: Text(
                                        'Hozircha xabarlar yo\'q.\nBirinchi bo\'lib yozing!',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: isDark
                                              ? AppColors.textMutedDark
                                              : AppColors.textMutedLight,
                                        ),
                                      ),
                                    );
                                  }
                                  final items = _itemsForCurrentVersion();
                                  return ListView.builder(
                                    controller: _scrollController,
                                    reverse: true,
                                    addAutomaticKeepAlives: false,
                                    keyboardDismissBehavior:
                                        ScrollViewKeyboardDismissBehavior
                                            .onDrag,
                                    padding: const EdgeInsets.fromLTRB(
                                      12,
                                      10,
                                      12,
                                      16,
                                    ),
                                    itemCount:
                                        items.length + (_hasMore ? 1 : 0),
                                    itemBuilder: (context, index) {
                                      if (_hasMore && index == items.length) {
                                        return Padding(
                                          padding: const EdgeInsets.only(
                                            bottom: 8,
                                          ),
                                          child: Center(
                                            child: _isLoadingMoreNotifier.value
                                                ? const SizedBox(
                                                    width: 16,
                                                    height: 16,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                        ),
                                                  )
                                                : TextButton(
                                                    onPressed: _loadMore,
                                                    child: const Text(
                                                      'Oldingi xabarlar',
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                      ),
                                                    ),
                                                  ),
                                          ),
                                        );
                                      }
                                      final item =
                                          items[items.length - 1 - index];
                                      return switch (item) {
                                        _CommunityDayItem(:final day) =>
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 10,
                                            ),
                                            child: Center(
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 4,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: AppColors.cardSurface(
                                                    isDark,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        AppTheme.radiusFull,
                                                      ),
                                                ),
                                                child: Text(
                                                  _formatDayLabel(day),
                                                  style: TextStyle(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: isDark
                                                        ? AppColors
                                                              .textMutedDark
                                                        : AppColors
                                                              .textMutedLight,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        _CommunityMessageItem() =>
                                          RepaintBoundary(
                                            key: ValueKey(
                                              'comm_msg_${item.message.id}',
                                            ),
                                            child: _buildMessage(
                                              item,
                                              isDark,
                                              maxBubbleWidth: maxBubbleWidth,
                                            ),
                                          ),
                                      };
                                    },
                                  );
                                },
                              ),
                              Positioned(
                                right: 12,
                                bottom: 14,
                                child: _buildJumpToLatest(isDark),
                              ),
                            ],
                          ),
          ),
          KeyboardInsetPadding(
            includeBottomSafeArea: true,
            child: RepaintBoundary(child: _buildComposer(isDark)),
          ),
        ],
      ),
    );
  }

  Widget _buildJumpToLatest(bool isDark) {
    return ValueListenableBuilder<bool>(
      valueListenable: _showJumpToLatest,
      builder: (context, visible, child) {
        return IgnorePointer(
          ignoring: !visible,
          child: AnimatedOpacity(
            opacity: visible ? 1 : 0,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            child: AnimatedScale(
              scale: visible ? 1 : 0.85,
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOut,
              child: child,
            ),
          ),
        );
      },
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.cardSurface(isDark),
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(isDark ? 95 : 28),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _scrollToBottom(),
            customBorder: const CircleBorder(),
            child: SizedBox(
              width: 42,
              height: 42,
              child: Icon(
                Icons.arrow_downward_rounded,
                size: 19,
                color: AppColors.accent(isDark),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMessage(
    _CommunityMessageItem item,
    bool isDark, {
    required double maxBubbleWidth,
  }) {
    final message = item.message;
    final isMe = message.isMine;
    final canAct = !message.pending && !message.failed;
    final sentBg = message.failed
        ? AppColors.dangerSurface
        : (isDark ? AppColors.primary : AppColors.primaryActive);
    final bubbleColor = isMe ? sentBg : AppColors.cardSurface(isDark);
    final textColor = isMe
        ? Colors.white
        : (isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight);
    final metaColor = isMe
        ? Colors.white.withAlpha(200)
        : (isDark ? AppColors.textMutedDark : AppColors.textMutedLight);
    final tailRadius = Radius.circular(item.isLastInRun ? 6 : 18);
    final imageUrls = message.attachments
        .where((a) => a.kind == 'image' && a.url.isNotEmpty)
        .map((a) => a.url)
        .toList(growable: false);

    final bubbleBody = Builder(
      builder: (bubbleCtx) => GestureDetector(
        onTap: message.failed
            ? () => _retryFailedMessage(message)
            : (canAct
                  ? () => _showMessageActions(message, anchorContext: bubbleCtx)
                  : null),
        onLongPress: canAct
            ? () {
                HapticFeedback.mediumImpact();
                _showMessageActions(message, anchorContext: bubbleCtx);
              }
            : null,
        child: Column(
          crossAxisAlignment:
              isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Container(
              constraints: BoxConstraints(maxWidth: maxBubbleWidth),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
              decoration: BoxDecoration(
                color: bubbleColor,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(18),
                  topRight: const Radius.circular(18),
                  bottomLeft: isMe ? const Radius.circular(18) : tailRadius,
                  bottomRight: isMe ? tailRadius : const Radius.circular(18),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!isMe && item.isFirstInRun) ...[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            message.sender.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.accent(isDark),
                            ),
                          ),
                        ),
                        if (message.sender.verified) ...[
                          const SizedBox(width: 4),
                          const VerifiedBadge(size: 13),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                  ],
                  if (message.replyTo != null)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        _scrollToMessage(message.replyTo!.id);
                      },
                      child: Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.fromLTRB(9, 5, 8, 5),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border(
                            left: BorderSide(
                              color: isMe
                                  ? Colors.white
                                  : AppColors.accent(isDark),
                              width: 3,
                            ),
                          ),
                          color: isMe
                              ? Colors.black.withAlpha(32)
                              : AppColors.inputSurface(isDark),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              message.replyTo!.senderName ?? 'Foydalanuvchi',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: isMe
                                    ? Colors.white
                                    : AppColors.accent(isDark),
                              ),
                            ),
                            Text(
                              message.replyTo!.isDeleted
                                  ? 'Xabar o\'chirilgan'
                                  : (message.replyTo!.content.isEmpty
                                        ? 'Ilova'
                                        : message.replyTo!.content),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: isMe
                                    ? Colors.white.withAlpha(220)
                                    : (isDark
                                          ? AppColors.textSecondaryDark
                                          : AppColors.textSecondaryLight),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (message.attachments.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(
                        bottom: message.content.isNotEmpty ? 6 : 2,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: message.attachments
                            .map(
                              (attachment) => _buildAttachment(
                                attachment,
                                isDark,
                                allImageUrls: imageUrls,
                                isMineBubble: isMe,
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  if (message.content.isNotEmpty)
                    Text(
                      message.content,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.4,
                        color: textColor,
                      ),
                    ),
                  const SizedBox(height: 3),
                  Align(
                    alignment: Alignment.centerRight,
                    widthFactor: 1,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (message.failed) ...[
                          const Icon(
                            Icons.error_outline_rounded,
                            size: 12,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 3),
                          const Text(
                            'Qayta yuborish',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        if (message.editedAt != null) ...[
                          Text(
                            'tahrirlangan',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontStyle: FontStyle.italic,
                              color: metaColor,
                            ),
                          ),
                          const SizedBox(width: 4),
                        ],
                        Text(
                          _formatTime(message.createdAt),
                          style: TextStyle(
                            fontSize: 10,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: metaColor,
                          ),
                        ),
                        if (isMe && !message.failed) ...[
                          const SizedBox(width: 4),
                          Icon(
                            message.pending
                                ? Icons.schedule_rounded
                                : Icons.check_rounded,
                            size: 13.5,
                            color: metaColor,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (message.reactions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: message.reactions
                      .map(
                        (reaction) => Material(
                          color: reaction.reacted
                              ? AppColors.accentSurface(isDark)
                              : AppColors.cardSurface(isDark),
                          shape: const StadiumBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () =>
                                _toggleReaction(message, reaction.emoji),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3.5,
                              ),
                              child: Text(
                                '${reaction.emoji} ${reaction.count}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                  fontWeight: reaction.reacted
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: reaction.reacted
                                      ? AppColors.accent(isDark)
                                      : (isDark
                                            ? AppColors.textPrimaryDark
                                            : AppColors.textPrimaryLight),
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
          ],
        ),
      ),
    );

    final alignedRow = isMe
        ? Align(alignment: Alignment.centerRight, child: bubbleBody)
        : Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (item.isLastInRun)
                AppAvatar(
                  imageUrl: message.sender.avatarUrl,
                  name: message.sender.name,
                  size: 32,
                  isVerified: message.sender.verified,
                )
              else
                const SizedBox(width: 32),
              const SizedBox(width: 8),
              Flexible(child: bubbleBody),
            ],
          );

    return ValueListenableBuilder<String?>(
      valueListenable: _highlightIdNotifier,
      builder: (context, highlightId, child) {
        final isHighlighted = highlightId == message.id;
        return Container(
          margin: EdgeInsets.only(top: item.isFirstInRun ? 10 : 3),
          padding: isHighlighted
              ? const EdgeInsets.symmetric(horizontal: 6, vertical: 4)
              : EdgeInsets.zero,
          decoration: isHighlighted
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  color: AppColors.accentSurface(isDark),
                )
              : null,
          child: child,
        );
      },
      child: SwipeToReplyWrapper(
        enabled: canAct,
        onReply: () => _startReply(message),
        child: alignedRow,
      ),
    );
  }

  Widget _buildAttachment(
    CommunityAttachment attachment,
    bool isDark, {
    required List<String> allImageUrls,
    required bool isMineBubble,
  }) {
    if (attachment.kind == 'image') {
      final initialIdx = allImageUrls.indexOf(attachment.url);
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: GestureDetector(
          onTap: () => MediaLightbox.show(
            context,
            urls: allImageUrls.isNotEmpty ? allImageUrls : [attachment.url],
            initialIndex: initialIdx < 0 ? 0 : initialIdx,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AppMediaImage(
              source: attachment.url,
              width: 230,
              height: 170,
              maxCacheWidth: 640,
              fit: BoxFit.cover,
            ),
          ),
        ),
      );
    }

    final isVideo = attachment.kind == 'video';
    final cardColor = isMineBubble
        ? Colors.black.withAlpha(32)
        : AppColors.inputSurface(isDark);
    final fgColor = isMineBubble
        ? Colors.white
        : (isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight);
    final subColor = isMineBubble
        ? Colors.white.withAlpha(190)
        : (isDark ? AppColors.textMutedDark : AppColors.textMutedLight);

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        onTap: () => _openExternalUrl(attachment.url),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: cardColor,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isVideo
                    ? Icons.play_circle_outline_rounded
                    : Icons.description_outlined,
                size: 22,
                color: isMineBubble ? Colors.white : AppColors.accent(isDark),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      attachment.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: fgColor,
                      ),
                    ),
                    Text(
                      '${_formatBytes(attachment.sizeBytes)} · ${isVideo ? 'video' : 'fayl'}',
                      style: TextStyle(fontSize: 10, color: subColor),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.open_in_new_rounded, size: 14, color: subColor),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildComposer(bool isDark) {
    final fieldFill = AppColors.inputSurface(isDark);

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
        border: Border(
          top: BorderSide(
            color: AppColors.hairline(isDark),
            width: AppSizes.borderHairline,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListenableBuilder(
            listenable: Listenable.merge([_replyToNotifier, _editingNotifier]),
            builder: (context, _) {
              final editing = _editingNotifier.value;
              final replyTo = _replyToNotifier.value;
              final isEditing = editing != null;
              final target = isEditing ? editing : replyTo;
              if (target == null) return const SizedBox.shrink();

              final label = isEditing
                  ? 'Xabarni tahrirlash'
                  : '${target.sender.name} ga javob';
              final preview = target.content.trim().isNotEmpty
                  ? target.content.trim()
                  : 'Ilova';

              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.fromLTRB(12, 7, 6, 7),
                decoration: BoxDecoration(
                  color: fieldFill,
                  borderRadius: BorderRadius.circular(14),
                  border: Border(
                    left: BorderSide(
                      color: AppColors.accent(isDark),
                      width: 3,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isEditing ? Icons.edit_outlined : Icons.reply_rounded,
                      size: 16,
                      color: AppColors.accent(isDark),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.accent(isDark),
                            ),
                          ),
                          Text(
                            preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark
                                  ? AppColors.textSecondaryDark
                                  : AppColors.textSecondaryLight,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _cancelComposerContext,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close_rounded, size: 17),
                    ),
                  ],
                ),
              );
            },
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: _isUploadingNotifier,
                builder: (context, isUploading, _) {
                  final button = Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: fieldFill,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: isUploading
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.accent(isDark),
                              ),
                            )
                          : Icon(
                              Icons.add_rounded,
                              size: 22,
                              color: isDark
                                  ? AppColors.textSecondaryDark
                                  : AppColors.textSecondaryLight,
                            ),
                    ),
                  );
                  if (isUploading) return button;
                  return LiquidGlassDropdown<String>(
                    options: const [
                      LiquidGlassMenuOption(
                        value: 'image',
                        label: 'Rasm yuborish',
                        icon: Icons.photo_library_outlined,
                      ),
                      LiquidGlassMenuOption(
                        value: 'video',
                        label: 'Video yuborish',
                        icon: Icons.videocam_outlined,
                      ),
                    ],
                    onSelected: (choice) =>
                        _pickAttachment(video: choice == 'video'),
                    child: Tooltip(
                      message: 'Rasm yoki video',
                      child: button,
                    ),
                  );
                },
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: fieldFill,
                    borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                  ),
                  child: ValueListenableBuilder<ChatPreferences>(
                    valueListenable: ChatPreferencesStore.notifier,
                    builder: (context, prefs, _) {
                      return TextField(
                        controller: _textController,
                        focusNode: _focusNode,
                        minLines: 1,
                        maxLines: 5,
                        textInputAction: prefs.enterToSend
                            ? TextInputAction.send
                            : TextInputAction.newline,
                        onChanged: (_) => _notifyTyping(),
                        onSubmitted: prefs.enterToSend ? (_) => _send() : null,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: isDark
                              ? AppColors.textPrimaryDark
                              : AppColors.textPrimaryLight,
                        ),
                        decoration: const InputDecoration(
                          hintText: 'Guruhga xabar yozing...',
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(vertical: 10.5),
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ValueListenableBuilder<bool>(
                valueListenable: _hasComposerText,
                builder: (context, hasText, _) {
                  final activeBg = isDark
                      ? AppColors.primary
                      : AppColors.primaryActive;
                  return AnimatedScale(
                    scale: hasText ? 1 : 0.92,
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOut,
                    child: IconButton(
                      onPressed: hasText ? _send : null,
                      tooltip: 'Yuborish',
                      style: IconButton.styleFrom(
                        backgroundColor: hasText ? activeBg : fieldFill,
                        disabledBackgroundColor: fieldFill,
                        foregroundColor: Colors.white,
                        disabledForegroundColor: isDark
                            ? AppColors.textMutedDark
                            : AppColors.textMutedLight,
                        shape: const CircleBorder(),
                        padding: const EdgeInsets.all(10),
                        minimumSize: const Size(42, 42),
                      ),
                      icon: const Icon(Icons.send_rounded, size: 18),
                    ),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GroupStatTile extends StatelessWidget {
  final String label;
  final String value;
  final Color? accentColor;
  final bool isDark;

  const _GroupStatTile({
    required this.label,
    required this.value,
    this.accentColor,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.cardSurface(isDark),
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: accentColor ??
                  (isDark
                      ? AppColors.textPrimaryDark
                      : AppColors.textPrimaryLight),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              color: isDark
                  ? AppColors.textMutedDark
                  : AppColors.textMutedLight,
            ),
          ),
        ],
      ),
    );
  }
}

sealed class _CommunityItem {
  const _CommunityItem();
}

class _CommunityDayItem extends _CommunityItem {
  final DateTime day;
  const _CommunityDayItem(this.day);
}

class _CommunityMessageItem extends _CommunityItem {
  final CommunityMessage message;
  final bool isFirstInRun;
  final bool isLastInRun;

  const _CommunityMessageItem(
    this.message, {
    required this.isFirstInRun,
    required this.isLastInRun,
  });
}
