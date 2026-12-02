import 'dart:async';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/upload_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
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
import '../../calls/data/calls_controller.dart';
import '../../calls/models/call_session.dart';
import '../../calls/presentation/call_screen.dart';
import '../../settings/data/settings_repository.dart';
import '../../settings/presentation/chat_settings_screen.dart';
import '../data/messages_controller.dart';
import '../models/conversation.dart';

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
  static const List<String> _quickReactionEmojis = [
    '👍',
    '❤️',
    '🔥',
    '😂',
    '😮',
    '😢',
  ];

  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _inputFocus = FocusNode();

  Timer? _pollTimer;
  Timer? _highlightTimer;
  final ValueNotifier<bool> _showJumpToLatest = ValueNotifier<bool>(false);
  final ValueNotifier<String?> _highlightIdNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<DirectMessage?> _replyToNotifier =
      ValueNotifier<DirectMessage?>(null);
  final ValueNotifier<DirectMessage?> _editingNotifier =
      ValueNotifier<DirectMessage?>(null);
  final ValueNotifier<bool> _sendingMediaNotifier = ValueNotifier<bool>(false);

  late final Listenable _headerListenable =
      widget.controller.headerListenableFor(widget.conversation.id);
  late final Listenable _messagesListenable =
      widget.controller.messagesListenableFor(widget.conversation.id);

  bool _scrollQueued = false;
  bool _pendingAnimateScroll = false;
  bool _isAppForeground = true;

  List<DirectMessage>? _cachedSourceMessages;
  int _cachedMessageCount = -1;
  String? _cachedLastMessageId;
  List<_ChatItem> _cachedChatItems = const [];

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
    _messagesListenable.addListener(_onMessagesChanged);

    widget.controller.setActiveConversation(widget.conversation.id);
    widget.controller.loadMessages(widget.conversation.id);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.controller.markConversationRead(widget.conversation.id);
      _knownCount =
          widget.controller.messagesFor(widget.conversation.id).length;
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
    _highlightTimer?.cancel();
    _searchDebounce?.cancel();
    _searchController.dispose();
    _scrollController.removeListener(_onScroll);
    _messagesListenable.removeListener(_onMessagesChanged);
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.stopTyping(widget.conversation.id);
    if (widget.controller.activeConversationId == widget.conversation.id) {
      widget.controller.setActiveConversation(null);
    }
    _showJumpToLatest.dispose();
    _highlightIdNotifier.dispose();
    _replyToNotifier.dispose();
    _editingNotifier.dispose();
    _sendingMediaNotifier.dispose();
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
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _scrollToMessage(String messageId) {
    final messages = widget.controller.messagesFor(widget.conversation.id);
    final idx = messages.indexWhere((m) => m.id == messageId);
    if (idx < 0) {
      _showError('Xabar hozircha yuklangan ro‘yxatda topilmadi');
      return;
    }
    if (_scrollController.hasClients && messages.length > 1) {
      final revIdx = messages.length - 1 - idx;
      final maxExtent = _scrollController.position.maxScrollExtent;
      final target = (maxExtent * (revIdx / (messages.length - 1))).clamp(
        0.0,
        maxExtent,
      );
      if (MediaQuery.disableAnimationsOf(context)) {
        _scrollController.jumpTo(target);
      } else {
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        );
      }
    }
    _highlightIdNotifier.value = messageId;
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted && _highlightIdNotifier.value == messageId) {
        _highlightIdNotifier.value = null;
      }
    });
  }

  void _onMessagesChanged() {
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

    final editing = _editingNotifier.value;
    if (editing != null) {
      _editingNotifier.value = null;
      _textController.clear();
      final ok = await widget.controller.editMessage(
        widget.conversation.id,
        editing.id,
        text,
      );
      if (!mounted) return;
      if (!ok) {
        _showError(widget.controller.lastSendError ?? 'Xabar tahrirlanmadi');
      }
      return;
    }

    final replyTo = _replyToNotifier.value;
    _replyToNotifier.value = null;
    _textController.clear();
    final sent = await widget.controller.sendMessage(
      widget.conversation.id,
      text,
      replyToId: replyTo?.id,
    );
    if (!mounted) return;
    if (!sent) {
      // The bubble stays on screen as retryable; tell the user why it stalled.
      _showError(widget.controller.lastSendError ?? 'Xabar yuborilmadi');
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  void _startReply(DirectMessage message) {
    _editingNotifier.value = null;
    _replyToNotifier.value = message;
    _inputFocus.requestFocus();
  }

  void _startEdit(DirectMessage message) {
    _replyToNotifier.value = null;
    _editingNotifier.value = message;
    _textController.text = message.text;
    _textController.selection = TextSelection.collapsed(
      offset: _textController.text.length,
    );
    _inputFocus.requestFocus();
  }

  void _cancelComposerContext() {
    _replyToNotifier.value = null;
    if (_editingNotifier.value != null) {
      _editingNotifier.value = null;
      _textController.clear();
    }
  }

  Future<void> _pickAttachmentWithChoice(String choice) async {
    if (_sendingMediaNotifier.value) return;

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

    _sendingMediaNotifier.value = true;
    try {
      final uploader = UploadServiceImpl(
        apiClient: widget.controller.repository?.apiClient,
      );
      final result = choice == 'image'
          ? await uploader.uploadImage(file, folder: 'messages')
          : await uploader.uploadVideo(file, folder: 'messages');

      if (!mounted) return;
      final replyTo = _replyToNotifier.value;
      _replyToNotifier.value = null;
      final sent = await widget.controller.sendMessage(
        widget.conversation.id,
        '',
        messageType: choice == 'image' ? 'image' : 'video',
        mediaUrls: [result.url],
        replyToId: replyTo?.id,
      );
      if (!mounted) return;
      if (!sent) {
        _showError(widget.controller.lastSendError ?? 'Media yuborilmadi');
      }
    } on UploadException catch (e) {
      _showError(e.message);
    } catch (e) {
      _showError('Faylni yuklab bo‘lmadi: $e');
    } finally {
      if (mounted) _sendingMediaNotifier.value = false;
    }
  }

  Future<void> _startCall(CallType type) async {
    if (!ApiConstants.callsEnabled) return;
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

  void _reportConversationPeer() {
    final conversation =
        widget.controller.conversationById(widget.conversation.id) ??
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

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final maxBubbleWidth = MediaQuery.sizeOf(context).width * 0.76;
    final pillBg = AppColors.inputSurface(isDark);
    final iconColor = isDark
        ? AppColors.textPrimaryDark
        : AppColors.textPrimaryLight;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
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
          if (_searchMode) ...[
            _AppBarPillIcon(
              icon: Icons.close_rounded,
              tooltip: 'Qidiruvni yopish',
              backgroundColor: pillBg,
              iconColor: iconColor,
              onTap: _closeSearch,
            ),
            const SizedBox(width: 12),
          ] else ...[
            if (ApiConstants.callsEnabled && widget.callsController != null) ...[
              _AppBarPillIcon(
                icon: Icons.call_outlined,
                tooltip: 'Audio qo‘ng‘iroq',
                backgroundColor: pillBg,
                iconColor: iconColor,
                onTap: () => _startCall(CallType.audio),
              ),
              const SizedBox(width: 8),
            ] else ...[
              _AppBarPillIcon(
                icon: Icons.search_rounded,
                tooltip: 'Suhbatda qidirish',
                backgroundColor: pillBg,
                iconColor: iconColor,
                onTap: () => setState(() => _searchMode = true),
              ),
              const SizedBox(width: 8),
            ],
            LiquidGlassDropdown<String>(
              optionsBuilder: () => [
                const LiquidGlassMenuOption(
                  value: 'search',
                  label: 'Suhbatda qidirish',
                  icon: Icons.search_rounded,
                ),
                if (ApiConstants.callsEnabled &&
                    widget.callsController != null) ...[
                  const LiquidGlassMenuOption(
                    value: 'audio_call',
                    label: 'Audio qo‘ng‘iroq',
                    icon: Icons.call_outlined,
                  ),
                  const LiquidGlassMenuOption(
                    value: 'video_call',
                    label: 'Video qo‘ng‘iroq',
                    icon: Icons.videocam_outlined,
                  ),
                ],
                const LiquidGlassMenuOption(
                  value: 'chat_settings',
                  label: 'Chat sozlamalari',
                  icon: Icons.tune_rounded,
                ),
                const LiquidGlassMenuOption(
                  value: 'report_user',
                  label: 'Shikoyat qilish',
                  icon: Icons.flag_outlined,
                  color: AppColors.danger,
                ),
              ],
              onSelected: (value) {
                switch (value) {
                  case 'search':
                    setState(() => _searchMode = true);
                    break;
                  case 'audio_call':
                    _startCall(CallType.audio);
                    break;
                  case 'video_call':
                    _startCall(CallType.video);
                    break;
                  case 'chat_settings':
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ChatSettingsScreen(
                          apiClient: widget.controller.repository?.apiClient,
                        ),
                      ),
                    );
                    break;
                  case 'report_user':
                    _reportConversationPeer();
                    break;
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
        ],
      ),
      body: Column(
        children: [
          Divider(
            color: AppColors.hairline(isDark),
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
                                  _MessageItem() => RepaintBoundary(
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
        ? AppColors.accent(isDark)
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
                  style: TextStyle(fontSize: 11.5, color: subtitleColor),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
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
            onTap: _jumpToLatest,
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

  String _presenceLabel(Conversation conversation) {
    if (conversation.isOnline) return 'Onlayn';
    final lastSeen = conversation.lastSeenAt;
    if (lastSeen == null) return conversation.peer.formattedHandle;
    return 'Oxirgi marta ${DateFormatter.formatRelative(lastSeen)}';
  }

  Widget _buildComposerContext(
    bool isDark, {
    required DirectMessage? replyTo,
    required DirectMessage? editing,
  }) {
    final isEditing = editing != null;
    final message = isEditing ? editing : replyTo;
    if (message == null) return const SizedBox.shrink();

    final isMine = widget.controller.isMine(message);
    final label = isEditing
        ? 'Xabarni tahrirlash'
        : (isMine ? 'O‘zingizga javob' : widget.conversation.peer.name);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 7, 6, 7),
      decoration: BoxDecoration(
        color: AppColors.inputSurface(isDark),
        borderRadius: BorderRadius.circular(14),
        border: Border(
          left: BorderSide(color: AppColors.accent(isDark), width: 3),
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
                  message.previewText,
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
            builder: (context, _) => _buildComposerContext(
              isDark,
              replyTo: _replyToNotifier.value,
              editing: _editingNotifier.value,
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: _sendingMediaNotifier,
                builder: (context, sendingMedia, _) {
                  final button = Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: fieldFill,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: sendingMedia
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
                  if (sendingMedia) return button;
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
                    onSelected: _pickAttachmentWithChoice,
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
                          contentPadding: EdgeInsets.symmetric(vertical: 10.5),
                        ),
                        textInputAction: prefs.enterToSend
                            ? TextInputAction.send
                            : TextInputAction.newline,
                        onChanged: (value) {
                          if (value.trim().isNotEmpty) {
                            widget.controller.notifyTyping(
                              widget.conversation.id,
                            );
                          }
                        },
                        onSubmitted: prefs.enterToSend ? (_) => _send() : null,
                      );
                    },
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
                      : AppColors.primaryActive;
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

  // ------------------------------------------------------------------ search

  Widget _buildSearchField(bool isDark) {
    return Container(
      height: 38,
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: AppColors.inputSurface(isDark),
        borderRadius: BorderRadius.circular(AppTheme.radiusFull),
      ),
      alignment: Alignment.center,
      child: TextField(
        controller: _searchController,
        autofocus: true,
        onChanged: _onSearchChanged,
        textInputAction: TextInputAction.search,
        style: TextStyle(
          fontSize: 13.5,
          color: isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight,
        ),
        decoration: InputDecoration(
          hintText: 'Suhbatda qidirish...',
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          isDense: true,
          contentPadding: EdgeInsets.zero,
          hintStyle: TextStyle(
            fontSize: 13.5,
            color: isDark ? AppColors.textMutedDark : AppColors.textMutedLight,
          ),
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
    _searchDebounce = Timer(const Duration(milliseconds: 280), () async {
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
            fontSize: 13,
            color: isDark ? AppColors.textMutedDark : AppColors.textMutedLight,
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: _searchResults.length,
      separatorBuilder: (_, _) => Divider(
        height: 1,
        color: AppColors.hairline(isDark),
      ),
      itemBuilder: (context, index) {
        final message = _searchResults[index];
        final mine = widget.controller.isMine(message);
        return Builder(
          builder: (rowCtx) => ListTile(
            dense: true,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            onTap: () => _openMessageActions(message, anchorContext: rowCtx),
            leading: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AppColors.accentSurface(isDark),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.chat_bubble_outline_rounded,
                size: 16,
                color: AppColors.accent(isDark),
              ),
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
          ),
        );
      },
    );
  }

  // -------------------------------------------------------------------- pin

  Widget _buildPinnedBanner(bool isDark) {
    return ListenableBuilder(
      listenable: _headerListenable,
      builder: (context, _) {
        final pinned = widget.controller.pinnedMessageFor(
          widget.conversation.id,
        );
        if (pinned == null) return const SizedBox.shrink();

        return Material(
          color: AppColors.cardSurface(isDark),
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              _scrollToMessage(pinned.id);
            },
            child: Container(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: AppColors.hairline(isDark),
                      width: 1,
                    ),
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(14, 7, 6, 7),
                child: Row(
                  children: [
                    Container(
                      width: 3,
                      height: 30,
                      decoration: BoxDecoration(
                        color: AppColors.accent(isDark),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Qadalgan xabar',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.accent(isDark),
                            ),
                          ),
                          Text(
                            pinned.previewText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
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
                      icon: const Icon(Icons.close_rounded, size: 17),
                    ),
                  ],
                ),
              ),
            ),
        );
      },
    );
  }

  // ----------------------------------------------------------------- actions

  Future<void> _openMessageActions(
    DirectMessage message, {
    BuildContext? anchorContext,
  }) async {
    final isMine = widget.controller.isMine(message);
    final hasText = message.text.trim().isNotEmpty;

    final actions = <ChatActionItem>[
      const ChatActionItem(
        id: 'reply',
        label: 'Javob berish',
        icon: Icons.reply_rounded,
      ),
      if (hasText)
        const ChatActionItem(
          id: 'copy',
          label: 'Nusxa olish',
          icon: Icons.copy_rounded,
        ),
      if (isMine && hasText)
        const ChatActionItem(
          id: 'edit',
          label: 'Tahrirlash',
          icon: Icons.edit_outlined,
        ),
      const ChatActionItem(
        id: 'forward',
        label: 'Yo‘naltirish',
        icon: Icons.forward_rounded,
      ),
      ChatActionItem(
        id: message.isPinned ? 'unpin' : 'pin',
        label: message.isPinned ? 'Qadashdan olish' : 'Qadash',
        icon: message.isPinned
            ? Icons.push_pin_outlined
            : Icons.push_pin_rounded,
      ),
      if (isMine)
        const ChatActionItem(
          id: 'delete',
          label: 'O‘chirish',
          icon: Icons.delete_outline_rounded,
          isDanger: true,
          dividerBefore: true,
        ),
      if (!isMine)
        const ChatActionItem(
          id: 'report',
          label: 'Shikoyat qilish',
          icon: Icons.flag_outlined,
          isDanger: true,
          dividerBefore: true,
        ),
    ];

    final result = await ChatMessageActionOverlay.show(
      context,
      anchorContext: anchorContext,
      isMine: isMine,
      previewText: message.previewText,
      previewTime: _formatClockTime(message.createdAt),
      quickReactions: _quickReactionEmojis,
      activeReactions: {
        for (final r in message.reactions)
          if (r.mine) r.emoji,
      },
      actions: actions,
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

    switch (result.actionId) {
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
          pinned: result.actionId == 'pin',
        );
        if (!ok) {
          _showSnack(widget.controller.lastSendError ?? 'Qadab bo‘lmadi');
        }
        break;
      case 'delete':
        final confirmed = await AppConfirmDialog.show(
          context,
          title: 'Xabarni o‘chirish?',
          message: 'Bu amalni ortga qaytarib bo‘lmaydi.',
          confirmLabel: 'O‘chirish',
          isDanger: true,
        );
        if (confirmed && mounted) {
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

  Future<void> _pickForwardTarget(DirectMessage message) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final handleColor = isDark
        ? AppColors.borderDarkElevated
        : AppColors.surfaceLightSubtle;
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
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 4),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: handleColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Qayerga yo‘naltirish?',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: isDark
                        ? AppColors.textPrimaryDark
                        : AppColors.textPrimaryLight,
                  ),
                ),
              ),
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                itemCount: targets.length,
                separatorBuilder: (_, _) => const SizedBox(height: 6),
                itemBuilder: (_, index) {
                  final conv = targets[index];
                  return Material(
                    color: AppColors.cardSurface(isDark),
                    borderRadius: BorderRadius.circular(14),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.pop(ctx, conv),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            AppAvatar(
                              name: conv.peer.name,
                              imageUrl: conv.peer.avatarUrl,
                              size: 38,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    conv.peer.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: isDark
                                          ? AppColors.textPrimaryDark
                                          : AppColors.textPrimaryLight,
                                    ),
                                  ),
                                  Text(
                                    conv.peer.formattedHandle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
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
                            Icon(
                              Icons.send_rounded,
                              size: 17,
                              color: AppColors.accent(isDark),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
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
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> _openMediaUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened) _showSnack('Havolani ochib bo‘lmadi');
  }

  String _formatClockTime(DateTime date) {
    final local = date.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  // ------------------------------------------------------------- media/reply

  Widget _buildReplyQuote(MessageReply reply, bool isMe, bool isDark) {
    final accent = isMe ? Colors.white : AppColors.accent(isDark);
    final fill = isMe
        ? Colors.black.withAlpha(32)
        : AppColors.inputSurface(isDark);
    final name = reply.senderId == widget.conversation.peer.id
        ? widget.conversation.peer.name
        : 'Siz';

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        _scrollToMessage(reply.id);
      },
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(9, 5, 8, 5),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(10),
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
                fontSize: 11,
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
      onTap: () => MediaLightbox.show(context, urls: msg.mediaUrls),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: AppMediaImage(
          source: url,
          width: 230,
          height: 180,
          fit: BoxFit.cover,
          maxCacheWidth: 640,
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
          color: Colors.black.withAlpha(65),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Center(
          child: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: Colors.black.withAlpha(105),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.play_arrow_rounded,
              color: Colors.white,
              size: 28,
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
    return Material(
      color: mine
          ? AppColors.accentSurface(isDark)
          : AppColors.cardSurface(isDark),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => widget.controller.toggleReaction(
          widget.conversation.id,
          msg.id,
          reaction.emoji,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
          child: Text(
            '${reaction.emoji} ${reaction.count}',
            style: TextStyle(
              fontSize: 11.5,
              fontFeatures: const [FontFeature.tabularFigures()],
              fontWeight: mine ? FontWeight.w700 : FontWeight.w500,
              color: mine
                  ? AppColors.accent(isDark)
                  : (isDark
                        ? AppColors.textPrimaryDark
                        : AppColors.textPrimaryLight),
            ),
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
        ? Colors.white.withAlpha(200)
        : (isDark ? AppColors.textMutedDark : AppColors.textMutedLight);

    final showMeta = item.isLastInRun || msg.isFailed;
    final tailRadius = Radius.circular(item.isLastInRun ? 6 : 18);
    final canAct = !msg.isPending && !msg.isFailed;

    return Padding(
      padding: EdgeInsets.only(top: item.isFirstInRun ? 10 : 3),
      child: SwipeToReplyWrapper(
        enabled: canAct,
        onReply: () => _startReply(msg),
        child: Align(
          alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
          child: Builder(
            builder: (bubbleCtx) => GestureDetector(
              onTap: msg.isFailed
                  ? () => widget.controller.retryMessage(
                      widget.conversation.id,
                      msg.id,
                    )
                  : (canAct
                        ? () => _openMessageActions(
                            msg,
                            anchorContext: bubbleCtx,
                          )
                        : null),
              onLongPress: canAct
                  ? () {
                      HapticFeedback.mediumImpact();
                      _openMessageActions(msg, anchorContext: bubbleCtx);
                    }
                  : null,
              child: Column(
                crossAxisAlignment: isMe
                    ? CrossAxisAlignment.end
                    : CrossAxisAlignment.start,
                children: [
                  ValueListenableBuilder<String?>(
                    valueListenable: _highlightIdNotifier,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (msg.isForwarded)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.shortcut_rounded,
                                  size: 13,
                                  color: isMe
                                      ? Colors.white.withAlpha(220)
                                      : AppColors.accent(isDark),
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    'Yo‘naltirilgan · ${msg.forwardedFromName}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: isMe
                                          ? Colors.white.withAlpha(220)
                                          : AppColors.accent(isDark),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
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
                                fontSize: 14,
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
                                _formatClockTime(msg.createdAt),
                                style: TextStyle(
                                  fontSize: 10,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                  color: metaColor,
                                ),
                              ),
                              if (isMe && !msg.isFailed) ...[
                                const SizedBox(width: 4),
                                Icon(
                                  msg.isPending
                                      ? Icons.schedule_rounded
                                      : (msg.isRead
                                            ? Icons.done_all_rounded
                                            : Icons.check_rounded),
                                  size: 13.5,
                                  color: metaColor,
                                ),
                              ],
                            ],
                          ),
                        ],
                      ],
                    ),
                    builder: (context, highlightedId, bubbleChild) {
                      final isHighlighted = highlightedId == msg.id;
                      return Container(
                        constraints: BoxConstraints(maxWidth: maxWidth),
                        padding: EdgeInsets.symmetric(
                          horizontal: msg.isImage || msg.isVideo ? 4 : 14,
                          vertical: msg.isImage || msg.isVideo ? 4 : 9.5,
                        ),
                        decoration: BoxDecoration(
                          color: isHighlighted
                              ? Color.alphaBlend(
                                  AppColors.accent(isDark).withAlpha(48),
                                  bg,
                                )
                              : bg,
                          border: isHighlighted
                              ? Border.all(
                                  color: AppColors.accent(isDark),
                                  width: 1.6,
                                )
                              : null,
                          borderRadius: BorderRadius.only(
                            topLeft: const Radius.circular(18),
                            topRight: const Radius.circular(18),
                            bottomLeft: isMe
                                ? const Radius.circular(18)
                                : tailRadius,
                            bottomRight: isMe
                                ? tailRadius
                                : const Radius.circular(18),
                          ),
                        ),
                        child: bubbleChild,
                      );
                    },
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
        ),
      ),
    );
  }
}

class _AppBarPillIcon extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color backgroundColor;
  final Color iconColor;
  final VoidCallback onTap;

  const _AppBarPillIcon({
    required this.icon,
    required this.tooltip,
    required this.backgroundColor,
    required this.iconColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: backgroundColor,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(icon, size: 19, color: iconColor),
          ),
        ),
      ),
    );
  }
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
          style: TextStyle(fontSize: 11.5, color: widget.color),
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
                fontSize: 14,
                fontWeight: FontWeight.w700,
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
                fontSize: 12.5,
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
