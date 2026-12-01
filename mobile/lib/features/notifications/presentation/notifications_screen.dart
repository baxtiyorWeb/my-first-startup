import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../../core/widgets/badge_chip.dart';
import '../../../core/widgets/empty_state.dart';
import '../data/notifications_controller.dart';
import '../models/notification_item.dart';

class NotificationsScreen extends StatefulWidget {
  final NotificationsController controller;
  final ValueChanged<NotificationItem>? onNotificationTap;

  const NotificationsScreen({
    super.key,
    required this.controller,
    this.onNotificationTap,
  });

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final ValueNotifier<String> _activeFilterNotifier =
      ValueNotifier<String>('all');
  final ValueNotifier<bool> _isMarkingAllNotifier = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _activeFilterNotifier.dispose();
    _isMarkingAllNotifier.dispose();
    super.dispose();
  }

  Future<void> _handleMarkAllAsRead() async {
    if (_isMarkingAllNotifier.value) return;
    _isMarkingAllNotifier.value = true;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.controller.markAllAsRead();
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Barcha bildirishnomalar o\'qildi deb belgilandi'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } catch (e) {
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.dangerSurface,
          ),
        );
    } finally {
      if (mounted) {
        _isMarkingAllNotifier.value = false;
      }
    }
  }

  IconData _getTypeIcon(String type) {
    switch (type) {
      case 'like':
        return Icons.favorite_rounded;
      case 'comment':
        return Icons.chat_bubble_rounded;
      case 'follow':
        return Icons.person_add_alt_1_rounded;
      case 'project':
        return Icons.rocket_launch_rounded;
      default:
        return Icons.notifications_active_rounded;
    }
  }

  Color _getTypeColor(String type) {
    switch (type) {
      case 'like':
        return AppColors.danger;
      case 'comment':
        return AppColors.primary;
      case 'follow':
        return AppColors.success;
      case 'project':
        return AppColors.purple;
      default:
        return AppColors.info;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: const Text('Bildirishnomalar'),
        actions: [
          ListenableBuilder(
            listenable: Listenable.merge([
              widget.controller,
              _isMarkingAllNotifier,
            ]),
            builder: (context, _) {
              final hasUnread = widget.controller.unreadCount > 0;
              return TextButton.icon(
                onPressed: hasUnread && !_isMarkingAllNotifier.value
                    ? _handleMarkAllAsRead
                    : null,
                icon: const Icon(Icons.done_all, size: 16),
                label: const Text('O\'qildi'),
              );
            },
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([
          widget.controller,
          _activeFilterNotifier,
        ]),
        builder: (context, _) {
          final allItems = widget.controller.items;
          final activeFilter = _activeFilterNotifier.value;
          final displayedItems = activeFilter == 'unread'
              ? allItems.where((i) => !i.isRead).toList(growable: false)
              : allItems;

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    BadgeChip(
                      label: 'Barchasi (${allItems.length})',
                      isSelected: activeFilter == 'all',
                      onTap: () => _activeFilterNotifier.value = 'all',
                    ),
                    const SizedBox(width: 8),
                    BadgeChip(
                      label:
                          'O\'qilmaganlar (${widget.controller.unreadCount})',
                      isSelected: activeFilter == 'unread',
                      onTap: () => _activeFilterNotifier.value = 'unread',
                    ),
                  ],
                ),
              ),
              Divider(
                color: AppColors.hairline(isDark),
                height: AppSizes.borderHairline,
                thickness: AppSizes.borderHairline,
              ),
              Expanded(
                child: widget.controller.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : displayedItems.isEmpty
                        ? RefreshIndicator(
                            onRefresh: widget.controller.load,
                            child: LayoutBuilder(
                              builder: (context, constraints) =>
                                  SingleChildScrollView(
                                physics: const AlwaysScrollableScrollPhysics(
                                  parent: BouncingScrollPhysics(),
                                ),
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    minHeight: constraints.maxHeight,
                                  ),
                                  child: const EmptyStateWidget(
                                    icon: Icons.notifications_none_rounded,
                                    title: 'Yangi bildirishnomalar yo\'q',
                                    description:
                                        'Sizga yangi izoh, like yoki obunachilar kelganda shu yerda ko\'rinadi.',
                                  ),
                                ),
                              ),
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: widget.controller.load,
                            child: ListView.separated(
                              padding: EdgeInsets.fromLTRB(
                                0,
                                8,
                                0,
                                MediaQuery.viewPaddingOf(context).bottom + 24,
                              ),
                              physics: const AlwaysScrollableScrollPhysics(
                                parent: BouncingScrollPhysics(),
                              ),
                              addAutomaticKeepAlives: false,
                              itemCount: displayedItems.length,
                              separatorBuilder: (_, _) => Divider(
                                color: AppColors.hairline(isDark),
                                height: AppSizes.borderHairline,
                                thickness: AppSizes.borderHairline,
                              ),
                              itemBuilder: (context, index) {
                                final item = displayedItems[index];
                                final icon = _getTypeIcon(item.type);
                                final iconColor = _getTypeColor(item.type);
                                final rowBg = !item.isRead
                                    ? AppColors.accentSurface(isDark)
                                        .withAlpha(isDark ? 150 : 180)
                                    : (isDark
                                        ? AppColors.backgroundDark
                                        : AppColors.backgroundLight);

                                return Material(
                                  color: !item.isRead
                                      ? AppColors.accentSurface(isDark)
                                          .withAlpha(isDark ? 150 : 180)
                                      : Colors.transparent,
                                  child: InkWell(
                                    onTap: () {
                                      if (!item.isRead) {
                                        widget.controller.markAsRead(item.id);
                                      }
                                      widget.onNotificationTap?.call(item);
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 12,
                                      ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Stack(
                                          children: [
                                            AppAvatar(
                                              name: item.actor?.name ?? 'Geters',
                                              imageUrl: item.actor?.avatarUrl,
                                              size: 40,
                                            ),
                                            Positioned(
                                              right: -2,
                                              bottom: -2,
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.all(2),
                                                decoration: BoxDecoration(
                                                  color: rowBg,
                                                  shape: BoxShape.circle,
                                                ),
                                                child: Container(
                                                  width: 16,
                                                  height: 16,
                                                  decoration: BoxDecoration(
                                                    color: iconColor,
                                                    shape: BoxShape.circle,
                                                  ),
                                                  child: Icon(
                                                    icon,
                                                    size: 10,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      item.title,
                                                      style: AppTypography
                                                          .subtitle
                                                          .copyWith(
                                                        fontSize: 14,
                                                        fontWeight: !item.isRead
                                                            ? FontWeight.w700
                                                            : FontWeight.w500,
                                                        color: isDark
                                                            ? AppColors
                                                                .textPrimaryDark
                                                            : AppColors
                                                                .textPrimaryLight,
                                                      ),
                                                    ),
                                                  ),
                                                  Text(
                                                    DateFormatter.formatRelative(
                                                      item.createdAt,
                                                    ),
                                                    style: AppTypography.caption
                                                        .copyWith(
                                                      fontSize: 11,
                                                      color: isDark
                                                          ? AppColors
                                                              .textMutedDark
                                                          : AppColors
                                                              .textMutedLight,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                item.message,
                                                style: AppTypography.body
                                                    .copyWith(
                                                  fontSize: 13,
                                                  color: isDark
                                                      ? AppColors
                                                          .textSecondaryDark
                                                      : AppColors
                                                          .textSecondaryLight,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (!item.isRead) ...[
                                          const SizedBox(width: 8),
                                          Container(
                                            margin: const EdgeInsets.only(top: 6),
                                            width: 8,
                                            height: 8,
                                            decoration: BoxDecoration(
                                              color: AppColors.accent(isDark),
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  ),
                                );
                              },
                            ),
                          ),
              ),
            ],
          );
        },
      ),
    );
  }
}
