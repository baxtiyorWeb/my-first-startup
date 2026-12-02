import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';

class BlockedUser {
  final String id;
  final String name;
  final String handle;
  final String role;
  final String? avatarUrl;
  final DateTime? blockedAt;

  const BlockedUser({
    required this.id,
    required this.name,
    required this.handle,
    required this.role,
    this.avatarUrl,
    this.blockedAt,
  });

  String get cleanHandle => handle.replaceFirst('@', '').trim();
  String get formattedHandle => '@$cleanHandle';

  factory BlockedUser.fromJson(Map<String, dynamic> json) {
    final rawDate = json['blockedAt']?.toString();
    return BlockedUser(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Foydalanuvchi').toString(),
      handle: (json['handle'] ?? '').toString(),
      role: (json['role'] ?? 'A\'zo').toString(),
      avatarUrl: json['avatarUrl']?.toString(),
      blockedAt: rawDate != null ? DateTime.tryParse(rawDate) : null,
    );
  }
}

class NotificationPreferences {
  final bool pushEnabled;
  final bool notifyLikes;
  final bool notifyComments;
  final bool notifyFollows;
  final bool notifyShares;
  final bool notifyMentions;

  const NotificationPreferences({
    this.pushEnabled = true,
    this.notifyLikes = true,
    this.notifyComments = true,
    this.notifyFollows = true,
    this.notifyShares = true,
    this.notifyMentions = true,
  });

  factory NotificationPreferences.fromJson(Map<String, dynamic> json) {
    return NotificationPreferences(
      pushEnabled: json['pushEnabled'] as bool? ?? true,
      notifyLikes: json['notifyLikes'] as bool? ?? true,
      notifyComments: json['notifyComments'] as bool? ?? true,
      notifyFollows: json['notifyFollows'] as bool? ?? true,
      notifyShares: json['notifyShares'] as bool? ?? true,
      notifyMentions: json['notifyMentions'] as bool? ?? true,
    );
  }

  NotificationPreferences copyWith({
    bool? pushEnabled,
    bool? notifyLikes,
    bool? notifyComments,
    bool? notifyFollows,
    bool? notifyShares,
    bool? notifyMentions,
  }) {
    return NotificationPreferences(
      pushEnabled: pushEnabled ?? this.pushEnabled,
      notifyLikes: notifyLikes ?? this.notifyLikes,
      notifyComments: notifyComments ?? this.notifyComments,
      notifyFollows: notifyFollows ?? this.notifyFollows,
      notifyShares: notifyShares ?? this.notifyShares,
      notifyMentions: notifyMentions ?? this.notifyMentions,
    );
  }
}

class SettingsRepository {
  final ApiClient _apiClient;

  SettingsRepository({ApiClient? apiClient})
      : _apiClient = apiClient ?? ApiClient();

  Future<List<BlockedUser>> getBlockedUsers() async {
    final decoded = await _apiClient.get(ApiConstants.settingsBlocksEndpoint);
    final data = decoded['data'] as Map<String, dynamic>? ?? const {};
    final list = data['blockedUsers'] as List<dynamic>? ?? const [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(BlockedUser.fromJson)
        .toList(growable: false);
  }

  Future<void> unblockUser(String userId) async {
    final encoded = Uri.encodeQueryComponent(userId);
    await _apiClient.delete('${ApiConstants.settingsBlocksEndpoint}?userId=$encoded');
  }

  Future<NotificationPreferences> getNotificationPreferences() async {
    final decoded = await _apiClient.get(ApiConstants.settingsNotificationsEndpoint);
    final data = decoded['data'] as Map<String, dynamic>? ?? const {};
    final settings = data['settings'] as Map<String, dynamic>? ?? const {};
    return NotificationPreferences.fromJson(settings);
  }

  Future<NotificationPreferences> updateNotificationPreferences({
    bool? pushEnabled,
    bool? notifyLikes,
    bool? notifyComments,
    bool? notifyFollows,
    bool? notifyShares,
    bool? notifyMentions,
  }) async {
    final body = <String, dynamic>{};
    if (pushEnabled != null) body['pushEnabled'] = pushEnabled;
    if (notifyLikes != null) body['notifyLikes'] = notifyLikes;
    if (notifyComments != null) body['notifyComments'] = notifyComments;
    if (notifyFollows != null) body['notifyFollows'] = notifyFollows;
    if (notifyShares != null) body['notifyShares'] = notifyShares;
    if (notifyMentions != null) body['notifyMentions'] = notifyMentions;

    final decoded = await _apiClient.patch(
      ApiConstants.settingsNotificationsEndpoint,
      body: body,
    );
    final data = decoded['data'] as Map<String, dynamic>? ?? const {};
    final settings = data['settings'] as Map<String, dynamic>? ?? const {};
    return NotificationPreferences.fromJson(settings);
  }

  Future<String> exportUserDataJson() {
    return _apiClient.getRaw(ApiConstants.settingsExportEndpoint);
  }

  Future<ChatPreferences> getChatPreferences() async {
    final decoded = await _apiClient.get(ApiConstants.settingsChatEndpoint);
    final data = decoded['data'] as Map<String, dynamic>? ?? const {};
    final settings = data['settings'] as Map<String, dynamic>? ?? const {};
    return ChatPreferences.fromJson(settings);
  }

  Future<ChatPreferences> updateChatPreferences({
    String? dmPermission,
    String? callsPermission,
    bool? readReceipts,
    bool? typingIndicators,
    bool? showOnlineStatus,
    bool? soundEnabled,
    bool? enterToSend,
  }) async {
    final body = <String, dynamic>{};
    if (dmPermission != null) body['dmPermission'] = dmPermission;
    if (callsPermission != null) body['callsPermission'] = callsPermission;
    if (readReceipts != null) body['readReceipts'] = readReceipts;
    if (typingIndicators != null) body['typingIndicators'] = typingIndicators;
    if (showOnlineStatus != null) body['showOnlineStatus'] = showOnlineStatus;
    if (soundEnabled != null) body['soundEnabled'] = soundEnabled;
    if (enterToSend != null) body['enterToSend'] = enterToSend;

    final decoded = await _apiClient.patch(
      ApiConstants.settingsChatEndpoint,
      body: body,
    );
    final data = decoded['data'] as Map<String, dynamic>? ?? const {};
    final settings = data['settings'] as Map<String, dynamic>? ?? const {};
    return ChatPreferences.fromJson(settings);
  }
}

class ChatPreferences {
  final String dmPermission;
  final String callsPermission;
  final bool readReceipts;
  final bool typingIndicators;
  final bool showOnlineStatus;
  final bool soundEnabled;
  final bool enterToSend;

  const ChatPreferences({
    this.dmPermission = 'everyone',
    this.callsPermission = 'everyone',
    this.readReceipts = true,
    this.typingIndicators = true,
    this.showOnlineStatus = true,
    this.soundEnabled = true,
    this.enterToSend = true,
  });

  factory ChatPreferences.fromJson(Map<String, dynamic> json) {
    String parseScope(Object? value) {
      switch (value?.toString()) {
        case 'followed':
          return 'followed';
        case 'nobody':
          return 'nobody';
        default:
          return 'everyone';
      }
    }

    return ChatPreferences(
      dmPermission: parseScope(json['dmPermission']),
      callsPermission: parseScope(json['callsPermission']),
      readReceipts: json['readReceipts'] as bool? ?? true,
      typingIndicators: json['typingIndicators'] as bool? ?? true,
      showOnlineStatus: json['showOnlineStatus'] as bool? ?? true,
      soundEnabled: json['soundEnabled'] as bool? ?? true,
      enterToSend: json['enterToSend'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        'dmPermission': dmPermission,
        'callsPermission': callsPermission,
        'readReceipts': readReceipts,
        'typingIndicators': typingIndicators,
        'showOnlineStatus': showOnlineStatus,
        'soundEnabled': soundEnabled,
        'enterToSend': enterToSend,
      };

  ChatPreferences copyWith({
    String? dmPermission,
    String? callsPermission,
    bool? readReceipts,
    bool? typingIndicators,
    bool? showOnlineStatus,
    bool? soundEnabled,
    bool? enterToSend,
  }) {
    return ChatPreferences(
      dmPermission: dmPermission ?? this.dmPermission,
      callsPermission: callsPermission ?? this.callsPermission,
      readReceipts: readReceipts ?? this.readReceipts,
      typingIndicators: typingIndicators ?? this.typingIndicators,
      showOnlineStatus: showOnlineStatus ?? this.showOnlineStatus,
      soundEnabled: soundEnabled ?? this.soundEnabled,
      enterToSend: enterToSend ?? this.enterToSend,
    );
  }
}

/// Global cache + optimistic updater for real-time Chat Settings across Mobile.
class ChatPreferencesStore {
  ChatPreferencesStore._();

  static const String _cacheKey = 'geters_chat_preferences_v1';
  static final ValueNotifier<ChatPreferences> notifier =
      ValueNotifier<ChatPreferences>(const ChatPreferences());

  static Future<void> loadCached() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        notifier.value = ChatPreferences.fromJson(
          decoded.cast<String, dynamic>(),
        );
      }
    } catch (_) {
      // Cache read failures fall back cleanly to defaults.
    }
  }

  static Future<void> _persist(ChatPreferences value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cacheKey, jsonEncode(value.toJson()));
    } catch (_) {}
  }

  static Future<ChatPreferences> syncFromServer(
    SettingsRepository repository,
  ) async {
    final fresh = await repository.getChatPreferences();
    notifier.value = fresh;
    await _persist(fresh);
    return fresh;
  }

  static Future<ChatPreferences> update(
    SettingsRepository repository, {
    String? dmPermission,
    String? callsPermission,
    bool? readReceipts,
    bool? typingIndicators,
    bool? showOnlineStatus,
    bool? soundEnabled,
    bool? enterToSend,
  }) async {
    final previous = notifier.value;
    final optimistic = previous.copyWith(
      dmPermission: dmPermission,
      callsPermission: callsPermission,
      readReceipts: readReceipts,
      typingIndicators: typingIndicators,
      showOnlineStatus: showOnlineStatus,
      soundEnabled: soundEnabled,
      enterToSend: enterToSend,
    );
    notifier.value = optimistic;
    try {
      final persisted = await repository.updateChatPreferences(
        dmPermission: dmPermission,
        callsPermission: callsPermission,
        readReceipts: readReceipts,
        typingIndicators: typingIndicators,
        showOnlineStatus: showOnlineStatus,
        soundEnabled: soundEnabled,
        enterToSend: enterToSend,
      );
      notifier.value = persisted;
      await _persist(persisted);
      return persisted;
    } catch (_) {
      notifier.value = previous;
      rethrow;
    }
  }
}
