import 'dart:async';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/upload_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../../core/widgets/keyboard_inset_padding.dart';
import '../../../core/widgets/report_bottom_sheet.dart';
import '../../../core/widgets/verified_badge.dart';
import '../../calls/data/calls_controller.dart';
import '../../calls/models/call_session.dart';
import '../../calls/presentation/call_screen.dart';
import '../models/conversation.dart';
import '../data/messages_controller.dart';

class ChatDetailScreen extends StatefulWidget {
  final Conversation conversation;
  final MessagesController controller;
  final CallsController? callsController;

  const ChatDetailScreen({
    super.key,
    required this.conversation,
    required this.controller,
    this.callsController,
  });

  @override
  State<ChatDetailScreen> createState() => _ChatDetailScreenState();
}

class _ChatDetailScreenState extends State<ChatDetailScreen>
    with WidgetsBindingObserver {
  static const Duration _pollInterval = Duration(seconds: 15);

  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _inputFocus = FocusNode();

  Timer? _pollTimer;
  final ValueNotifier<bool> _showJumpToLatest = ValueNotifier<bool>(false);
  late final Listenable _headerListenable = widget.controller
      .headerListenableFor(widget.conversation.id);
  late final Listenable _messagesListenable = widget.controller
      .messagesListenableFor(widget.conversation.id);
  bool _scrollQueued = false;
  bool _pendingAnimateScroll = false;
  bool _isAppForeground = true;

  List<DirectMessage>? _cachedSourceMessages;
  int _cachedMessageCount = -1;
  String? _cachedLastMessageId;
  List<_ChatItem> _cachedChatItems = const [];

  DirectMessage? _replyTo;
  DirectMessage? _editing;
  bool _sendingMedia = false;
  bool _searchMode = false;
  bool _searching = false;
  List<DirectMessage> _searchResults = const [];
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;

  /// Message bookkeeping so a new message can pull the list down only when the
  /// reader is already looking at the newest one.
  int _knownCount = 0;
  String? _knownLastId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scrollController.addListener(_onScroll);
    widget.controller.addListener(_onControllerChanged);

    widget.controller.setActiveConversation(widget.conversation.id);
    widget.controller.loadMessages(widget.conversation.id);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.controller.markConversationRead(widget.conversation.id);
      _knownCount = widget.controller
          .messagesFor(widget.conversation.id)
          .length;
      _knownLastId = _lastMessageId();
    });

    _startPollTimer();
  }

  void _startPollTimer() {
    _pollTimer?.cancel();
    // Safety net for environments where the realtime stream never delivers
    // (multi-instance deployments, proxies that buffer SSE).
    _pollTimer = Timer.periodic(_pollInterval, (_) {
      if (!_isAppForeground || widget.controller.isLive) return;
      widget.controller.loadMessages(
        widget.conversation.id,
        forceRefresh: true,
      );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _isAppForeground = true;
      _startPollTimer();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _isAppForeground = false;
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _searchDebounce?.cancel();
    _searchController.dispose();
    _scrollController.removeListener(_onScroll);
    widget.controller.removeListener(_onControllerChanged);
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.stopTyping(widget.conversation.id);
    if (widget.controller.activeConversationId == widget.conversation.id) {
      widget.controller.setActiveConversation(null);
    }
    _showJumpToLatest.dispose();
    _inputFocus.dispose();
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------- scrolling

  bool get _isNearBottom {
    if (!_scrollController.hasClients) return true;
    // ListView is reversed: offset 0.0 is the newest message (bottom).
    return _scrollController.position.pixels <= 90;
  }

  String? _lastMessageId() {
    final messages = widget.controller.messagesFor(widget.conversation.id);
    return messages.isEmpty ? null : messages.last.id;
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final shouldShow = !_isNearBottom;
    if (shouldShow != _showJumpToLatest.value) {
      _showJumpToLatest.value = shouldShow;
    }

    // The list is reversed: reaching maxScrollExtent means the oldest message
    // is visible, so load the next page lazily.
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 160) {
      widget.controller.loadMoreMessages(widget.conversation.id);
    }
  }

  void _queueScrollToLatest({bool animate = true}) {
    if (animate) _pendingAnimateScroll = true;
    if (_scrollQueued) return;
    _scrollQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollQueued = false;
      final shouldAnimate = _pendingAnimateScroll;
      _pendingAnimateScroll = false;
      if (!mounted || !_scrollController.hasClients) return;
      final current = _scrollController.position.pixels;
      if (!shouldAnimate) {
        if (current.abs() >= 2) {
          _scrollController.jumpTo(0);
        }
        return;
      }
      if (current.abs() < 4) return;
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _onControllerChanged() {
    final messages = widget.controller.messagesFor(widget.conversation.id);
    final count = messages.length;
    final lastId = messages.isEmpty ? null : messages.last.id;
    if (count == _knownCount && lastId == _knownLastId) return;

    final grew = count > _knownCount;
    final firstBatch = _knownCount == 0;
    _knownCount = count;
    _knownLastId = lastId;

    if (!grew) return;

    final follow = _isNearBottom;
    if (follow) {
      _queueScrollToLatest(animate: !firstBatch);
    } else if (!_showJumpToLatest.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_showJumpToLatest.value) {
          _showJumpToLatest.value = true;
        }
      });
    }
  }

  void _jumpToLatest() {
    _showJumpToLatest.value = false;
    _queueScrollToLatest();
  }

  // --------------------------------------------------------------- sending

  Future<void> _send() async {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    _inputFocus.requestFocus();

    final editing = _editing;
    if (editing != null) {
      final ok = await widget.controller.editMessage(
        widget.conversation.id,
        editing.id,
        text,
      );
      if (!mounted) return;
      if (ok) {
        _textController.clear();
        setState(() => _editing = null);
      } else {
        _showError(widget.controller.lastSendError ?? 'Xabar tahrirlanmadi');
      }
      return;
    }

    final replyTo = _replyTo;
    _textController.clear();
    final sent = await widget.controller.sendMessage(
      widget.conversation.id,
      text,
      replyToId: replyTo?.id,
    );
    if (!mounted) return;
    if (sent) {
      setState(() => _replyTo = null);
      return;
    }

    // The bubble stays on screen as retryable; tell the user why it stalled.
    _showError(widget.controller.lastSendError ?? 'Xabar yuborilmadi');
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  void _startReply(DirectMessage message) {
    setState(() {
      _editing = null;
      _replyTo = message;
    });
    _inputFocus.requestFocus();
  }

  void _startEdit(DirectMessage message) {
    setState(() {
      _replyTo = null;
      _editing = message;
    });
    _textController.text = message.text;
    _textController.selection = TextSelection.collapsed(
      offset: _textController.text.length,
    );
    _inputFocus.requestFocus();
  }

  void _cancelComposerContext() {
    setState(() {
      _replyTo = null;
      if (_editing != null) {
        _editing = null;
        _textController.clear();
      }
    });
  }

  Future<void> _pickAttachment() async {
    if (_sendingMedia) return;

    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? AppColors.surfaceDarkElevated
          : AppColors.surfaceLight,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Rasm yuborish'),
              onTap: () => Navigator.pop(ctx, 'image'),
            ),
            ListTile(
              leading: const Icon(Icons.videocam_outlined),
              title: const Text('Video yuborish'),
              onTap: () => Navigator.pop(ctx, 'video'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (choice == null || !mounted) return;

    final picker = ImagePicker();
    XFile? file;
    try {
      file = choice == 'image'
          ? await picker.pickImage(
              source: ImageSource.gallery,
              imageQuality: 85,
              maxWidth: 1920,
            )
          : await picker.pickVideo(
              source: ImageSource.gallery,
              maxDuration: const Duration(minutes: 3),
            );
    } catch (e) {
      _showError('Fayl tanlanmadi: $e');
      return;
    }
    if (file == null || !mounted) return;

    setState(() => _sendingMedia = true);
    try {
      final uploader = UploadServiceImpl(
        apiClient: widget.controller.repository?.apiClient,
      );
      final result = choice == 'image'
          ? await uploader.uploadImage(file, folder: 'messages')
          : await uploader.uploadVideo(file, folder: 'messages');

      if (!mounted) return;
      final sent = await widget.controller.sendMessage(
        widget.conversation.id,
        '',
        messageType: choice == 'image' ? 'image' : 'video',
        mediaUrls: [result.url],
        replyToId: _replyTo?.id,
      );
      if (!mounted) return;
      if (sent) {
        setState(() => _replyTo = null);
      } else {
        _showError(widget.controller.lastSendError ?? 'Media yuborilmadi');
      }
    } on UploadException catch (e) {
      _showError(e.message);
    } catch (e) {
      _showError('Faylni yuklab bo‘lmadi: $e');
    } finally {
      if (mounted) setState(() => _sendingMedia = false);
    }
  }

  Future<void> _startCall(CallType type) async {
    final calls = widget.callsController;
    if (calls == null) return;
    final started = await calls.startCall(widget.conversation.id, type);
    if (!mounted) return;
    if (!started) {
      _showSnack(calls.error ?? 'Qo‘ng‘iroqni boshlab bo‘lmadi');
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CallScreen(controller: calls),
        fullscreenDialog: true,
      ),
    );
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final maxBubbleWidth = MediaQuery.sizeOf(context).width * 0.76;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        titleSpacing: 0,
        title: _searchMode
            ? _buildSearchField(isDark)
            : ListenableBuilder(
                listenable: _headerListenable,
                builder: (context, _) {
                  final conversation =
                      widget.controller.conversationById(
                        widget.conversation.id,
                      ) ??
                      widget.conversation;
                  return _buildHeader(conversation, isDark);
                },
              ),
        actions: [
          if (!_searchMode && widget.callsController != null) ...[
            IconButton(
              icon: const Icon(Icons.call_outlined, size: 20),
              tooltip: 'Audio qo‘ng‘iroq',
              onPressed: () => _startCall(CallType.audio),
            ),
            IconButton(
              icon: const Icon(Icons.videocam_outlined, size: 21),
              tooltip: 'Video qo‘ng‘iroq',
              onPressed: () => _startCall(CallType.video),
            ),
          ],
          if (_searchMode)
            IconButton(
              icon: const Icon(Icons.close_rounded, size: 20),
              tooltip: 'Qidiruvni yopish',
              onPressed: _closeSearch,
            )
          else
            IconButton(
              icon: const Icon(Icons.search_rounded, size: 20),
              tooltip: 'Suhbatda qidirish',
              onPressed: () => setState(() => _searchMode = true),
            ),
          if (!_searchMode)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded, size: 20),
              tooltip: 'Boshqa amallar',
              onSelected: (value) {
                if (value == 'report_user') {
                  final conversation =
                      widget.controller.conversationById(
                        widget.conversation.id,
                      ) ??
                      widget.conversation;
                  ReportBottomSheet.show(
                    context,
                    targetId: conversation.peer.id,
                    targetType: 'user',
                    authorName: conversation.peer.name,
                    snippet: conversation.peer.formattedHandle,
                    apiClient: widget.controller.repository?.apiClient,
                  );
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem<String>(
                  value: 'report_user',
                  child: Row(
                    children: [
                      Icon(
                        Icons.flag_outlined,
                        size: 18,
                        color: AppColors.danger,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Foydalanuvchi ustidan shikoyat',
                        style: TextStyle(color: AppColors.danger, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          Divider(
            color: isDark ? AppColors.borderDark : AppColors.borderLight,
            height: 1,
          ),
          if (!_searchMode) _buildPinnedBanner(isDark),
          Expanded(
            child: _searchMode
                ? _buildSearchResults(isDark)
                : RepaintBoundary(
                    child: ListenableBuilder(
                      listenable: _messagesListenable,
                      builder: (context, _) {
                        final messages = widget.controller.messagesFor(
                          widget.conversation.id,
                        );
                        if (messages.isEmpty) {
                          return _EmptyChat(
                            peerName: widget.conversation.peer.name,
                            isDark: isDark,
                          );
                        }

                        final items = _itemsFor(messages);
                        final hasMore = widget.controller.hasMoreMessages(
                          widget.conversation.id,
                        );
                        return Stack(
                          children: [
                            ListView.builder(
                              controller: _scrollController,
                              reverse: true,
                              padding: const EdgeInsets.fromLTRB(
                                14,
                                10,
                                14,
                                16,
                              ),
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              physics: const BouncingScrollPhysics(
                                parent: AlwaysScrollableScrollPhysics(),
                              ),
                              addAutomaticKeepAlives: false,
                              itemCount: items.length + (hasMore ? 1 : 0),
                              itemBuilder: (context, index) {
                                if (index == items.length) {
                                  return const _HistoryLoader();
                                }
                                final item = items[items.length - 1 - index];
                                return switch (item) {
                                  _DayItem(:final day) => _DaySeparator(
                                    day: day,
                                    isDark: isDark,
                                  ),
                                  _MessageItem() => KeyedSubtree(
                                    key: ValueKey('msg_${item.message.id}'),
                                    child: _buildBubble(
                                      item,
                                      widget.controller.isMine(item.message),
                                      isDark,
                                      maxWidth: maxBubbleWidth,
                                    ),
                                  ),
                                };
                              },
                            ),
                            Positioned(
                              right: 12,
                              bottom: 14,
                              child: _buildJumpToLatest(isDark),
                            ),
                          ],
                        );
                      },
                    ),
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

  Widget _buildHeader(Conversation conversation, bool isDark) {
    final typing = widget.controller.isPeerTyping(conversation.id);
    final subtitleColor = typing
        ? AppColors.primary
        : (conversation.isOnline
              ? AppColors.success
              : (isDark
                    ? AppColors.textMutedDark
                    : AppColors.textSecondaryLight));

    return Row(
      children: [
        AppAvatar(
          name: conversation.peer.name,
          imageUrl: conversation.peer.avatarUrl,
          size: 38,
          isOnline: conversation.isOnline,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      conversation.peer.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: isDark
                            ? AppColors.textPrimaryDark
                            : AppColors.textPrimaryLight,
                      ),
                    ),
                  ),
                  if (conversation.peer.verified) ...[
                    const SizedBox(width: 4),
                    const VerifiedBadge(size: 14),
                  ],
                ],
              ),
              const SizedBox(height: 1),
              if (typing)
                _TypingLabel(color: AppColors.accent(isDark))
              else
                Text(
                  _presenceLabel(conversation),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: subtitleColor),
                ),
            ],
          ),
        ),
        const SizedBox(width: 12),
      ],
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
      child: Material(
        color: isDark ? AppColors.surfaceDarkSubtle : AppColors.surfaceLight,
        elevation: 3,
        shadowColor: Colors.black.withAlpha(isDark ? 90 : 30),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _jumpToLatest,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(
              Icons.arrow_downward_rounded,
              size: 19,
              color: AppColors.accent(isDark),
            ),
          ),
        ),
      ),
    );
  }

  String _presenceLabel(Conversation conversation) {
    if (conversation.isOnline) return 'Onlayn';
    final lastSeen = conversation.lastSeenAt;
    if (lastSeen == null) return conversation.peer.formattedHandle;
    return 'Oxirgi marta ${DateFormatter.formatRelative(lastSeen)}';
  }

  Widget _buildComposerContext(bool isDark, {required bool editing}) {
    final message = editing ? _editing : _replyTo;
    if (message == null) return const SizedBox.shrink();

    final isMine = widget.controller.isMine(message);
    final label = editing
        ? 'Xabarni tahrirlash'
        : (isMine ? 'O‘zingizga javob' : widget.conversation.peer.name);

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
      decoration: BoxDecoration(
        color: AppColors.inputSurface(isDark),
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border(
          left: BorderSide(color: AppColors.accent(isDark), width: 3),
        ),
      ),
      child: Row(
        children: [
          Icon(
            editing ? Icons.edit_outlined : Icons.reply_rounded,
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
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.accent(isDark),
                  ),
                ),
                Text(
                  message.previewText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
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
            icon: const Icon(Icons.close_rounded, size: 16),
          ),
        ],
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
          if (_editing != null) _buildComposerContext(isDark, editing: true),
          if (_replyTo != null) _buildComposerContext(isDark, editing: false),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                onPressed: _sendingMedia ? null : _pickAttachment,
                tooltip: 'Rasm yoki video',
                style: IconButton.styleFrom(
                  backgroundColor: fieldFill,
                  shape: const CircleBorder(),
                  padding: const EdgeInsets.all(9),
                  minimumSize: const Size(40, 40),
                ),
                icon: _sendingMedia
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
              const SizedBox(width: 6),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: fieldFill,
                    borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                  ),
                  child: TextField(
                    controller: _textController,
                    focusNode: _inputFocus,
                    maxLines: 4,
                    minLines: 1,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: isDark
                          ? AppColors.textPrimaryDark
                          : AppColors.textPrimaryLight,
                    ),
                    decoration: const InputDecoration(
                      hintText: 'Xabar yozing...',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(vertical: 11),
                    ),
                    textInputAction: TextInputAction.send,
                    onChanged: (value) {
                      if (value.trim().isNotEmpty) {
                        widget.controller.notifyTyping(widget.conversation.id);
                      }
                    },
                    onSubmitted: (_) => _send(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _textController,
                builder: (context, value, _) {
                  final hasText = value.text.trim().isNotEmpty;
                  final activeBg = isDark
                      ? AppColors.primary
                      : AppColors.slateAccent;
                  final disabledBg = AppColors.inputSurface(isDark);
                  return AnimatedScale(
                    scale: hasText ? 1 : 0.92,
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOut,
                    child: IconButton(
                      onPressed: hasText ? _send : null,
                      style: IconButton.styleFrom(
                        backgroundColor: hasText ? activeBg : disabledBg,
                        disabledBackgroundColor: disabledBg,
                        foregroundColor: Colors.white,
                        disabledForegroundColor: isDark
                            ? AppColors.textMutedDark
                            : AppColors.textMutedLight,
                        shape: const CircleBorder(),
                        padding: const EdgeInsets.all(10),
                        minimumSize: const Size(44, 44),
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

  // ------------------------------------------------------------------ search

  Widget _buildSearchField(bool isDark) {
    return TextField(
      controller: _searchController,
      autofocus: true,
      onChanged: _onSearchChanged,
      textInputAction: TextInputAction.search,
      style: TextStyle(
        fontSize: 14,
        color: isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight,
      ),
      decoration: InputDecoration(
        hintText: 'Suhbatda qidirish...',
        border: InputBorder.none,
        hintStyle: TextStyle(
          fontSize: 14,
          color: isDark ? AppColors.textMutedDark : AppColors.textMutedLight,
        ),
      ),
    );
  }

  void _closeSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() {
      _searchMode = false;
      _searching = false;
      _searchResults = const [];
    });
  }

  void _onSearchChanged(String raw) {
    _searchDebounce?.cancel();
    final query = raw.trim();
    if (query.length < 2) {
      setState(() {
        _searching = false;
        _searchResults = const [];
      });
      return;
    }

    setState(() => _searching = true);
    _searchDebounce = Timer(const Duration(milliseconds: 320), () async {
      final results = await widget.controller.searchMessages(
        widget.conversation.id,
        query,
      );
      if (!mounted || !_searchMode) return;
      setState(() {
        _searchResults = results;
        _searching = false;
      });
    });
  }

  Widget _buildSearchResults(bool isDark) {
    if (_searching) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_searchResults.isEmpty) {
      return Center(
        child: Text(
          _searchController.text.trim().length < 2
              ? 'Kamida 2 ta belgi kiriting'
              : 'Hech narsa topilmadi',
          style: TextStyle(
            fontSize: 12.5,
            color: isDark ? AppColors.textMutedDark : AppColors.textMutedLight,
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 8),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: _searchResults.length,
      separatorBuilder: (_, _) => Divider(
        height: 1,
        color: isDark ? AppColors.borderDark : AppColors.borderLight,
      ),
      itemBuilder: (context, index) {
        final message = _searchResults[index];
        final mine = widget.controller.isMine(message);
        return ListTile(
          dense: true,
          onTap: () => _openMessageActions(message),
          leading: Icon(
            Icons.chat_bubble_outline_rounded,
            size: 18,
            color: AppColors.accent(isDark),
          ),
          title: Text(
            message.previewText,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              color: isDark
                  ? AppColors.textPrimaryDark
                  : AppColors.textPrimaryLight,
            ),
          ),
          subtitle: Text(
            '${mine ? 'Siz' : widget.conversation.peer.name} · ${DateFormatter.formatRelative(message.createdAt)}',
            style: TextStyle(
              fontSize: 11,
              color: isDark
                  ? AppColors.textMutedDark
                  : AppColors.textMutedLight,
            ),
          ),
        );
      },
    );
  }

  // -------------------------------------------------------------------- pin

  Widget _buildPinnedBanner(bool isDark) {
    final pinned = widget.controller.pinnedMessageFor(widget.conversation.id);
    if (pinned == null) return const SizedBox.shrink();

    return Material(
      color: AppColors.inputSurface(isDark),
      child: InkWell(
        onTap: () => _openMessageActions(pinned),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
          child: Row(
            children: [
              Icon(
                Icons.push_pin_rounded,
                size: 15,
                color: AppColors.accent(isDark),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Qadalgan xabar',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: AppColors.accent(isDark),
                      ),
                    ),
                    Text(
                      pinned.previewText,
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
                visualDensity: VisualDensity.compact,
                tooltip: 'Qadashdan olish',
                onPressed: () => widget.controller.pinMessage(
                  widget.conversation.id,
                  pinned,
                  pinned: false,
                ),
                icon: const Icon(Icons.close_rounded, size: 16),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ----------------------------------------------------------------- actions

  Future<void> _openMessageActions(DirectMessage message) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMine = widget.controller.isMine(message);
    final hasText = message.text.trim().isNotEmpty;

    final result = await showModalBottomSheet<_MessageAction>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => SafeArea(
        child: Container(
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 6),
          decoration: BoxDecoration(
            color: isDark
                ? AppColors.surfaceDarkElevated
                : AppColors.surfaceLight,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: isDark ? AppColors.borderDark : AppColors.borderLight,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  for (final emoji in const [
                    '👍',
                    '❤️',
                    '😂',
                    '😮',
                    '😢',
                    '🔥',
                  ])
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => Navigator.pop(
                          sheetContext,
                          _MessageAction(emoji: emoji),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            emoji,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 22),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Divider(
                height: 1,
                color: isDark ? AppColors.borderDark : AppColors.borderLight,
              ),
              _actionTile(
                sheetContext,
                Icons.reply_rounded,
                'Javob berish',
                () => Navigator.pop(
                  sheetContext,
                  const _MessageAction(action: 'reply'),
                ),
              ),
              if (hasText)
                _actionTile(
                  sheetContext,
                  Icons.copy_rounded,
                  'Nusxa olish',
                  () => Navigator.pop(
                    sheetContext,
                    const _MessageAction(action: 'copy'),
                  ),
                ),
              if (isMine && hasText)
                _actionTile(
                  sheetContext,
                  Icons.edit_outlined,
                  'Tahrirlash',
                  () => Navigator.pop(
                    sheetContext,
                    const _MessageAction(action: 'edit'),
                  ),
                ),
              _actionTile(
                sheetContext,
                Icons.forward_rounded,
                'Yo‘naltirish',
                () => Navigator.pop(
                  sheetContext,
                  const _MessageAction(action: 'forward'),
                ),
              ),
              _actionTile(
                sheetContext,
                message.isPinned
                    ? Icons.push_pin_outlined
                    : Icons.push_pin_rounded,
                message.isPinned ? 'Qadashdan olish' : 'Qadash',
                () => Navigator.pop(
                  sheetContext,
                  _MessageAction(action: message.isPinned ? 'unpin' : 'pin'),
                ),
              ),
              if (isMine)
                _actionTile(
                  sheetContext,
                  Icons.delete_outline_rounded,
                  'O‘chirish',
                  () => Navigator.pop(
                    sheetContext,
                    const _MessageAction(action: 'delete'),
                  ),
                  danger: true,
                ),
              if (!isMine)
                _actionTile(
                  sheetContext,
                  Icons.flag_outlined,
                  'Shikoyat qilish',
                  () => Navigator.pop(
                    sheetContext,
                    const _MessageAction(action: 'report'),
                  ),
                  danger: true,
                ),
            ],
          ),
        ),
      ),
    );

    if (result == null || !mounted) return;

    if (result.emoji != null) {
      await widget.controller.toggleReaction(
        widget.conversation.id,
        message.id,
        result.emoji!,
      );
      return;
    }

    switch (result.action) {
      case 'reply':
        _startReply(message);
        break;
      case 'copy':
        await Clipboard.setData(ClipboardData(text: message.text));
        _showSnack('Nusxa olindi');
        break;
      case 'edit':
        _startEdit(message);
        break;
      case 'forward':
        await _pickForwardTarget(message);
        break;
      case 'pin':
      case 'unpin':
        final ok = await widget.controller.pinMessage(
          widget.conversation.id,
          message,
          pinned: result.action == 'pin',
        );
        if (!ok) {
          _showSnack(widget.controller.lastSendError ?? 'Qadab bo‘lmadi');
        }
        break;
      case 'delete':
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Xabarni o‘chirish?'),
            content: const Text('Bu amalni ortga qaytarib bo‘lmaydi.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Bekor qilish'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                child: const Text('O‘chirish'),
              ),
            ],
          ),
        );
        if (confirmed == true) {
          final ok = await widget.controller.deleteMessage(
            widget.conversation.id,
            message.id,
          );
          if (!ok) {
            _showSnack(widget.controller.lastSendError ?? 'O‘chirib bo‘lmadi');
          }
        }
        break;
      case 'report':
        ReportBottomSheet.show(
          context,
          targetId: message.id,
          targetType: 'message',
          authorName: widget.conversation.peer.name,
          snippet: message.previewText,
          apiClient: widget.controller.repository?.apiClient,
        );
        break;
    }
  }

  Widget _actionTile(
    BuildContext sheetContext,
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool danger = false,
  }) {
    final color = danger ? AppColors.danger : null;
    return ListTile(
      dense: true,
      onTap: onTap,
      leading: Icon(icon, size: 19, color: color),
      title: Text(label, style: TextStyle(fontSize: 13.5, color: color)),
    );
  }

  Future<void> _pickForwardTarget(DirectMessage message) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final targets = widget.controller.conversations
        .where((c) => c.id != widget.conversation.id)
        .toList();

    if (targets.isEmpty) {
      _showSnack('Yo‘naltirish uchun boshqa suhbat yo‘q');
      return;
    }

    final target = await showModalBottomSheet<Conversation>(
      context: context,
      backgroundColor: isDark
          ? AppColors.surfaceDarkElevated
          : AppColors.surfaceLight,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Qayerga yo‘naltirish?',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? AppColors.textPrimaryDark
                        : AppColors.textPrimaryLight,
                  ),
                ),
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: targets.length,
                itemBuilder: (_, index) {
                  final conv = targets[index];
                  return ListTile(
                    leading: AppAvatar(
                      name: conv.peer.name,
                      imageUrl: conv.peer.avatarUrl,
                      size: 36,
                    ),
                    title: Text(
                      conv.peer.name,
                      style: const TextStyle(fontSize: 13.5),
                    ),
                    subtitle: Text(
                      conv.peer.formattedHandle,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onTap: () => Navigator.pop(ctx, conv),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (target == null || !mounted) return;
    final count = await widget.controller.forwardMessage(
      widget.conversation.id,
      message.id,
      [target.id],
    );
    if (!mounted) return;
    _showSnack(
      count > 0
          ? '${target.peer.name}ga yo‘naltirildi'
          : (widget.controller.lastSendError ?? 'Yo‘naltirib bo‘lmadi'),
    );
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _openMediaUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened) _showSnack('Havolani ochib bo‘lmadi');
  }

  // ------------------------------------------------------------- media/reply

  Widget _buildReplyQuote(MessageReply reply, bool isMe, bool isDark) {
    final accent = isMe ? Colors.white : AppColors.accent(isDark);
    final fill = isMe
        ? Colors.black.withAlpha(28)
        : AppColors.inputSurface(isDark);
    final name = reply.senderId == widget.conversation.peer.id
        ? widget.conversation.peer.name
        : 'Siz';

    return GestureDetector(
      onTap: () {},
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(9),
          border: Border(left: BorderSide(color: accent, width: 3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
            Text(
              reply.preview,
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
    );
  }

  Widget _buildImageContent(DirectMessage msg, bool isDark) {
    final url = msg.mediaUrls.first;
    return GestureDetector(
      onTap: () => _openMediaUrl(url),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Image.network(
          url,
          width: 230,
          height: 180,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Container(
            width: 230,
            height: 180,
            color: AppColors.inputSurface(isDark),
            alignment: Alignment.center,
            child: const Icon(Icons.broken_image_outlined, size: 28),
          ),
        ),
      ),
    );
  }

  Widget _buildVideoContent(DirectMessage msg, bool isMe, bool isDark) {
    return GestureDetector(
      onTap: () => _openMediaUrl(msg.mediaUrls.first),
      child: Container(
        width: 230,
        height: 140,
        decoration: BoxDecoration(
          color: Colors.black.withAlpha(60),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Center(
          child: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: Colors.black.withAlpha(90),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.play_arrow_rounded,
              color: Colors.white,
              size: 26,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAudioContent(DirectMessage msg, bool isMe, bool isDark) {
    final color = isMe
        ? Colors.white
        : (isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight);
    return GestureDetector(
      onTap: () => _openMediaUrl(msg.mediaUrls.first),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.play_circle_fill_rounded, size: 30, color: color),
          const SizedBox(width: 8),
          Text('Ovozli xabar', style: TextStyle(fontSize: 13, color: color)),
        ],
      ),
    );
  }

  Widget _buildReactionChip(
    DirectMessage msg,
    MessageReaction reaction,
    bool isDark,
  ) {
    final mine = reaction.mine;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => widget.controller.toggleReaction(
        widget.conversation.id,
        msg.id,
        reaction.emoji,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: mine
              ? AppColors.accent(isDark).withAlpha(36)
              : AppColors.inputSurface(isDark),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: mine
                ? AppColors.accent(isDark).withAlpha(120)
                : (isDark ? AppColors.borderDark : AppColors.borderLight),
          ),
        ),
        child: Text(
          '${reaction.emoji} ${reaction.count}',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: mine ? FontWeight.w700 : FontWeight.w500,
            color: isDark
                ? AppColors.textPrimaryDark
                : AppColors.textPrimaryLight,
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- bubbles

  List<_ChatItem> _itemsFor(List<DirectMessage> messages) {
    final lastId = messages.isEmpty ? null : messages.last.id;
    if (identical(_cachedSourceMessages, messages) &&
        _cachedMessageCount == messages.length &&
        _cachedLastMessageId == lastId) {
      return _cachedChatItems;
    }

    final items = <_ChatItem>[];
    DateTime? previousDay;

    for (var i = 0; i < messages.length; i++) {
      final message = messages[i];
      final day = DateTime(
        message.createdAt.year,
        message.createdAt.month,
        message.createdAt.day,
      );
      if (previousDay == null || day != previousDay) {
        items.add(_DayItem(day));
        previousDay = day;
      }
      items.add(
        _MessageItem(
          message,
          isFirstInRun: !_sameRun(messages, i - 1, i),
          isLastInRun: !_sameRun(messages, i, i + 1),
        ),
      );
    }
    _cachedSourceMessages = messages;
    _cachedMessageCount = messages.length;
    _cachedLastMessageId = lastId;
    _cachedChatItems = items;
    return items;
  }

  /// Two messages belong to the same visual run when the same author sent them
  /// within a few minutes on the same day.
  bool _sameRun(List<DirectMessage> messages, int a, int b) {
    if (a < 0 || b >= messages.length) return false;
    final first = messages[a];
    final second = messages[b];
    if (first.senderId != second.senderId) return false;
    if (!_sameDay(first.createdAt, second.createdAt)) return false;
    return second.createdAt.difference(first.createdAt).inMinutes < 5;
  }

  Widget _buildBubble(
    _MessageItem item,
    bool isMe,
    bool isDark, {
    required double maxWidth,
  }) {
    final msg = item.message;
    final sentBg = msg.isFailed
        ? AppColors.dangerSurface
        : (isDark ? AppColors.primary : AppColors.primaryActive);
    final bg = isMe ? sentBg : AppColors.cardSurface(isDark);
    final textColor = isMe
        ? Colors.white
        : (isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight);
    final metaColor = isMe
        ? Colors.white.withAlpha(190)
        : (isDark ? AppColors.textMutedDark : AppColors.textMutedLight);

    final showMeta = item.isLastInRun || msg.isFailed;
    final radius = Radius.circular(item.isLastInRun ? 6 : 18);

    return Padding(
      padding: EdgeInsets.only(top: item.isFirstInRun ? 10 : 3),
      child: Align(
        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
        child: GestureDetector(
          onTap: msg.isFailed
              ? () => widget.controller.retryMessage(
                  widget.conversation.id,
                  msg.id,
                )
              : null,
          onDoubleTap: (msg.isPending || msg.isFailed)
              ? null
              : () => widget.controller.toggleReaction(
                  widget.conversation.id,
                  msg.id,
                  '❤️',
                ),
          onLongPress: (msg.isPending || msg.isFailed)
              ? null
              : () => _openMessageActions(msg),
          child: Column(
            crossAxisAlignment: isMe
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              Container(
                constraints: BoxConstraints(maxWidth: maxWidth),
                padding: EdgeInsets.symmetric(
                  horizontal: msg.isImage || msg.isVideo ? 4 : 14,
                  vertical: msg.isImage || msg.isVideo ? 4 : 10,
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(18),
                    topRight: const Radius.circular(18),
                    bottomLeft: isMe ? const Radius.circular(18) : radius,
                    bottomRight: isMe ? radius : const Radius.circular(18),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (msg.replyTo != null)
                      _buildReplyQuote(msg.replyTo!, isMe, isDark),
                    if (msg.isImage) _buildImageContent(msg, isDark),
                    if (msg.isVideo) _buildVideoContent(msg, isMe, isDark),
                    if (msg.isAudio) _buildAudioContent(msg, isMe, isDark),
                    if (msg.text.trim().isNotEmpty)
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          msg.isImage || msg.isVideo ? 10 : 0,
                          msg.isImage || msg.isVideo ? 6 : 0,
                          msg.isImage || msg.isVideo ? 10 : 0,
                          0,
                        ),
                        child: Text(
                          msg.text,
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.4,
                            color: textColor,
                          ),
                        ),
                      ),
                    if (msg.isEdited)
                      Padding(
                        padding: const EdgeInsets.only(top: 2, right: 2),
                        child: Text(
                          'tahrirlangan',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontStyle: FontStyle.italic,
                            color: metaColor,
                          ),
                        ),
                      ),
                    if (showMeta) ...[
                      const SizedBox(height: 3),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isMe && msg.isFailed) ...[
                            const Icon(
                              Icons.error_outline_rounded,
                              size: 12,
                              color: AppColors.onPrimary,
                            ),
                            const SizedBox(width: 3),
                            const Text(
                              'Qayta yuborish',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: AppColors.onPrimary,
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (msg.isPinned) ...[
                            Icon(
                              Icons.push_pin_rounded,
                              size: 11,
                              color: metaColor,
                            ),
                            const SizedBox(width: 3),
                          ],
                          Text(
                            DateFormatter.formatRelative(msg.createdAt),
                            style: TextStyle(fontSize: 10, color: metaColor),
                          ),
                          if (isMe && !msg.isFailed) ...[
                            const SizedBox(width: 4),
                            Icon(
                              msg.isPending
                                  ? Icons.schedule_rounded
                                  : (msg.isRead
                                        ? Icons.done_all_rounded
                                        : Icons.check_rounded),
                              size: 13,
                              color: metaColor,
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (msg.hasReactions)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: msg.reactions
                        .map(
                          (reaction) =>
                              _buildReactionChip(msg, reaction, isDark),
                        )
                        .toList(),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageAction {
  final String? emoji;
  final String? action;

  const _MessageAction({this.emoji, this.action});
}

class _HistoryLoader extends StatelessWidget {
  const _HistoryLoader();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 14),
      child: Center(
        child: SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }
}

// -------------------------------------------------------------------- items

sealed class _ChatItem {
  const _ChatItem();
}

class _DayItem extends _ChatItem {
  final DateTime day;
  const _DayItem(this.day);
}

class _MessageItem extends _ChatItem {
  final DirectMessage message;
  final bool isFirstInRun;
  final bool isLastInRun;

  const _MessageItem(
    this.message, {
    required this.isFirstInRun,
    required this.isLastInRun,
  });
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _formatDayLabel(DateTime day) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final difference = today.difference(day).inDays;
  if (difference == 0) return 'Bugun';
  if (difference == 1) return 'Kecha';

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

// ------------------------------------------------------------------ widgets

class _DaySeparator extends StatelessWidget {
  final DateTime day;
  final bool isDark;

  const _DaySeparator({required this.day, required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: AppColors.cardSurface(isDark),
            borderRadius: BorderRadius.circular(AppTheme.radiusFull),
          ),
          child: Text(
            _formatDayLabel(day),
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: isDark
                  ? AppColors.textMutedDark
                  : AppColors.textMutedLight,
            ),
          ),
        ),
      ),
    );
  }
}

class _TypingLabel extends StatefulWidget {
  final Color color;

  const _TypingLabel({required this.color});

  @override
  State<_TypingLabel> createState() => _TypingLabelState();
}

class _TypingLabelState extends State<_TypingLabel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );
  bool _animationsDisabled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disabled = MediaQuery.disableAnimationsOf(context);
    if (disabled && _animationsDisabled) return;
    _animationsDisabled = disabled;
    if (disabled) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _animationsDisabled ? 'yozmoqda...' : 'yozmoqda',
          style: TextStyle(fontSize: 11, color: widget.color),
        ),
        if (!_animationsDisabled) ...[
          const SizedBox(width: 3),
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(3, (index) {
                    final t = (_controller.value + index * 0.18) % 1.0;
                    final alpha = (0.35 + 0.65 * (1 - (2 * t - 1).abs())) * 255;
                    return Container(
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      width: 3.2,
                      height: 3.2,
                      decoration: BoxDecoration(
                        color: widget.color.withAlpha(alpha.round()),
                        shape: BoxShape.circle,
                      ),
                    );
                  }),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

class _EmptyChat extends StatelessWidget {
  final String peerName;
  final bool isDark;

  const _EmptyChat({required this.peerName, required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppColors.inputSurface(isDark),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.waving_hand_rounded,
                size: 26,
                color: isDark
                    ? AppColors.textMutedDark
                    : AppColors.textMutedLight,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              '$peerName bilan suhbatni boshlang',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: isDark
                    ? AppColors.textPrimaryDark
                    : AppColors.textPrimaryLight,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Birinchi xabaringizni yozing — u darhol yetib boradi.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: isDark
                    ? AppColors.textMutedDark
                    : AppColors.textMutedLight,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
