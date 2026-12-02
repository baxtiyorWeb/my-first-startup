import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/keyboard_inset_padding.dart';
import '../../../core/widgets/verified_badge.dart';
import '../../calls/data/calls_controller.dart';
import '../../settings/presentation/chat_settings_screen.dart';
import '../data/messages_controller.dart';
import '../models/conversation.dart';
import 'chat_detail_screen.dart';

class MessagesScreen extends StatefulWidget {
  final MessagesController controller;
  final CallsController? callsController;

  const MessagesScreen({
    super.key,
    required this.controller,
    this.callsController,
  });

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ValueNotifier<String> _queryNotifier = ValueNotifier<String>('');
  Timer? _debounce;
  bool _isOpeningChat = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _queryNotifier.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String raw) {
    _debounce?.cancel();
    final trimmed = raw.trim().toLowerCase();
    if (trimmed.isEmpty) {
      if (_queryNotifier.value.isNotEmpty) {
        _queryNotifier.value = '';
      }
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 120), () {
      if (mounted && _queryNotifier.value != trimmed) {
        _queryNotifier.value = trimmed;
      }
    });
  }

  void _clearSearch() {
    _debounce?.cancel();
    _searchController.clear();
    _queryNotifier.value = '';
  }

  Future<void> _openChat(Conversation conversation) async {
    if (_isOpeningChat) return;
    _isOpeningChat = true;
    try {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ChatDetailScreen(
            conversation: conversation,
            controller: widget.controller,
            callsController: widget.callsController,
          ),
        ),
      );
    } finally {
      _isOpeningChat = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text('Xabarlar'),
        actions: [
          IconButton(
            tooltip: 'Chat sozlamalari',
            icon: const Icon(Icons.tune_rounded, size: 21),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ChatSettingsScreen(
                    apiClient: widget.controller.repository?.apiClient,
                  ),
                ),
              );
            },
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
            child: Container(
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.inputSurface(isDark),
                borderRadius: BorderRadius.circular(AppTheme.radiusFull),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      onChanged: _onSearchChanged,
                      textInputAction: TextInputAction.search,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: isDark
                            ? AppColors.textPrimaryDark
                            : AppColors.textPrimaryLight,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Suhbat yoki foydalanuvchi qidirish...',
                        filled: false,
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          size: 20,
                          color: isDark
                              ? AppColors.textMutedDark
                              : AppColors.textMutedLight,
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 11),
                      ),
                    ),
                  ),
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _searchController,
                    builder: (context, value, _) {
                      if (value.text.isEmpty) return const SizedBox.shrink();
                      return IconButton(
                        onPressed: _clearSearch,
                        icon: const Icon(Icons.close_rounded, size: 18),
                        visualDensity: VisualDensity.compact,
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                widget.controller.conversationsListenable,
                _queryNotifier,
              ]),
              builder: (context, _) {
                final query = _queryNotifier.value;
                final convs = widget.controller.conversations.where((c) {
                  if (query.isEmpty) return true;
                  return c.peer.name.toLowerCase().contains(query) ||
                      c.peer.handle.toLowerCase().contains(query) ||
                      c.lastMessageText.toLowerCase().contains(query);
                }).toList();

                return RefreshIndicator(
                  color: AppColors.accent(isDark),
                  onRefresh: widget.controller.loadConversations,
                  child: convs.isEmpty
                      ? ListView(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 48),
                          children: [
                            _buildEmptyState(query),
                            const KeyboardInsetPadding(
                              includeBottomSafeArea: true,
                              child: SizedBox(height: 16),
                            ),
                          ],
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          addAutomaticKeepAlives: false,
                          itemCount: convs.length + 1,
                          separatorBuilder: (_, index) {
                            if (index >= convs.length - 1) {
                              return const SizedBox.shrink();
                            }
                            return Divider(
                              color: AppColors.hairline(isDark),
                              height: 1,
                              indent: 74,
                            );
                          },
                          itemBuilder: (context, index) {
                            if (index == convs.length) {
                              return const KeyboardInsetPadding(
                                includeBottomSafeArea: true,
                                child: SizedBox(height: 16),
                              );
                            }
                            final conv = convs[index];
                            return RepaintBoundary(
                              key: ValueKey('conv_${conv.id}'),
                              child: _ConversationTile(
                                conversation: conv,
                                isTyping: widget.controller.isPeerTyping(conv.id),
                                isDark: isDark,
                                onTap: () => _openChat(conv),
                              ),
                            );
                          },
                        ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(String query) {
    final failed =
        widget.controller.errorMessage != null &&
        widget.controller.conversations.isEmpty;
    if (query.isNotEmpty && !failed) {
      return const EmptyStateWidget(
        icon: Icons.search_off_rounded,
        title: 'Hech narsa topilmadi',
        description: 'Boshqa nom yoki username bilan qidirib ko\'ring.',
      );
    }
    if (failed) {
      return EmptyStateWidget(
        icon: Icons.wifi_off_rounded,
        title: 'Suhbatlar yuklanmadi',
        description: 'Internet aloqasini tekshirib, qayta urinib ko\'ring.',
        actionText: 'Qayta urinish',
        onAction: widget.controller.loadConversations,
      );
    }
    return const EmptyStateWidget(
      icon: Icons.chat_bubble_outline_rounded,
      title: 'Suhbatlar topilmadi',
      description: 'Boshqa mualliflar profilidan "Xabar" tugmasini bosib suhbat boshlashingiz mumkin.',
    );
  }
}

class _ConversationTile extends StatelessWidget {
  final Conversation conversation;
  final bool isTyping;
  final bool isDark;
  final VoidCallback onTap;

  const _ConversationTile({
    required this.conversation,
    required this.isTyping,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final peer = conversation.peer;
    final hasUnread = conversation.unreadCount > 0;
    final preview = isTyping
        ? 'yozmoqda...'
        : (conversation.lastMessageText.isNotEmpty
              ? '${conversation.isLastMessageFromMe ? 'Siz: ' : ''}${conversation.lastMessageText}'
              : peer.formattedHandle);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            AppAvatar(
              name: peer.name,
              imageUrl: peer.avatarUrl,
              size: 46,
              isOnline: conversation.isOnline,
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
                          peer.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: hasUnread
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: isDark
                                ? AppColors.textPrimaryDark
                                : AppColors.textPrimaryLight,
                          ),
                        ),
                      ),
                      if (peer.verified) ...[
                        const SizedBox(width: 4),
                        const VerifiedBadge(size: 14),
                      ],
                      const Spacer(),
                      Text(
                        DateFormatter.formatRelative(
                          conversation.lastMessageAt,
                        ),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: hasUnread
                              ? FontWeight.w700
                              : FontWeight.w400,
                          color: hasUnread
                              ? AppColors.accent(isDark)
                              : (isDark
                                    ? AppColors.textMutedDark
                                    : AppColors.textMutedLight),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontStyle: isTyping
                                ? FontStyle.italic
                                : FontStyle.normal,
                            fontWeight: hasUnread
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: isTyping
                                ? AppColors.accent(isDark)
                                : (hasUnread
                                      ? (isDark
                                            ? AppColors.textPrimaryDark
                                            : AppColors.textPrimaryLight)
                                      : (isDark
                                            ? AppColors.textSecondaryDark
                                            : AppColors.textSecondaryLight)),
                          ),
                        ),
                      ),
                      if (hasUnread) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppColors.primary
                                : AppColors.primaryActive,
                            borderRadius: BorderRadius.circular(
                              AppTheme.radiusFull,
                            ),
                          ),
                          child: Text(
                            conversation.unreadCount > 99
                                ? '99+'
                                : '${conversation.unreadCount}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
