import 'package:flutter/foundation.dart';

abstract class ApiConstants {
  /// Build vaqtida beriladi:
  ///   flutter run  --dart-define-from-file=config/dev-android.json
  ///   flutter build appbundle --release --dart-define-from-file=config/prod.json
  static const String _configuredBaseUrl =
      String.fromEnvironment('API_BASE_URL');

  static const String _developmentBaseUrl = 'https://www.geters.uz/api';

  /// Debug build konfiguratsiyasiz lokal API'dan foydalanadi.
  static const String baseUrl =
      _configuredBaseUrl == '' ? _developmentBaseUrl : _configuredBaseUrl;

  static bool get isConfigured => _configuredBaseUrl != '';

  /// Qo'ng'iroqlar hozircha vaqtincha o'chirilgan; yoqish uchun:
  /// `--dart-define=ENABLE_CALLS=true` bilan build qiling.
  static const bool callsEnabled = bool.fromEnvironment(
    'ENABLE_CALLS',
    defaultValue: false,
  );

  /// Release build API manzilisiz chiqmasligi kerak: aks holda ilova
  /// foydalanuvchi qurilmasining o'ziga so'rov yuboradi.
  static void assertConfiguredForRelease() {
    if (!kReleaseMode || isConfigured) return;
    throw StateError(
      'API_BASE_URL berilmagan. Release build uchun:\n'
      '  flutter build appbundle --release '
      '--dart-define-from-file=config/prod.json\n'
      'yoki mobil papkadagi scripts/build_release.sh dan foydalaning.',
    );
  }

  static const String postsEndpoint = '/posts';
  static const String postsCategoriesEndpoint = '/posts/categories';
  static const String shortsEndpoint = '/shorts';
  static const String bookmarksEndpoint = '/bookmarks';
  static const String actionsSyncEndpoint = '/actions/sync';
  static const String commentsEndpoint = '/comments';
  static const String uploadEndpoint = '/upload';
  static const String uploadPolicyEndpoint = '/upload/policy';
  static const String uploadPresignEndpoint = '/upload/presign';
  static const String uploadCompleteEndpoint = '/upload/complete';
  static const String authSessionEndpoint = '/auth/session';
  static const String authGoogleVerifyEndpoint = '/auth/google/verify';
  static const String authProvidersEndpoint = '/auth/providers';
  static const String authYulemdoEndpoint = '/auth/yulemdo';
  static const String authLogoutEndpoint = '/auth/logout';
  static const String notificationsEndpoint = '/notifications';
  static const String usersEndpoint = '/users';
  static const String currentUserEndpoint = '/users/me';

  /// Huquqiy sahifalar (Play Store talablari). Sayt domeni API bazasidan
  /// olinadi: `.../api` qismini olib tashlaymiz.
  static String get webBaseUrl {
    final base = baseUrl;
    return base.endsWith('/api') ? base.substring(0, base.length - 4) : base;
  }

  static String get privacyPolicyUrl => '$webBaseUrl/en/privacy';
  static String get termsUrl => '$webBaseUrl/en/terms';
  static String get childSafetyUrl => '$webBaseUrl/en/child-safety';
  static String get accountDeleteUrl => '$webBaseUrl/en/account/delete';
  static String postUrl(String postId) => '$webBaseUrl/dashboard/posts/$postId';
  static String profileUrl(String cleanHandle) =>
      '$webBaseUrl/profile/${cleanHandle.replaceFirst('@', '')}';
  static const String supportEmail = 'getersuz@gmail.com';
  static const String settingsBlocksEndpoint = '/settings/blocks';
  static const String settingsExportEndpoint = '/settings/export';
  static const String settingsNotificationsEndpoint = '/settings/notifications';
  static const String settingsChatEndpoint = '/settings/chat';
  static const String notificationDevicesEndpoint = '/notifications/devices';
  static const String pricingEndpoint = '/pricing';
  static const String subscriptionCheckoutEndpoint = '/subscriptions/checkout';
  static const String subscriptionCancelEndpoint = '/subscriptions/cancel';
  static const String subscriptionGooglePlaySyncEndpoint =
      '/subscriptions/google-play/sync';
  static const String reportsEndpoint = '/reports';
  static const String accountEndpoint = '/settings/account';
  static const String communityEndpoint = '/community';
  static const String communityMessagesEndpoint = '/community/messages';
  static const String communityStreamEndpoint = '/community/stream';
  static const String tagsEndpoint = '/tags';
  static const String tagsSuggestEndpoint = '/tags/suggest';
  static const String tagsTrendingEndpoint = '/tags/trending';
}