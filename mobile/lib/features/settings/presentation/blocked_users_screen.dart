import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../../core/widgets/empty_state.dart';
import '../data/settings_repository.dart';

class BlockedUsersScreen extends StatefulWidget {
  final SettingsRepository repository;
  final VoidCallback? onChanged;

  const BlockedUsersScreen({
    super.key,
    required this.repository,
    this.onChanged,
  });

  @override
  State<BlockedUsersScreen> createState() => _BlockedUsersScreenState();
}

class _BlockedUsersScreenState extends State<BlockedUsersScreen> {
  List<BlockedUser> _users = const [];
  bool _isLoading = true;
  String? _error;
  final Set<String> _unblockingIds = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final list = await widget.repository.getBlockedUsers();
      if (!mounted) return;
      setState(() {
        _users = list;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _unblock(BlockedUser user) async {
    if (_unblockingIds.contains(user.id)) return;
    setState(() => _unblockingIds.add(user.id));
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.repository.unblockUser(user.id);
      if (!mounted) return;
      setState(() {
        _users = _users.where((u) => u.id != user.id).toList(growable: false);
        _unblockingIds.remove(user.id);
      });
      widget.onChanged?.call();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('${user.name} blokdan chiqarildi'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } catch (e) {
      if (!mounted) return;
      setState(() => _unblockingIds.remove(user.id));
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.dangerSurface,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor:
          isDark ? AppColors.backgroundDark : AppColors.backgroundLight,
      appBar: AppBar(
        title: const Text('Bloklangan foydalanuvchilar'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? EmptyStateWidget(
                  icon: Icons.error_outline_rounded,
                  title: 'Ma\'lumotlarni yuklab bo\'lmadi',
                  description: _error!,
                  actionText: 'Qayta urinish',
                  onAction: _load,
                )
              : _users.isEmpty
                  ? const EmptyStateWidget(
                      icon: Icons.verified_user_outlined,
                      title: 'Bloklangan foydalanuvchilar yo\'q',
                      description:
                          'Siz bloklagan foydalanuvchilar ro\'yxati shu yerda ko\'rinadi.',
                    )
                  : RefreshIndicator(
                      color: AppColors.accent(isDark),
                      onRefresh: _load,
                      child: ListView.separated(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          12,
                          16,
                          MediaQuery.viewPaddingOf(context).bottom + 24,
                        ),
                        itemCount: _users.length,
                        separatorBuilder: (_, _) => Divider(
                          height: AppSizes.borderHairline,
                          thickness: AppSizes.borderHairline,
                          color: AppColors.hairline(isDark),
                        ),
                        itemBuilder: (context, index) {
                          final user = _users[index];
                          final isPending = _unblockingIds.contains(user.id);
                          return ListTile(
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 6),
                            leading: AppAvatar(
                              imageUrl: user.avatarUrl,
                              name: user.name,
                              size: 42,
                            ),
                            title: Text(
                              user.name,
                              style: AppTypography.subtitle.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              user.blockedAt != null
                                  ? '${user.formattedHandle} · ${DateFormatter.formatShortDate(user.blockedAt!)}'
                                  : user.formattedHandle,
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark
                                    ? AppColors.textMutedDark
                                    : AppColors.textMutedLight,
                              ),
                            ),
                            trailing: TextButton(
                              onPressed:
                                  isPending ? null : () => _unblock(user),
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.accent(isDark),
                                backgroundColor: AppColors.accentSurface(isDark),
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 7,
                                ),
                                minimumSize: Size.zero,
                              ),
                              child: isPending
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text(
                                      'Chiqarish',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}
