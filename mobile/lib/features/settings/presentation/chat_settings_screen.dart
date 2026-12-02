import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/data/auth_controller.dart';
import '../data/settings_repository.dart';

/// Real, backend-backed Chat & Call Settings screen.
class ChatSettingsScreen extends StatefulWidget {
  final SettingsRepository? repository;
  final ApiClient? apiClient;
  final AuthController? authController;

  const ChatSettingsScreen({
    super.key,
    this.repository,
    this.apiClient,
    this.authController,
  });

  @override
  State<ChatSettingsScreen> createState() => _ChatSettingsScreenState();
}

class _ChatSettingsScreenState extends State<ChatSettingsScreen> {
  late final SettingsRepository _repository;
  bool _loading = true;
  final Set<String> _inFlight = {};

  @override
  void initState() {
    super.initState();
    _repository =
        widget.repository ??
        SettingsRepository(
          apiClient: widget.apiClient ?? widget.authController?.apiClient,
        );
    _syncSettings();
  }

  Future<void> _syncSettings() async {
    await ChatPreferencesStore.loadCached();
    try {
      await ChatPreferencesStore.syncFromServer(_repository);
    } catch (_) {
      // Cached values remain visible if offline.
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _updatePref(
    String key, {
    String? dmPermission,
    String? callsPermission,
    bool? readReceipts,
    bool? typingIndicators,
    bool? showOnlineStatus,
    bool? soundEnabled,
    bool? enterToSend,
  }) async {
    if (_inFlight.contains(key)) return;
    HapticFeedback.selectionClick();
    setState(() => _inFlight.add(key));
    try {
      await ChatPreferencesStore.update(
        _repository,
        dmPermission: dmPermission,
        callsPermission: callsPermission,
        readReceipts: readReceipts,
        typingIndicators: typingIndicators,
        showOnlineStatus: showOnlineStatus,
        soundEnabled: soundEnabled,
        enterToSend: enterToSend,
      );
      if (showOnlineStatus != null && widget.authController != null) {
        try {
          await widget.authController!.restoreSession();
        } catch (_) {}
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              e.toString().isNotEmpty
                  ? e.toString()
                  : 'Chat sozlamasini saqlab bo\'lmadi',
            ),
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.dangerSurface,
          ),
        );
    } finally {
      if (mounted) {
        setState(() => _inFlight.remove(key));
      } else {
        _inFlight.remove(key);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hairlineColor = AppColors.hairline(isDark);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 4,
        title: const Text(
          'Chat sozlamalari',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
      ),
      body: ValueListenableBuilder<ChatPreferences>(
        valueListenable: ChatPreferencesStore.notifier,
        builder: (context, prefs, _) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              if (_loading)
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: LinearProgressIndicator(minHeight: 2),
                ),
              _sectionTitle('Maxfiylik va ruxsatlar', isDark),
              const SizedBox(height: 8),
              _dividedCard(isDark, hairlineColor, [
                _ScopeSelectorTile(
                  isDark: isDark,
                  icon: Icons.chat_bubble_outline_rounded,
                  title: 'Kim shaxsiy xabar yoza oladi',
                  subtitle: 'Yangi suhbat boshlash huquqi backendda tekshiriladi',
                  value: prefs.dmPermission,
                  onChanged: (v) => _updatePref('dmPermission', dmPermission: v),
                ),
                if (ApiConstants.callsEnabled)
                  _ScopeSelectorTile(
                    isDark: isDark,
                    icon: Icons.call_outlined,
                    title: 'Kim audio/video qo\'ng\'iroq qila oladi',
                    subtitle: 'Qo\'ng\'iroqlar uchun maksimal limit: 1 daqiqa',
                    value: prefs.callsPermission,
                    onChanged: (v) =>
                        _updatePref('callsPermission', callsPermission: v),
                  ),
              ]),
              const SizedBox(height: 20),
              _sectionTitle('Real-vaqt indikatorlari', isDark),
              const SizedBox(height: 8),
              _dividedCard(isDark, hairlineColor, [
                _switchTile(
                  value: prefs.readReceipts,
                  title: 'O\'qilganlik belgisi',
                  subtitle:
                      'O\'chirsangiz, boshqalar xabarni o\'qiganingizni ko\'rmaydi',
                  onChanged: (v) => _updatePref('readReceipts', readReceipts: v),
                ),
                _switchTile(
                  value: prefs.typingIndicators,
                  title: 'Yozayotganlik holati',
                  subtitle: '“Yozmoqda...” bildirishnomasini yuborish va ko\'rish',
                  onChanged: (v) =>
                      _updatePref('typingIndicators', typingIndicators: v),
                ),
                _switchTile(
                  value: prefs.showOnlineStatus,
                  title: 'Onlayn holatni ko\'rsatish',
                  subtitle: 'Chatlarda faollik nuqtasi ko\'rinadi',
                  onChanged: (v) =>
                      _updatePref('showOnlineStatus', showOnlineStatus: v),
                ),
              ]),
              const SizedBox(height: 20),
              _sectionTitle('Xabar yuborish va tovush', isDark),
              const SizedBox(height: 8),
              _dividedCard(isDark, hairlineColor, [
                _switchTile(
                  value: prefs.enterToSend,
                  title: 'Enter tugmasi bilan yuborish',
                  subtitle: 'Klaviaturadagi Yuborish/Enter xabarni darhol jo\'natadi',
                  onChanged: (v) => _updatePref('enterToSend', enterToSend: v),
                ),
                _switchTile(
                  value: prefs.soundEnabled,
                  title: 'Chat tovushlari',
                  subtitle: 'Yangi xabar va qo\'ng\'iroq bildirishnoma ovozlari',
                  onChanged: (v) => _updatePref('soundEnabled', soundEnabled: v),
                ),
              ]),
            ],
          );
        },
      ),
    );
  }

  Widget _sectionTitle(String title, bool isDark) {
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

  Widget _dividedCard(bool isDark, Color hairlineColor, List<Widget> items) {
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
    return Material(
      color: AppColors.cardSurface(isDark),
      borderRadius: BorderRadius.circular(AppTheme.radiusCard),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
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
}

class _ScopeSelectorTile extends StatelessWidget {
  final bool isDark;
  final IconData icon;
  final String title;
  final String subtitle;
  final String value;
  final ValueChanged<String> onChanged;

  const _ScopeSelectorTile({
    required this.isDark,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  static const _options = [
    ('everyone', 'Hamma'),
    ('followed', 'Obunalar'),
    ('nobody', 'Hech kim'),
  ];

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accent(isDark);
    final muted = isDark ? AppColors.textMutedDark : AppColors.textMutedLight;
    final pillBg = AppColors.inputSurface(isDark);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 19, color: muted),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 11.5, color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          Row(
            children: _options.map((option) {
              final selected = value == option.$1;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    right: option.$1 == 'nobody' ? 0 : 8,
                  ),
                  child: GestureDetector(
                    onTap: () {
                      if (!selected) onChanged(option.$1);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      curve: Curves.easeOutCubic,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: selected
                            ? accent.withValues(alpha: 0.16)
                            : pillBg,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        option.$2,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w600,
                          color: selected
                              ? accent
                              : (isDark
                                  ? AppColors.textSecondaryDark
                                  : AppColors.textSecondaryLight),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(growable: false),
          ),
        ],
      ),
    );
  }
}
