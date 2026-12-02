import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/notifications/push_status.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/theme_controller.dart';
import '../../../core/theme/theme_reveal_scope.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../auth/data/auth_controller.dart';
import '../data/settings_repository.dart';
import 'blocked_users_screen.dart';
import 'chat_settings_screen.dart';

class SettingsScreen extends StatefulWidget {
  final ThemeController themeController;
  final AuthController authController;
  final SettingsRepository? settingsRepository;

  const SettingsScreen({
    super.key,
    required this.themeController,
    required this.authController,
    this.settingsRepository,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const MethodChannel _shareChannel =
      MethodChannel('com.geters.mobile/share');
  static const String _kPushMasterKey = 'geters_push_master_v1';
  static const String _kLikesKey = 'geters_push_likes_v1';
  static const String _kCommentsKey = 'geters_push_comments_v1';
  static const String _kFollowsKey = 'geters_push_follows_v1';

  bool _pushEnabled = true;
  bool _pushLikes = true;
  bool _pushComments = true;
  bool _pushFollows = true;
  bool _isExporting = false;
  bool _isDeleting = false;
  String? _appVersion;
  final Map<String, bool> _optimisticPrivacy = {};
  final Set<String> _privacyInFlight = {};
  final Set<String> _pushPrefInFlight = {};

  SettingsRepository get _repository =>
      widget.settingsRepository ??
      SettingsRepository(apiClient: widget.authController.apiClient);

  @override
  void initState() {
    super.initState();
    _loadPushPrefs();
    _loadAppVersion();
    _refreshPushStatus();
  }

  Future<void> _loadPushPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _pushEnabled = prefs.getBool(_kPushMasterKey) ?? true;
        _pushLikes = prefs.getBool(_kLikesKey) ?? true;
        _pushComments = prefs.getBool(_kCommentsKey) ?? true;
        _pushFollows = prefs.getBool(_kFollowsKey) ?? true;
      });
    } catch (_) {}

    if (!widget.authController.isAuthenticated) return;
    try {
      final remote = await _repository.getNotificationPreferences();
      if (!mounted) return;
      setState(() {
        _pushEnabled = remote.pushEnabled;
        _pushLikes = remote.notifyLikes;
        _pushComments = remote.notifyComments;
        _pushFollows = remote.notifyFollows;
      });
      await _persistPushPrefsCache();
    } catch (_) {}
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() => _appVersion = '${info.version}+${info.buildNumber}');
    } catch (_) {
      // Plugin mavjud bo'lmagan muhitlarda (masalan, test) versiya ko'rsatilmaydi.
    }
  }

  void _refreshPushStatus() {
    if (PushStatusStore.notifier.value.kind == PushStatusKind.unknown) {
      PushStatusStore.retry?.call();
    }
  }

  Future<void> _persistPushPrefsCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await Future.wait([
        prefs.setBool(_kPushMasterKey, _pushEnabled),
        prefs.setBool(_kLikesKey, _pushLikes),
        prefs.setBool(_kCommentsKey, _pushComments),
        prefs.setBool(_kFollowsKey, _pushFollows),
      ]);
    } catch (_) {}
  }

  bool _readPushPrefValue(String key) {
    switch (key) {
      case _kPushMasterKey:
        return _pushEnabled;
      case _kLikesKey:
        return _pushLikes;
      case _kCommentsKey:
        return _pushComments;
      case _kFollowsKey:
        return _pushFollows;
      default:
        return true;
    }
  }

  void _assignPushPrefValue(String key, bool val) {
    if (key == _kPushMasterKey) _pushEnabled = val;
    if (key == _kLikesKey) _pushLikes = val;
    if (key == _kCommentsKey) _pushComments = val;
    if (key == _kFollowsKey) _pushFollows = val;
  }

  Future<void> _setPushPref(String key, bool val) async {
    if (_pushPrefInFlight.contains(key)) return;
    final previous = _readPushPrefValue(key);
    setState(() {
      _pushPrefInFlight.add(key);
      _assignPushPrefValue(key, val);
    });
    await _persistPushPrefsCache();

    try {
      if (widget.authController.isAuthenticated) {
        final updated = await _repository.updateNotificationPreferences(
          pushEnabled: key == _kPushMasterKey ? val : null,
          notifyLikes: key == _kLikesKey ? val : null,
          notifyComments: key == _kCommentsKey ? val : null,
          notifyFollows: key == _kFollowsKey ? val : null,
        );
        if (!mounted) return;
        setState(() {
          _pushEnabled = updated.pushEnabled;
          _pushLikes = updated.notifyLikes;
          _pushComments = updated.notifyComments;
          _pushFollows = updated.notifyFollows;
        });
        await _persistPushPrefsCache();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _assignPushPrefValue(key, previous));
      await _persistPushPrefsCache();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.dangerSurface,
          ),
        );
    } finally {
      _pushPrefInFlight.remove(key);
    }
  }

  Future<void> _exportUserData() async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final jsonPayload = await _repository.exportUserDataJson();
      var sharedNatively = false;
      try {
        sharedNatively = await _shareChannel.invokeMethod<bool>('shareText', {
              'text': jsonPayload,
              'subject': 'Geters · Hisob ma\'lumotlari (JSON)',
            }) ??
            false;
      } catch (_) {}
      if (!sharedNatively) {
        await Clipboard.setData(ClipboardData(text: jsonPayload));
      }
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              sharedNatively
                  ? 'Hisob ma\'lumotlari eksport qilindi'
                  : 'JSON ma\'lumotlar buferga nusxalandi',
            ),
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
        setState(() => _isExporting = false);
      } else {
        _isExporting = false;
      }
    }
  }

  Future<void> _updatePrivacy({
    bool? isPrivate,
    bool? showOnlineStatus,
  }) async {
    final key = isPrivate != null ? 'isPrivate' : 'showOnlineStatus';
    final value = isPrivate ?? showOnlineStatus;
    if (value == null || _privacyInFlight.contains(key)) return;

    setState(() {
      _privacyInFlight.add(key);
      _optimisticPrivacy[key] = value;
    });

    try {
      await widget.authController.updateProfile(
        isPrivate: isPrivate,
        showOnlineStatus: showOnlineStatus,
      );
      if (showOnlineStatus != null) {
        ChatPreferencesStore.notifier.value =
            ChatPreferencesStore.notifier.value.copyWith(
          showOnlineStatus: showOnlineStatus,
        );
      }
      if (mounted) {
        setState(() => _optimisticPrivacy.remove(key));
      } else {
        _optimisticPrivacy.remove(key);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _optimisticPrivacy.remove(key));
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                e.toString().isNotEmpty
                    ? e.toString()
                    : 'Sozlamani saqlashda xatolik yuz berdi',
              ),
              behavior: SnackBarBehavior.floating,
              backgroundColor: AppColors.dangerSurface,
            ),
          );
      } else {
        _optimisticPrivacy.remove(key);
      }
    } finally {
      if (mounted) {
        setState(() => _privacyInFlight.remove(key));
      } else {
        _privacyInFlight.remove(key);
      }
    }
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Havolani ochib bo\'lmadi: $url'),
              behavior: SnackBarBehavior.floating,
            ),
          );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Havolani ochib bo\'lmadi: $url'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  Future<void> _deleteAccount() async {
    if (_isDeleting) return;
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Hisobni butunlay o\'chirish',
      message:
          'Hisobingiz, postlaringiz, izohlaringiz, xabarlaringiz va profil ma\'lumotlaringiz butunlay o\'chiriladi. Bu amalni ortga qaytarib bo\'lmaydi.',
      confirmLabel: 'O\'chirish',
      isDanger: true,
    );
    if (!confirmed || !mounted) return;

    setState(() => _isDeleting = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    try {
      await widget.authController.deleteAccount();
      navigator.popUntil((route) => route.isFirst);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Hisobingiz butunlay o\'chirildi'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } catch (e) {
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Hisobni o\'chirishda xatolik: $e'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.dangerSurface,
          ),
        );
    } finally {
      if (mounted) {
        setState(() => _isDeleting = false);
      } else {
        _isDeleting = false;
      }
    }
  }

  Widget _linkTile({
    required IconData icon,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
    bool isDanger = false,
    bool isExternal = true,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ListTile(
      dense: true,
      onTap: onTap,
      leading: Icon(
        icon,
        size: 19,
        color: isDanger ? AppColors.danger : AppColors.accent(isDark),
      ),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: isDanger ? AppColors.danger : null,
        ),
      ),
      subtitle: subtitle != null
          ? Text(subtitle, style: const TextStyle(fontSize: 11.5))
          : null,
      trailing: Icon(
        isExternal ? Icons.open_in_new_rounded : Icons.chevron_right_rounded,
        size: isExternal ? 15 : 19,
        color: isDark ? AppColors.textMutedDark : AppColors.textMutedLight,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(title: const Text('Sozlamalar')),
      body: ListenableBuilder(
        listenable:
            Listenable.merge([widget.themeController, widget.authController]),
        builder: (context, _) {
          final user = widget.authController.currentUser;
          final currentMode = widget.themeController.themeMode;

          return ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              MediaQuery.viewPaddingOf(context).bottom + 24,
            ),
            physics: const BouncingScrollPhysics(),
            children: [
              _buildSectionTitle('Ko\'rinish va Mavzu', isDark),
              const SizedBox(height: 8),
              _buildCard(
                isDark,
                child: Row(
                  children: [
                    _ThemeOptionTile(
                      icon: Icons.light_mode_outlined,
                      label: 'Kunduzgi',
                      isSelected: currentMode == ThemeMode.light,
                      onTap: (origin) => ThemeRevealScope.switchTheme(
                        context,
                        widget.themeController,
                        ThemeMode.light,
                        origin: origin,
                      ),
                      isDark: isDark,
                    ),
                    const SizedBox(width: 8),
                    _ThemeOptionTile(
                      icon: Icons.dark_mode_outlined,
                      label: 'Qorong\'i',
                      isSelected: currentMode == ThemeMode.dark,
                      onTap: (origin) => ThemeRevealScope.switchTheme(
                        context,
                        widget.themeController,
                        ThemeMode.dark,
                        origin: origin,
                      ),
                      isDark: isDark,
                    ),
                    const SizedBox(width: 8),
                    _ThemeOptionTile(
                      icon: Icons.brightness_auto_outlined,
                      label: 'Tizim',
                      isSelected: currentMode == ThemeMode.system,
                      onTap: (origin) => ThemeRevealScope.switchTheme(
                        context,
                        widget.themeController,
                        ThemeMode.system,
                        origin: origin,
                      ),
                      isDark: isDark,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _buildSectionTitle('Interfeys tili', isDark),
              const SizedBox(height: 8),
              _buildDividedCard(isDark, [
                ListTile(
                  dense: true,
                  leading: const Text('🇺🇿', style: TextStyle(fontSize: 20)),
                  title: const Text(
                    'O\'zbekcha (Lotin)',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'Tez orada ko\'p tillilik qo\'shiladi',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: isDark
                          ? AppColors.textMutedDark
                          : AppColors.textMutedLight,
                    ),
                  ),
                  trailing: Icon(
                    Icons.check_circle,
                    size: 18,
                    color: AppColors.accent(isDark),
                  ),
                ),
              ]),
              const SizedBox(height: 20),
              _buildSectionTitle('Maxfiylik va Xavfsizlik', isDark),
              const SizedBox(height: 8),
              _buildDividedCard(isDark, [
                _switchTile(
                  value: _optimisticPrivacy['isPrivate'] ?? user.isPrivate,
                  title: 'Yopiq profil (Private)',
                  subtitle: 'Postlaringiz faqat obunachilarga ko\'rinadi',
                  onChanged: (v) => _updatePrivacy(isPrivate: v),
                ),
                _switchTile(
                  value: _optimisticPrivacy['showOnlineStatus'] ??
                      user.showOnlineStatus,
                  title: 'Onlayn holatni ko\'rsatish',
                  subtitle: 'Xabarlarda faollik nuqtasi ko\'rinadi',
                  onChanged: (v) => _updatePrivacy(showOnlineStatus: v),
                ),
                                _infoTile(
                  icon: Icons.shield_outlined,
                  title: 'Ikki bosqichli himoya (2FA)',
                  subtitle: 'Hozircha faol emas — tez orada qo\'shiladi',
                ),
                _linkTile(
                  icon: Icons.chat_outlined,
                  title: 'Chat sozlamalari',
                  subtitle:
                      'Xabar, qo‘ng‘iroq ruxsatlari, o‘qilganlik va tovush',
                  isExternal: false,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ChatSettingsScreen(
                        repository: _repository,
                        authController: widget.authController,
                      ),
                    ),
                  ),
                ),
                _linkTile(
                  icon: Icons.block_rounded,
                  title: 'Bloklangan foydalanuvchilar',
                  subtitle: 'Bloklangan hisoblarni ko\'rish va boshqarish',
                  isExternal: false,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          BlockedUsersScreen(repository: _repository),
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 20),
              _buildSectionTitle('Bildirishnomalar', isDark),
              const SizedBox(height: 8),
              _buildDividedCard(isDark, [
                _switchTile(
                  value: _pushEnabled,
                  title: 'Push bildirishnomalar',
                  subtitle: 'Qurilmaga tezkor bildirishnomalar olish',
                  onChanged: (v) => _setPushPref(_kPushMasterKey, v),
                ),
                _PushStatusTile(isDark: isDark),
                _switchTile(
                  value: _pushLikes,
                  title: 'Likelar va reaksiyalar',
                  onChanged: (v) => _setPushPref(_kLikesKey, v),
                ),
                _switchTile(
                  value: _pushComments,
                  title: 'Izohlar va munozaralar',
                  onChanged: (v) => _setPushPref(_kCommentsKey, v),
                ),
                _switchTile(
                  value: _pushFollows,
                  title: 'Yangi obunachilar',
                  onChanged: (v) => _setPushPref(_kFollowsKey, v),
                ),
              ]),
              const SizedBox(height: 20),
              _buildSectionTitle('Huquqiy va xavfsizlik', isDark),
              const SizedBox(height: 8),
              _buildDividedCard(isDark, [
                _linkTile(
                  icon: Icons.download_outlined,
                  title: 'Ma\'lumotlarni eksport qilish (JSON)',
                  subtitle: _isExporting
                      ? 'Tayyorlanmoqda...'
                      : 'Hisobingiz arxivi va postlaringizni yuklab olish',
                  isExternal: false,
                  onTap: _isExporting ? () {} : _exportUserData,
                ),
                _linkTile(
                  icon: Icons.privacy_tip_outlined,
                  title: 'Maxfiylik siyosati',
                  onTap: () => _openUrl(ApiConstants.privacyPolicyUrl),
                ),
                _linkTile(
                  icon: Icons.description_outlined,
                  title: 'Foydalanish shartlari',
                  onTap: () => _openUrl(ApiConstants.termsUrl),
                ),
                _linkTile(
                  icon: Icons.child_care_outlined,
                  title: 'Bolalar xavfsizligi',
                  subtitle: 'CSAE bo\'yicha nol tolerantlik siyosati',
                  onTap: () => _openUrl(ApiConstants.childSafetyUrl),
                ),
                _linkTile(
                  icon: Icons.gavel_outlined,
                  title: 'Shikoyat va qo\'llab-quvvatlash',
                  subtitle: ApiConstants.supportEmail,
                  onTap: () => _openUrl('mailto:${ApiConstants.supportEmail}'),
                ),
                _linkTile(
                  icon: Icons.delete_forever_outlined,
                  title: 'Hisobni o\'chirish (veb orqali)',
                  onTap: () => _openUrl(ApiConstants.accountDeleteUrl),
                  isDanger: true,
                ),
              ]),
              const SizedBox(height: 24),
              TextButton.icon(
                onPressed: _isDeleting ? null : _deleteAccount,
                style: TextButton.styleFrom(
                  backgroundColor:
                      AppColors.dangerSurface.withAlpha(isDark ? 65 : 26),
                  foregroundColor: AppColors.danger,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  ),
                ),
                icon: _isDeleting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.danger,
                        ),
                      )
                    : const Icon(Icons.delete_forever_rounded, size: 18),
                label: const Text(
                  'Hisobni butunlay o\'chirish',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: () async {
                  final ok = await AppConfirmDialog.show(
                    context,
                    title: 'Hisobdan chiqish',
                    message: 'Haqiqatan ham hisobingizdan chiqmoqchimisiz?',
                    confirmLabel: 'Chiqish',
                    isDanger: true,
                  );
                  if (ok && context.mounted) {
                    Navigator.of(context).popUntil((route) => route.isFirst);
                    widget.authController.logout();
                  }
                },
                style: TextButton.styleFrom(
                  backgroundColor:
                      AppColors.dangerSurface.withAlpha(isDark ? 65 : 26),
                  foregroundColor: AppColors.danger,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  ),
                ),
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: const Text(
                  'Hisobdan chiqish',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 24),
              Center(
                child: Text(
                  _appVersion == null
                      ? 'Geters Mobile · Bilim. Yangilik. Imkoniyat.'
                      : 'Geters Mobile v$_appVersion · Bilim. Yangilik. Imkoniyat.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: isDark ? AppColors.textMutedDark : AppColors.textMutedLight,
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
          );
        },
      ),
    );
  }

  Widget _buildDividedCard(bool isDark, List<Widget> items) {
    final hairlineColor = AppColors.hairline(isDark);
    final children = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      if (i > 0) {
        children.add(
          Divider(
            color: hairlineColor,
            height: AppSizes.borderHairline,
            thickness: AppSizes.borderHairline,
          ),
        );
      }
      children.add(items[i]);
    }
    return _buildCard(isDark, padding: EdgeInsets.zero, child: Column(children: children));
  }

  Widget _switchTile({
    required bool value,
    required String title,
    String? subtitle,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile(
      value: value,
      title: Text(
        title,
        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
      subtitle: subtitle != null
          ? Text(subtitle, style: const TextStyle(fontSize: 11.5))
          : null,
      onChanged: onChanged,
    );
  }

  Widget _infoTile({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ListTile(
      dense: true,
      leading: Icon(
        icon,
        size: 19,
        color: isDark ? AppColors.textMutedDark : AppColors.textMutedLight,
      ),
      title: Text(
        title,
        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 11.5)),
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: AppColors.inputSurface(isDark),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          'Tez orada',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: isDark ? AppColors.textMutedDark : AppColors.textMutedLight,
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title, bool isDark) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.3,
        color: isDark ? AppColors.textMutedDark : AppColors.textSecondaryLight,
      ),
    );
  }

  Widget _buildCard(
    bool isDark, {
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.all(12),
  }) {
    return Material(
      color: AppColors.cardSurface(isDark),
      borderRadius: BorderRadius.circular(AppTheme.radiusCard),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: padding,
        child: child,
      ),
    );
  }

}

/// Push ro'yxatdan o'tishning haqiqiy holatini ko'rsatadi. Xato jimgina
/// yutilmaydi: sabab va "Qayta urinish" tugmasi shu yerda chiqadi.
class _PushStatusTile extends StatelessWidget {
  final bool isDark;

  const _PushStatusTile({required this.isDark});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PushStatus>(
      valueListenable: PushStatusStore.notifier,
      builder: (context, status, _) {
        final icon = switch (status.kind) {
          PushStatusKind.ready => Icons.check_circle_rounded,
          PushStatusKind.permissionDenied ||
          PushStatusKind.notConfigured ||
          PushStatusKind.failed =>
            Icons.error_outline_rounded,
          _ => Icons.sync_rounded,
        };
        final color = switch (status.kind) {
          PushStatusKind.ready => AppColors.success,
          PushStatusKind.permissionDenied ||
          PushStatusKind.notConfigured ||
          PushStatusKind.failed =>
            AppColors.danger,
          _ => isDark ? AppColors.textMutedDark : AppColors.textMutedLight,
        };

        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 12, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(icon, size: 15, color: color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  status.message,
                  style: TextStyle(fontSize: 11, height: 1.35, color: color),
                ),
              ),
              if (status.isProblem && PushStatusStore.retry != null)
                TextButton(
                  onPressed: () {
                    PushStatusStore.retry?.call();
                  },
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 28),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    'Qayta',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ThemeOptionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final ValueChanged<Offset?> onTap;
  final bool isDark;

  const _ThemeOptionTile({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    final accent = AppColors.accent(isDark);
    Offset? lastTapOrigin;

    return Expanded(
      child: Material(
        color: isSelected
            ? AppColors.accentSurface(isDark)
            : AppColors.inputSurface(isDark),
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: Builder(
          builder: (tileContext) => InkWell(
            onTapDown: (details) => lastTapOrigin = details.globalPosition,
            onTap: () {
              final origin =
                  lastTapOrigin ?? ThemeRevealScope.centerOf(tileContext);
              lastTapOrigin = null;
              onTap(origin);
            },
            customBorder: shape,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: isSelected
                      ? accent
                      : (isDark
                          ? AppColors.textSecondaryDark
                          : AppColors.textSecondaryLight),
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected
                        ? accent
                        : (isDark
                            ? AppColors.textPrimaryDark
                            : AppColors.textPrimaryLight),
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
