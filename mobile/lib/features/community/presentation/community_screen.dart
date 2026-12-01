import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../../core/widgets/keyboard_inset_padding.dart';
import '../../../core/widgets/report_bottom_sheet.dart';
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
  final ValueNotifier<String?> _typingLabelNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<String?> _highlightIdNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<CommunityMessage?> _replyToNotifier =
      ValueNotifier<CommunityMessage?>(null);
  final ValueNotifier<int> _messagesVersion = ValueNotifier<int>(0);
  final ValueNotifier<bool> _isSendingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _isUploadingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _isLoadingMoreNotifier = ValueNotifier<bool>(false);

  CommunityOverview? _overview;
  final List<CommunityMessage> _messages = [];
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
    _hasComposerText.dispose();
    _isConnectedNotifier.dispose();
    _typingLabelNotifier.dispose();
    _highlightIdNotifier.dispose();
    _replyToNotifier.dispose();
    _messagesVersion.dispose();
    _isSendingNotifier.dispose();
    _isUploadingNotifier.dispose();
    _isLoadingMoreNotifier.dispose();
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
      _messagesVersion.value++;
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
      _messagesVersion.value++;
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
      _messagesVersion.value++;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    } finally {
      if (mounted) _isLoadingMoreNotifier.value = false;
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 80 &&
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
          curve: Curves.easeOut,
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

  void _handleStreamEvent(String type, Map<String, dynamic> data) {
    if (!mounted) return;
    switch (type) {
      case 'message:new':
      case 'message:updated':
        final raw = data['message'];
        if (raw is Map<String, dynamic>) {
          final message = CommunityMessage.fromJson(raw);
          final wasEmpty = _messages.isEmpty;
          final wasAtBottom = !_scrollController.hasClients ||
              _scrollController.position.pixels <= 140;
          _mergeMessage(message);
          if (wasEmpty) {
            setState(() {});
          }
          _messagesVersion.value++;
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
            _messagesVersion.value++;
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
        if (changed) _messagesVersion.value++;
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
    _messages.removeWhere((item) {
      return item.id == message.id ||
          (message.clientMessageId != null &&
              item.clientMessageId == message.clientMessageId);
    });
    if (_messages.isEmpty ||
        !message.createdAt.isBefore(_messages.last.createdAt)) {
      _messages.add(message);
    } else {
      _messages.add(message);
      _messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    }
    if (_messages.length > _maxInMemoryMessages) {
      _messages.removeRange(0, _messages.length - _maxInMemoryMessages);
      _hasMore = false;
    }
  }

  void _notifyTyping() {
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

  Future<void> _send() async {
    final content = _textController.text.trim();
    if (content.isEmpty || _isSendingNotifier.value) return;

    final replyTarget = _replyToNotifier.value;
    final clientMessageId =
        'm_${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(9999)}';
    final optimistic = CommunityMessage(
      id: 'pending_$clientMessageId',
      content: content,
      messageType: 'text',
      attachments: const [],
      clientMessageId: clientMessageId,
      sender: CommunitySender(
        id: widget.currentUserId,
        name: widget.currentUserName,
        handle: '',
      ),
      isMine: true,
      createdAt: DateTime.now(),
      pending: true,
    );

    final wasEmpty = _messages.isEmpty;
    _messages.add(optimistic);
    _isSendingNotifier.value = true;
    _replyToNotifier.value = null;
    if (wasEmpty) {
      setState(() {});
    }
    _messagesVersion.value++;
    _textController.clear();
    _scrollToBottom();

    try {
      final saved = await widget.repository.sendMessage(
        content: content,
        replyToId: replyTarget?.id,
        clientMessageId: clientMessageId,
      );
      if (!mounted) return;
      _messages.removeWhere((item) => item.id == optimistic.id);
      _mergeMessage(saved);
      _messagesVersion.value++;
      _markRead();
    } catch (error) {
      if (!mounted) return;
      final index = _messages.indexWhere((item) => item.id == optimistic.id);
      if (index >= 0) {
        _messages[index] = _messages[index].copyWith(
          pending: false,
          failed: true,
        );
        _messagesVersion.value++;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    } finally {
      if (mounted) _isSendingNotifier.value = false;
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
      optimistic = CommunityMessage(
        id: 'pending_$clientMessageId',
        content: '',
        messageType: attachment.kind,
        attachments: [attachment],
        clientMessageId: clientMessageId,
        sender: CommunitySender(
          id: widget.currentUserId,
          name: widget.currentUserName,
          handle: '',
        ),
        isMine: true,
        createdAt: DateTime.now(),
        pending: true,
      );
      final replyTarget = _replyToNotifier.value;
      final wasEmpty = _messages.isEmpty;
      _messages.add(optimistic);
      if (wasEmpty) {
        setState(() {});
      }
      _messagesVersion.value++;
      _scrollToBottom();

      final saved = await widget.repository.sendMessage(
        content: '',
        attachments: [attachment],
        replyToId: replyTarget?.id,
        clientMessageId: clientMessageId,
      );
      if (!mounted) return;
      _messages.removeWhere((item) => item.id == optimistic!.id);
      _replyToNotifier.value = null;
      _mergeMessage(saved);
      _messagesVersion.value++;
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
          _messagesVersion.value++;
        }
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    } finally {
      if (mounted) _isUploadingNotifier.value = false;
    }
  }

  Future<void> _retryFailedMessage(CommunityMessage message) async {
    if (!message.failed || _isSendingNotifier.value) return;
    final clientMessageId = message.clientMessageId ??
        'm_${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(9999)}';
    final index = _messages.indexWhere((item) => item.id == message.id);
    if (index >= 0) {
      _messages[index] = _messages[index].copyWith(
        pending: true,
        failed: false,
      );
      _messagesVersion.value++;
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
      _messagesVersion.value++;
      _markRead();
    } catch (error) {
      if (!mounted) return;
      final failIdx = _messages.indexWhere((item) => item.id == message.id);
      if (failIdx >= 0) {
        _messages[failIdx] = _messages[failIdx].copyWith(
          pending: false,
          failed: true,
        );
        _messagesVersion.value++;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    }
  }

  Future<void> _toggleReaction(CommunityMessage message, String emoji) async {
    final opKey = '${message.id}|$emoji';
    if (!_pendingReactions.add(opKey)) return;
    try {
      final reactions =
          await widget.repository.toggleReaction(message.id, emoji);
      if (!mounted) return;
      final index = _messages.indexWhere((item) => item.id == message.id);
      if (index >= 0) {
        _messages[index] = _messages[index].copyWith(reactions: reactions);
        _messagesVersion.value++;
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    } finally {
      _pendingReactions.remove(opKey);
    }
  }

  Future<void> _deleteMessage(CommunityMessage message) async {
    if (_deletingIds.contains(message.id)) return;
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Xabarni o\'chirish',
      message: 'Bu xabar guruhdagi barcha uchun o\'chiriladi.',
      confirmLabel: 'O\'chirish',
      isDanger: true,
    );
    if (!confirmed || !mounted) return;
    _deletingIds.add(message.id);
    try {
      await widget.repository.deleteMessage(message.id);
      if (!mounted) return;
      _messages.removeWhere((item) => item.id == message.id);
      if (_messages.isEmpty) {
        setState(() {});
      }
      _messagesVersion.value++;
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    } finally {
      _deletingIds.remove(message.id);
    }
  }

  Future<void> _editMessage(CommunityMessage message) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _EditMessageDialog(initialText: message.content),
    );
    if (result == null || result.isEmpty || result == message.content) return;
    try {
      final updated =
          await widget.repository.editMessage(message.id, result);
      if (!mounted) return;
      _mergeMessage(updated);
      _messagesVersion.value++;
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    }
  }

  void _scrollToMessage(String messageId) {
    final idx = _messages.indexWhere((m) => m.id == messageId);
    if (idx < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Xabar hozir yuklangan sahifada topilmadi')),
      );
      return;
    }
    if (_scrollController.hasClients && _messages.length > 1) {
      final revIdx = _messages.length - 1 - idx;
      final maxExtent = _scrollController.position.maxScrollExtent;
      final target = (maxExtent * (revIdx / (_messages.length - 1)))
          .clamp(0.0, maxExtent);
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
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

  void _showMessageActions(CommunityMessage message) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final handleColor = isDark
        ? AppColors.borderDarkElevated
        : AppColors.surfaceLightSubtle;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor:
          isDark ? AppColors.surfaceDarkElevated : AppColors.surfaceLight,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 2),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: handleColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: kCommunityReactionOptions
                    .map(
                      (emoji) => InkWell(
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          _toggleReaction(message, emoji);
                        },
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            color: isDark
                                ? AppColors.surfaceDarkSubtle
                                : AppColors.surfaceLightSubtle,
                          ),
                          child: Text(emoji, style: const TextStyle(fontSize: 18)),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.reply_rounded),
              title: const Text('Javob berish'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _replyToNotifier.value = message;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _focusNode.requestFocus();
                });
              },
            ),
            if (message.canEdit && message.messageType == 'text')
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Tahrirlash'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _editMessage(message);
                },
              ),
            if (message.canDelete)
              ListTile(
                leading: Icon(Icons.delete_outline, color: AppColors.danger),
                title: Text(
                  'O\'chirish',
                  style: const TextStyle(color: AppColors.danger),
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _deleteMessage(message);
                },
              ),
            if (!message.isMine && !message.pending && !message.failed) ...[
              ListTile(
                leading: const Icon(Icons.flag_outlined, color: AppColors.danger),
                title: const Text(
                  'Xabar ustidan shikoyat qilish',
                  style: TextStyle(color: AppColors.danger),
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  final snippet = message.content.trim().isNotEmpty
                      ? message.content.trim()
                      : (message.attachments.isNotEmpty
                          ? '[${message.attachments.length} ta media]'
                          : 'Guruh xabari');
                  ReportBottomSheet.show(
                    context,
                    targetId: message.id,
                    targetType: 'community_message',
                    authorName: message.sender.name,
                    snippet: snippet,
                    apiClient: widget.repository.apiClient,
                  );
                },
              ),
              if (message.sender.id.isNotEmpty)
                ListTile(
                  leading: const Icon(
                    Icons.person_off_outlined,
                    color: AppColors.danger,
                  ),
                  title: const Text(
                    'Foydalanuvchi ustidan shikoyat qilish',
                    style: TextStyle(color: AppColors.danger),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    ReportBottomSheet.show(
                      context,
                      targetId: message.sender.id,
                      targetType: 'user',
                      authorName: message.sender.name,
                      snippet: '@${message.sender.handle}',
                      apiClient: widget.repository.apiClient,
                    );
                  },
                ),
            ],
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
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
      backgroundColor:
          isDark ? AppColors.surfaceDarkElevated : AppColors.surfaceLight,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        maxChildSize: 0.92,
        minChildSize: 0.4,
        builder: (context, scrollController) => ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(bottom: 14),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: handleColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Text(
              overview.name,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              overview.description,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: isDark
                    ? AppColors.textMutedDark
                    : AppColors.textMutedLight,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '${overview.memberCount} a\'zo · ${overview.onlineCount} onlayn · Ommaviy guruh',
              style: TextStyle(
                fontSize: 12,
                color: isDark
                    ? AppColors.textSecondaryDark
                    : AppColors.textSecondaryLight,
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Guruh qoidalari',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            ...overview.rules.asMap().entries.map(
                  (entry) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${entry.key + 1}. ',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        Expanded(
                          child: Text(
                            entry.value,
                            style: const TextStyle(fontSize: 12.5, height: 1.4),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            const SizedBox(height: 18),
            const Text(
              'A\'zolar',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            FutureBuilder<List<CommunityMember>>(
              future: membersFuture,
              builder: (context, snapshot) {
                final members = snapshot.data ?? const <CommunityMember>[];
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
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
                  return const Text('A\'zolar yuklanmadi');
                }
                return Column(
                  children: members
                      .map(
                        (member) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: AppAvatar(
                            imageUrl: member.avatarUrl,
                            name: member.name,
                            size: 34,
                            isOnline: member.isOnline,
                          ),
                          title: Text(
                            member.name,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            '@${member.handle}',
                            style: const TextStyle(fontSize: 11),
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

  String _dateLabel(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(date.year, date.month, date.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'Bugun';
    if (diff == 1) return 'Kecha';
    return '${date.day}.${date.month.toString().padLeft(2, '0')}.${date.year}';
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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final overview = _overview;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor:
          isDark ? AppColors.backgroundDark : AppColors.backgroundLight,
      appBar: AppBar(
        titleSpacing: 4,
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: AppColors.slateAccent,
              ),
              clipBehavior: Clip.antiAlias,
              child: Image.asset(
                'assets/images/logo.png',
                cacheWidth: 102,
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
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (overview?.verified ?? true) ...[
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.verified_rounded,
                          size: 14,
                          color: AppColors.verified,
                        ),
                      ],
                    ],
                  ),
                  Text(
                    overview == null
                        ? 'Yuklanmoqda...'
                        : '${overview.memberCount} a\'zo · ${overview.onlineCount} onlayn',
                    style: TextStyle(
                      fontSize: 10.5,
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
        actions: [
          ValueListenableBuilder<bool>(
            valueListenable: _isConnectedNotifier,
            builder: (context, connected, _) => Container(
              width: 7,
              height: 7,
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: connected ? AppColors.success : AppColors.warning,
              ),
            ),
          ),
          IconButton(
            onPressed: _openCommunityInfo,
            icon: const Icon(Icons.info_outline_rounded, size: 20),
            tooltip: 'Guruh haqida',
          ),
          IconButton(
            onPressed: _isRefreshing ? null : _loadInitial,
            icon: const Icon(Icons.refresh_rounded, size: 20),
            tooltip: 'Yangilash',
          ),
        ],
      ),
      body: Column(
        children: [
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
                                style: const TextStyle(fontSize: 12.5),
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
                                fontSize: 12.5,
                                color: isDark
                                    ? AppColors.textMutedDark
                                    : AppColors.textMutedLight,
                              ),
                            ),
                          )
                        : ListenableBuilder(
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
                                      fontSize: 12.5,
                                      color: isDark
                                          ? AppColors.textMutedDark
                                          : AppColors.textMutedLight,
                                    ),
                                  ),
                                );
                              }
                              return ListView.builder(
                                controller: _scrollController,
                                reverse: true,
                                addAutomaticKeepAlives: false,
                                keyboardDismissBehavior:
                                    ScrollViewKeyboardDismissBehavior.onDrag,
                                padding:
                                    const EdgeInsets.fromLTRB(12, 12, 12, 16),
                                itemCount:
                                    _messages.length + (_hasMore ? 1 : 0),
                                itemBuilder: (context, index) {
                                  if (_hasMore && index == _messages.length) {
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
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
                                                  style:
                                                      TextStyle(fontSize: 11.5),
                                                ),
                                              ),
                                      ),
                                    );
                                  }
                                  final messageIndex =
                                      _messages.length - 1 - index;
                                  final message = _messages[messageIndex];
                                  final previous = messageIndex > 0
                                      ? _messages[messageIndex - 1]
                                      : null;
                                  final showDate = previous == null ||
                                      _dateLabel(previous.createdAt) !=
                                          _dateLabel(message.createdAt);

                                  return Column(
                                    key: ValueKey('comm_msg_${message.id}'),
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (showDate)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 10,
                                          ),
                                          child: Center(
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 3,
                                              ),
                                              decoration: BoxDecoration(
                                                color: isDark
                                                    ? AppColors
                                                        .surfaceDarkSubtle
                                                    : AppColors
                                                        .surfaceLightSubtle,
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                              child: Text(
                                                _dateLabel(message.createdAt),
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w600,
                                                  color: isDark
                                                      ? AppColors.textMutedDark
                                                      : AppColors
                                                          .textMutedLight,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      _buildMessage(message, isDark),
                                    ],
                                  );
                                },
                              );
                            },
                          ),
          ),
          ValueListenableBuilder<String?>(
            valueListenable: _typingLabelNotifier,
            builder: (context, typingLabel, _) {
              if (typingLabel == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(left: 16, bottom: 2),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    typingLabel,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: isDark
                          ? AppColors.textMutedDark
                          : AppColors.textMutedLight,
                    ),
                  ),
                ),
              );
            },
          ),
          KeyboardInsetPadding(
            includeBottomSafeArea: true,
            child: RepaintBoundary(child: _buildComposer(isDark)),
          ),
        ],
      ),
    );
  }

  Widget _buildMessage(CommunityMessage message, bool isDark) {
    final bubbleColor = message.isMine
        ? AppColors.accentSurface(isDark)
        : AppColors.cardSurface(isDark);

    return ValueListenableBuilder<String?>(
      valueListenable: _highlightIdNotifier,
      builder: (context, highlightId, child) {
        final isHighlighted = highlightId == message.id;
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: isHighlighted ? AppColors.accentSurface(isDark) : null,
          ),
          child: child,
        );
      },
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppAvatar(
            imageUrl: message.sender.avatarUrl,
            name: message.sender.name,
            size: 32,
            isVerified: message.sender.verified,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        message.sender.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (message.sender.handle.isNotEmpty) ...[
                      const SizedBox(width: 4),
                      Text(
                        '@${message.sender.handle}',
                        style: TextStyle(
                          fontSize: 10,
                          color: isDark
                              ? AppColors.textMutedDark
                              : AppColors.textMutedLight,
                        ),
                      ),
                    ],
                    const SizedBox(width: 6),
                    Text(
                      _formatTime(message.createdAt),
                      style: TextStyle(
                        fontSize: 9.5,
                        color: isDark
                            ? AppColors.textSubMutedDark
                            : AppColors.textMutedLight,
                      ),
                    ),
                    if (message.editedAt != null) ...[
                      const SizedBox(width: 4),
                      Text(
                        'tahrirlangan',
                        style: TextStyle(
                          fontSize: 9,
                          color: isDark
                              ? AppColors.textSubMutedDark
                              : AppColors.textMutedLight,
                        ),
                      ),
                    ],
                    if (message.pending) ...[
                      const SizedBox(width: 6),
                      const SizedBox(
                        width: 10,
                        height: 10,
                        child: CircularProgressIndicator(strokeWidth: 1.5),
                      ),
                    ],
                    if (message.failed) ...[
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: () => _retryFailedMessage(message),
                        borderRadius: BorderRadius.circular(10),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.error_outline,
                                size: 12,
                                color: AppColors.danger,
                              ),
                              SizedBox(width: 3),
                              Text(
                                'Qayta yuborish',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.danger,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                GestureDetector(
                  onTap: message.failed
                      ? () => _retryFailedMessage(message)
                      : null,
                  onLongPress: () => _showMessageActions(message),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: bubbleColor,
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(4),
                        topRight: Radius.circular(16),
                        bottomLeft: Radius.circular(16),
                        bottomRight: Radius.circular(16),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (message.replyTo != null)
                          InkWell(
                            onTap: () =>
                                _scrollToMessage(message.replyTo!.id),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 6),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                border: Border(
                                  left: BorderSide(
                                    color: AppColors.accent(isDark),
                                    width: 2.5,
                                  ),
                                ),
                                color: isDark
                                    ? AppColors.backgroundDark.withAlpha(110)
                                    : AppColors.surfaceLight,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${message.replyTo!.senderName ?? 'Foydalanuvchi'} ga javob',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.accent(isDark),
                                    ),
                                  ),
                                  Text(
                                    message.replyTo!.isDeleted
                                        ? 'Xabar o\'chirilgan'
                                        : (message.replyTo!.content.isEmpty
                                            ? '📎 Ilova'
                                            : message.replyTo!.content),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: isDark
                                          ? AppColors.textMutedDark
                                          : AppColors.textSecondaryLight,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (message.content.isNotEmpty)
                          Text(
                            message.content,
                            style: const TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                            ),
                          ),
                        if (message.attachments.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Column(
                              children: message.attachments
                                  .map((attachment) =>
                                      _buildAttachment(attachment, isDark))
                                  .toList(),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ...message.reactions.map(
                      (reaction) => Material(
                        color: reaction.reacted
                            ? AppColors.accentSurface(isDark)
                            : AppColors.inputSurface(isDark),
                        shape: const StadiumBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => _toggleReaction(message, reaction.emoji),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            child: Text(
                              '${reaction.emoji} ${reaction.count}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: reaction.reacted
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: reaction.reacted
                                    ? AppColors.accent(isDark)
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Material(
                      color: AppColors.inputSurface(isDark),
                      shape: const StadiumBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => _showMessageActions(message),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          child: Icon(
                            Icons.add_reaction_outlined,
                            size: 13,
                            color: isDark
                                ? AppColors.textMutedDark
                                : AppColors.textMutedLight,
                          ),
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () {
                        _replyToNotifier.value = message;
                        _focusNode.requestFocus();
                      },
                      borderRadius: BorderRadius.circular(16),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.reply_rounded,
                          size: 15,
                          color: isDark
                              ? AppColors.textMutedDark
                              : AppColors.textMutedLight,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAttachment(CommunityAttachment attachment, bool isDark) {
    if (attachment.kind == 'image') {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: InkWell(
          onTap: () => launchUrl(
            Uri.parse(attachment.url),
            mode: LaunchMode.externalApplication,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.network(
              attachment.url,
              cacheWidth: 720,
              fit: BoxFit.cover,
              loadingBuilder: (context, child, progress) {
                if (progress == null) return child;
                return const SizedBox(
                  height: 120,
                  child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                );
              },
              errorBuilder: (_, _, _) => Container(
                padding: const EdgeInsets.all(10),
                color: isDark ? Colors.black : AppColors.surfaceLightSubtle,
                child: Text(
                  attachment.name,
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final isVideo = attachment.kind == 'video';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        onTap: () => launchUrl(
          Uri.parse(attachment.url),
          mode: LaunchMode.externalApplication,
        ),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: AppColors.inputSurface(isDark),
          ),
          child: Row(
            children: [
              Icon(
                isVideo ? Icons.play_circle_outline_rounded : Icons.description_outlined,
                size: 22,
                color: AppColors.accent(isDark),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      attachment.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${_formatBytes(attachment.sizeBytes)} · ${isVideo ? 'video' : 'fayl'}',
                      style: TextStyle(
                        fontSize: 9.5,
                        color: isDark
                            ? AppColors.textMutedDark
                            : AppColors.textMutedLight,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.open_in_new_rounded,
                size: 14,
                color: isDark
                    ? AppColors.textMutedDark
                    : AppColors.textMutedLight,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildComposer(bool isDark) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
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
          ValueListenableBuilder<CommunityMessage?>(
            valueListenable: _replyToNotifier,
            builder: (context, replyTo, _) {
              if (replyTo == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: AppColors.accentSurface(isDark),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.reply_rounded,
                        size: 14,
                        color: AppColors.accent(isDark),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${replyTo.sender.name} ga javob',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.accent(isDark),
                              ),
                            ),
                            Text(
                              replyTo.content.isEmpty
                                  ? '📎 Ilova'
                                  : replyTo.content,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                color: isDark
                                    ? AppColors.textMutedDark
                                    : AppColors.textMutedLight,
                              ),
                            ),
                          ],
                        ),
                      ),
                      InkWell(
                        onTap: () => _replyToNotifier.value = null,
                        child: const Icon(Icons.close_rounded, size: 14),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          Row(
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: _isUploadingNotifier,
                builder: (context, isUploading, _) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      onPressed: isUploading
                          ? null
                          : () => _pickAttachment(video: false),
                      icon: isUploading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.image_outlined, size: 21),
                      tooltip: 'Rasm yuklash',
                    ),
                    IconButton(
                      onPressed: isUploading
                          ? null
                          : () => _pickAttachment(video: true),
                      icon: const Icon(Icons.videocam_outlined, size: 21),
                      tooltip: 'Video yuklash',
                    ),
                  ],
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _textController,
                  focusNode: _focusNode,
                  minLines: 1,
                  maxLines: 5,
                  textInputAction: TextInputAction.newline,
                  onChanged: (_) => _notifyTyping(),
                  decoration: InputDecoration(
                    hintText: 'Guruhga xabar yozing...',
                    hintStyle: TextStyle(
                      fontSize: 12.5,
                      color: isDark
                          ? AppColors.textMutedDark
                          : AppColors.textMutedLight,
                    ),
                    filled: true,
                    fillColor: AppColors.inputSurface(isDark),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                      borderSide: BorderSide(
                        color: AppColors.accent(isDark),
                        width: 1.5,
                      ),
                    ),
                  ),
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              const SizedBox(width: 6),
              ListenableBuilder(
                listenable: Listenable.merge(
                  [_hasComposerText, _isSendingNotifier],
                ),
                builder: (context, _) {
                  final hasText = _hasComposerText.value;
                  final isSending = _isSendingNotifier.value;
                  return IconButton.filled(
                    onPressed: (isSending || !hasText) ? null : _send,
                    style: IconButton.styleFrom(
                      backgroundColor:
                          isDark ? AppColors.primary : AppColors.slateAccent,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppColors.inputSurface(isDark),
                    ),
                    icon: isSending
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.send_rounded, size: 18),
                    tooltip: 'Yuborish',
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

class _EditMessageDialog extends StatefulWidget {
  final String initialText;

  const _EditMessageDialog({required this.initialText});

  @override
  State<_EditMessageDialog> createState() => _EditMessageDialogState();
}

class _EditMessageDialogState extends State<_EditMessageDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialText);
  final FocusNode _focusNode = FocusNode();
  bool _focusScheduled = false;
  VoidCallback? _routeStatusRemover;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_focusScheduled) return;
    _focusScheduled = true;
    final anim = ModalRoute.of(context)?.animation;
    if (anim == null || anim.status == AnimationStatus.completed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
      return;
    }
    void onStatus(AnimationStatus status) {
      if (status == AnimationStatus.completed) {
        anim.removeStatusListener(onStatus);
        _routeStatusRemover = null;
        if (mounted) _focusNode.requestFocus();
      }
    }
    _routeStatusRemover = () => anim.removeStatusListener(onStatus);
    anim.addStatusListener(onStatus);
  }

  @override
  void dispose() {
    _routeStatusRemover?.call();
    _routeStatusRemover = null;
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Xabarni tahrirlash'),
      content: TextField(
        controller: _controller,
        focusNode: _focusNode,
        maxLines: 4,
        minLines: 1,
        decoration: const InputDecoration(hintText: 'Yangi matn'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Bekor qilish'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Saqlash'),
        ),
      ],
    );
  }
}
