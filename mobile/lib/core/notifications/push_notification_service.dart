import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import '../constants/api_constants.dart';
import '../navigation/deep_link_router.dart';
import '../network/api_client.dart';

/// Handles Firebase Messaging initialization, device token registration/cleanup
/// against `/api/notifications/devices`, and foreground/tap routing.
///
/// Degrades gracefully when Firebase native config (`google-services.json` or
/// `GoogleService-Info.plist`) is absent, such as local dev or headless tests.
class PushNotificationService {
  final ApiClient _apiClient;
  final bool Function() _isAuthenticated;
  final ValueChanged<AppDeepLinkTarget> _onNotificationTarget;
  final void Function(String title, String body, AppDeepLinkTarget? target)?
      _onForegroundMessage;

  bool _firebaseInitAttempted = false;
  bool _firebaseReady = false;
  bool _listenersAttached = false;
  bool _permissionRequested = false;
  bool _initialMessageChecked = false;
  String? _registeredToken;

  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<RemoteMessage>? _openedAppSub;

  PushNotificationService({
    required this._apiClient,
    required this._isAuthenticated,
    required this._onNotificationTarget,
    this._onForegroundMessage,
  });

  Future<bool> _ensureFirebaseReady() async {
    if (_firebaseInitAttempted) return _firebaseReady;
    _firebaseInitAttempted = true;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      _firebaseReady = Firebase.apps.isNotEmpty;
    } catch (_) {
      _firebaseReady = false;
    }
    return _firebaseReady;
  }

  String get _platformName =>
      defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';

  Future<void> syncRegistration() async {
    if (!_isAuthenticated()) return;
    if (!await _ensureFirebaseReady()) return;

    _attachListenersOnce();

    if (!_permissionRequested) {
      _permissionRequested = true;
      try {
        await FirebaseMessaging.instance.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
      } catch (_) {}
    }

    if (!_initialMessageChecked) {
      _initialMessageChecked = true;
      try {
        final initialMessage =
            await FirebaseMessaging.instance.getInitialMessage();
        if (initialMessage != null) {
          final target = AppDeepLinkParser.fromPushData(initialMessage.data);
          if (target != null) {
            _onNotificationTarget(target);
          }
        }
      } catch (_) {}
    }

    try {
      await FirebaseMessaging.instance.register();
    } catch (_) {}
  }

  void _attachListenersOnce() {
    if (_listenersAttached) return;
    _listenersAttached = true;

    try {
      _tokenRefreshSub = FirebaseMessaging.instance.onRegistered.listen(
        (newToken) {
          if (_isAuthenticated() &&
              newToken.isNotEmpty &&
              newToken != _registeredToken) {
            unawaited(_registerToken(newToken));
          }
        },
        onError: (_) {},
      );

      _foregroundSub = FirebaseMessaging.onMessage.listen(
        (message) {
          final title =
              message.notification?.title ??
              message.data['title']?.toString() ??
              'Geters';
          final body =
              message.notification?.body ??
              message.data['body']?.toString() ??
              '';
          final target = AppDeepLinkParser.fromPushData(message.data);
          _onForegroundMessage?.call(title, body, target);
        },
        onError: (_) {},
      );

      _openedAppSub = FirebaseMessaging.onMessageOpenedApp.listen(
        (message) {
          final target = AppDeepLinkParser.fromPushData(message.data);
          if (target != null) {
            _onNotificationTarget(target);
          }
        },
        onError: (_) {},
      );
    } catch (_) {}
  }

  Future<void> _registerToken(String token) async {
    if (!_isAuthenticated()) return;
    try {
      await _apiClient.post(
        ApiConstants.notificationDevicesEndpoint,
        body: {
          'token': token,
          'platform': _platformName,
        },
      );
      _registeredToken = token;
    } catch (_) {}
  }

  /// Removes this device token while the session token is still valid so
  /// logged-out accounts stop receiving push notifications on this phone.
  Future<void> unregisterOnLogout() async {
    final token = _registeredToken;
    _registeredToken = null;
    if (token == null || token.isEmpty || !_isAuthenticated()) return;

    try {
      final encoded = Uri.encodeQueryComponent(token);
      await _apiClient.delete(
        '${ApiConstants.notificationDevicesEndpoint}?token=$encoded',
        timeout: const Duration(seconds: 4),
      );
    } catch (_) {}
  }

  void dispose() {
    _tokenRefreshSub?.cancel();
    _foregroundSub?.cancel();
    _openedAppSub?.cancel();
    _tokenRefreshSub = null;
    _foregroundSub = null;
    _openedAppSub = null;
  }
}
