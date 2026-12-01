import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../constants/api_constants.dart';
import '../navigation/deep_link_router.dart';
import '../network/api_client.dart';
import 'push_status.dart';

/// Handles Firebase Messaging initialization, device token registration/cleanup
/// against `/api/notifications/devices`, and foreground/tap routing.
///
/// Degrades gracefully when Firebase native config (`google-services.json` or
/// `GoogleService-Info.plist`) is absent, such as local dev or headless tests —
/// but the failure is never silent: it is logged in debug builds and published
/// to [PushStatusStore] so Settings can show the real state to the user.
class PushNotificationService {
  static const String _logTag = '[push]';

  final ApiClient _apiClient;
  final bool Function() _isAuthenticated;
  final ValueChanged<AppDeepLinkTarget> _onNotificationTarget;
  final void Function(String title, String body, AppDeepLinkTarget? target)?
  _onForegroundMessage;
  final void Function(Map<String, dynamic> data)? _onCallData;

  bool _firebaseInitAttempted = false;
  bool _firebaseReady = false;
  bool _listenersAttached = false;
  bool _permissionRequested = false;
  bool _permissionDenied = false;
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
    this._onCallData,
  }) {
    PushStatusStore.retry = syncRegistration;
  }

  void _log(String message) {
    if (!kReleaseMode) debugPrint('$_logTag $message');
  }

  Future<bool> _ensureFirebaseReady() async {
    if (_firebaseInitAttempted) return _firebaseReady;
    _firebaseInitAttempted = true;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      _firebaseReady = Firebase.apps.isNotEmpty;
      if (!_firebaseReady) {
        _log('Firebase initializeApp returned no apps');
      }
    } catch (error) {
      _firebaseReady = false;
      _log('Firebase initializeApp failed: $error');
    }
    return _firebaseReady;
  }

  String get _platformName =>
      defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';

  /// Call invitations carry only opaque IDs; the app fetches authoritative
  /// state from the backend before showing anything.
  bool _isCallData(Map<String, dynamic> data) =>
      data['type']?.toString() == 'call' ||
      data['event']?.toString() == 'incoming_call';

  Future<void> syncRegistration() async {
    if (!_isAuthenticated()) return;
    PushStatusStore.set(const PushStatus(PushStatusKind.checking));

    if (!await _ensureFirebaseReady()) {
      PushStatusStore.set(const PushStatus(PushStatusKind.notConfigured));
      return;
    }

    _attachListenersOnce();

    if (!_permissionRequested) {
      _permissionRequested = true;
      try {
        final settings = await FirebaseMessaging.instance.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
        _permissionDenied =
            settings.authorizationStatus == AuthorizationStatus.denied;
      } catch (error) {
        _log('requestPermission failed: $error');
      }
    } else {
      // Foydalanuvchi ruxsatni tizim sozlamalaridan keyin yoqqan bo'lishi mumkin:
      // "Qayta" bosilganda eski holatni takrorlamay, qaytadan o'qiymiz.
      try {
        final settings = await FirebaseMessaging.instance
            .getNotificationSettings();
        _permissionDenied =
            settings.authorizationStatus == AuthorizationStatus.denied;
      } catch (error) {
        _log('getNotificationSettings failed: $error');
      }
    }

    if (_permissionDenied) {
      PushStatusStore.set(const PushStatus(PushStatusKind.permissionDenied));
      return;
    }

    if (!_initialMessageChecked) {
      _initialMessageChecked = true;
      try {
        final initialMessage = await FirebaseMessaging.instance
            .getInitialMessage();
        if (initialMessage != null) {
          if (_isCallData(initialMessage.data)) {
            _onCallData?.call(initialMessage.data);
          } else {
            final target = AppDeepLinkParser.fromPushData(initialMessage.data);
            if (target != null) {
              _onNotificationTarget(target);
            }
          }
        }
      } catch (error) {
        _log('getInitialMessage failed: $error');
      }
    }

    try {
      await FirebaseMessaging.instance.register();
      if (_registeredToken != null &&
          PushStatusStore.notifier.value.kind == PushStatusKind.checking) {
        PushStatusStore.set(const PushStatus(PushStatusKind.ready));
      }
    } catch (error) {
      _log('register failed: $error');
      PushStatusStore.set(
        PushStatus(
          PushStatusKind.failed,
          detail: 'Firebase tokeni olinmadi. Qayta urinib ko\'ring.',
        ),
      );
    }
  }

  void _attachListenersOnce() {
    if (_listenersAttached) return;
    _listenersAttached = true;

    try {
      _tokenRefreshSub = FirebaseMessaging.instance.onRegistered.listen((
        newToken,
      ) {
        if (_isAuthenticated() && newToken.isNotEmpty) {
          if (newToken == _registeredToken) {
            PushStatusStore.set(const PushStatus(PushStatusKind.ready));
          } else {
            unawaited(_registerToken(newToken));
          }
        }
      }, onError: (Object error) => _log('onRegistered error: $error'));

      _foregroundSub = FirebaseMessaging.onMessage.listen((message) {
        if (_isCallData(message.data)) {
          _onCallData?.call(message.data);
          return;
        }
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
      }, onError: (Object error) => _log('onMessage error: $error'));

      _openedAppSub = FirebaseMessaging.onMessageOpenedApp.listen((message) {
        if (_isCallData(message.data)) {
          _onCallData?.call(message.data);
          return;
        }
        final target = AppDeepLinkParser.fromPushData(message.data);
        if (target != null) {
          _onNotificationTarget(target);
        }
      }, onError: (Object error) => _log('onMessageOpenedApp error: $error'));
    } catch (error) {
      _log('listener attach failed: $error');
    }
  }

  Future<void> _registerToken(String token) async {
    if (!_isAuthenticated()) return;
    try {
      await _apiClient.post(
        ApiConstants.notificationDevicesEndpoint,
        body: {'token': token, 'platform': _platformName},
      );
      _registeredToken = token;
      PushStatusStore.set(const PushStatus(PushStatusKind.ready));
      _log('device token registered');
    } catch (error) {
      _log('device token registration failed: $error');
      PushStatusStore.set(
        PushStatus(
          PushStatusKind.failed,
          detail: 'Qurilma tokeni serverga yuborilmadi. Qayta urinib ko\'ring.',
        ),
      );
    }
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
    } catch (error) {
      _log('device token unregister failed: $error');
    }
  }

  void dispose() {
    _tokenRefreshSub?.cancel();
    _foregroundSub?.cancel();
    _openedAppSub?.cancel();
    _tokenRefreshSub = null;
    _foregroundSub = null;
    _openedAppSub = null;
    PushStatusStore.clearRetry();
  }
}
