import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/cache/local_cache_store.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/token_store.dart';
import '../../feed/models/author.dart';
import '../../pricing/data/revenuecat_service.dart';
import '../../profile/models/user_profile.dart';

class YulemdoAuthConfig {
  final bool enabled;
  final bool configured;
  final String? clientId;
  final String redirectUri;
  final String authorizeUrl;

  const YulemdoAuthConfig({
    this.enabled = true,
    this.configured = false,
    this.clientId,
    this.redirectUri = 'https://www.geters.uz/api/auth/yulemdo/callback',
    this.authorizeUrl = 'https://yulemdo.uz/connect.html',
  });

  factory YulemdoAuthConfig.fromJson(Map<String, dynamic> json) {
    return YulemdoAuthConfig(
      enabled: json['enabled'] != false,
      configured: json['configured'] == true,
      clientId: json['clientId']?.toString(),
      redirectUri:
          json['redirectUri']?.toString() ??
          'https://www.geters.uz/api/auth/yulemdo/callback',
      authorizeUrl:
          json['authorizeUrl']?.toString() ?? 'https://yulemdo.uz/connect.html',
    );
  }
}

class AuthController extends ChangeNotifier {
  static const String _lastUserIdKey = 'geters_last_user_id';

  final ApiClient _apiClient;
  final LocalCacheStore _cacheStore;
  final TokenStore _tokenStore;
  final ValueNotifier<bool> _isAuthenticatedNotifier;
  bool _isAuthenticated;
  bool _isRestoringSession = false;
  bool _isBusy = false;
  bool _disposed = false;
  String? _errorMessage;
  String _locale = 'uz';
  Future<void> Function()? onBeforeLogout;

  UserProfile _currentUser = _guestProfile();

  static UserProfile _guestProfile() => UserProfile(
        id: 'guest',
        name: 'Foydalanuvchi',
        handle: 'user',
        role: 'Go-getter',
        bio: '',
        verified: false,
        intent: 'none',
        joinedDate: DateTime(2026, 1, 1),
        postsCount: 0,
        discussionsCount: 0,
        followersCount: 0,
        followingCount: 0,
      );

  AuthController({
    ApiClient? apiClient,
    LocalCacheStore? cacheStore,
    TokenStore? tokenStore,
    bool initialAuthenticated = false,
  })  : _apiClient = apiClient ?? ApiClient(),
        _cacheStore = cacheStore ?? LocalCacheStore(),
        _tokenStore = tokenStore ?? TokenStore(),
        _isAuthenticated = initialAuthenticated,
        _isAuthenticatedNotifier = ValueNotifier<bool>(initialAuthenticated) {
    _apiClient.onUnauthorized = _handleUnauthorized;
  }

  ApiClient get apiClient => _apiClient;
  LocalCacheStore get cacheStore => _cacheStore;
  String? get authToken => _apiClient.authToken;
  bool get isAuthenticated => _isAuthenticated;
  ValueListenable<bool> get isAuthenticatedListenable =>
      _isAuthenticatedNotifier;
  bool get isRestoringSession => _isRestoringSession;
  bool get isBusy => _isBusy;
  String? get errorMessage => _errorMessage;
  String get locale => _locale;
  UserProfile get currentUser => _currentUser;

  Author get currentAuthor => Author(
        id: _currentUser.id,
        name: _currentUser.name,
        handle: _currentUser.handle,
        role: _currentUser.role,
        avatarUrl: _currentUser.avatarUrl,
        verified: _currentUser.verified,
        intent: _currentUser.intent,
      );

  void _setAuthenticated(bool value) {
    _isAuthenticated = value;
    if (!_disposed && _isAuthenticatedNotifier.value != value) {
      _isAuthenticatedNotifier.value = value;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _persistSessionMeta(String? token, String? userId) async {
    // The JWT itself lives in the platform keystore; only the non-secret user id
    // is kept in SharedPreferences for cache scoping.
    if (token == null || token.isEmpty) {
      await _tokenStore.clear();
    } else {
      await _tokenStore.writeToken(token);
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      if (userId != null && userId.isNotEmpty) {
        await prefs.setString(_lastUserIdKey, userId);
      } else {
        await prefs.remove(_lastUserIdKey);
      }
    } catch (_) {}
  }

  Future<({String? token, String? userId})> _readStoredMeta() async {
    final tokenFuture = _tokenStore.readToken();
    final prefsFuture = SharedPreferences.getInstance().then<SharedPreferences?>(
      (p) => p,
      onError: (_) => null,
    );
    final results = await Future.wait<dynamic>([tokenFuture, prefsFuture]);
    final token = results[0] as String?;
    final prefs = results[1] as SharedPreferences?;
    String? userId;
    try {
      userId = prefs?.getString(_lastUserIdKey);
    } catch (_) {}
    return (token: token, userId: userId);
  }

  Future<void> _cacheUserProfile(UserProfile profile) async {
    _cacheStore.setUserScope(profile.id);
    await _cacheStore.writeJson(
      'auth_profile',
      {
        'id': profile.id,
        'name': profile.name,
        'handle': profile.handle,
        'role': profile.role,
        'bio': profile.bio,
        'avatarUrl': profile.avatarUrl,
        'coverPhotoUrl': profile.coverPhotoUrl,
        'location': profile.location,
        'website': profile.website,
        'verified': profile.verified,
        'intent': profile.intent,
        'createdAt': profile.joinedDate.toIso8601String(),
        'postsCount': profile.postsCount,
        'discussionsCount': profile.discussionsCount,
        'followersCount': profile.followersCount,
        'followingCount': profile.followingCount,
        'isPrivate': profile.isPrivate,
        'dmPermission': profile.dmPermission,
        'showOnlineStatus': profile.showOnlineStatus,
        'twoFactorEnabled': profile.twoFactorEnabled,
      },
      ttl: const Duration(hours: 24),
    );
  }

  void _handleUnauthorized() {
    if (!_isAuthenticated && _apiClient.authToken == null) return;
    final prevUserId = _currentUser.id;
    _apiClient.setAuthToken(null);
    _persistSessionMeta(null, null);
    _cacheStore.clearUserScope(prevUserId);
    _cacheStore.setUserScope('guest');
    _currentUser = _guestProfile();
    _setAuthenticated(false);
    _notify();
  }

  void setLocale(String locale) {
    if (_locale == locale) return;
    _locale = locale;
    _notify();
  }

  Future<bool> restoreSession() async {
    _isRestoringSession = true;
    var notifiedState = false;
    final prevAuth = _isAuthenticated;
    final prevUserId = _currentUser.id;

    try {
      final stored = await _readStoredMeta();
      final token = _apiClient.authToken ?? stored.token;
      if (token != null && token.isNotEmpty) {
        _apiClient.setAuthToken(token);
      }

      if (_apiClient.authToken == null || _apiClient.authToken!.isEmpty) {
        _setAuthenticated(false);
        return false;
      }

      if (stored.userId != null && stored.userId!.isNotEmpty) {
        _cacheStore.setUserScope(stored.userId);
        final cached =
            await _cacheStore.readJson('auth_profile', allowStale: true);
        if (cached != null && cached.data is Map<String, dynamic>) {
          _currentUser =
              UserProfile.fromJson(cached.data as Map<String, dynamic>);
          _setAuthenticated(true);
          _notify();
          notifiedState = true;
        }
      }

      final decoded = await _apiClient.get(ApiConstants.authSessionEndpoint);
      final data = decoded['data'] as Map<String, dynamic>? ?? const {};
      final isAuth = data['isAuthenticated'] as bool? ?? false;
      if (isAuth && data['user'] is Map<String, dynamic>) {
        _currentUser =
            UserProfile.fromJson(data['user'] as Map<String, dynamic>);
        _setAuthenticated(true);
        if (stored.token != _apiClient.authToken ||
            stored.userId != _currentUser.id) {
          await _persistSessionMeta(_apiClient.authToken, _currentUser.id);
        }
        await _cacheUserProfile(_currentUser);
        return true;
      }

      await _persistSessionMeta(null, null);
      _apiClient.setAuthToken(null);
      _setAuthenticated(false);
      return false;
    } catch (e) {
      if (isConnectivityFailure(e) && _isAuthenticated) {
        return true;
      }
      return false;
    } finally {
      _isRestoringSession = false;
      if (!notifiedState ||
          prevAuth != _isAuthenticated ||
          prevUserId != _currentUser.id) {
        _notify();
      }
    }
  }

  Future<bool> loginWithGoogleIdToken(
    String idToken, {
    String platform = 'android',
  }) async {
    _isBusy = true;
    _errorMessage = null;
    _notify();

    try {
      final decoded = await _apiClient.post(
        ApiConstants.authGoogleVerifyEndpoint,
        body: {
          'idToken': idToken,
          'platform': platform,
        },
      );
      final data = decoded['data'] as Map<String, dynamic>? ?? const {};
      final token = data['token'] as String?;
      if (token == null || token.isEmpty) {
        throw const ApiException('Server autentifikatsiya tokenini qaytarmadi');
      }
      _apiClient.setAuthToken(token);
      if (data['user'] is Map<String, dynamic>) {
        _currentUser =
            UserProfile.fromJson(data['user'] as Map<String, dynamic>);
        await _cacheUserProfile(_currentUser);
      }
      await _persistSessionMeta(token, _currentUser.id);
      _setAuthenticated(true);
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isBusy = false;
      _notify();
    }
  }

  Future<YulemdoAuthConfig> fetchYulemdoConfig() async {
    try {
      final decoded = await _apiClient.get(ApiConstants.authProvidersEndpoint);
      final data = decoded['data'] as Map<String, dynamic>? ?? const {};
      final raw = data['yulemdo'];
      if (raw is Map<String, dynamic>) {
        return YulemdoAuthConfig.fromJson(raw);
      }
      if (raw is Map) {
        return YulemdoAuthConfig.fromJson(raw.cast<String, dynamic>());
      }
    } catch (_) {
      // If offline or unconfigured, keep Yulemdo disabled gracefully.
    }
    return const YulemdoAuthConfig();
  }

  Future<bool> loginWithYulemdoCode(
    String code, {
    String? redirectUri,
    String platform = 'android',
  }) async {
    _isBusy = true;
    _errorMessage = null;
    _notify();

    try {
      final decoded = await _apiClient.post(
        ApiConstants.authYulemdoEndpoint,
        body: {
          'code': code,
          if (redirectUri != null && redirectUri.isNotEmpty)
            'redirectUri': redirectUri,
          'platform': platform,
        },
      );
      final data = decoded['data'] as Map<String, dynamic>? ?? const {};
      final token = data['token'] as String?;
      if (token == null || token.isEmpty) {
        throw const ApiException('Server autentifikatsiya tokenini qaytarmadi');
      }
      _apiClient.setAuthToken(token);
      if (data['user'] is Map<String, dynamic>) {
        _currentUser = UserProfile.fromJson(
          data['user'] as Map<String, dynamic>,
        );
        await _cacheUserProfile(_currentUser);
      }
      await _persistSessionMeta(token, _currentUser.id);
      _setAuthenticated(true);
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isBusy = false;
      _notify();
    }
  }

  Future<void> updateProfile({
    String? name,
    String? handle,
    String? role,
    String? bio,
    String? location,
    String? website,
    String? intent,
    bool? isPrivate,
    String? dmPermission,
    bool? showOnlineStatus,
    bool? twoFactorEnabled,
  }) async {
    final payload = <String, dynamic>{
      'name': ?name,
      'handle': ?handle,
      'role': ?role,
      'bio': ?bio,
      'location': ?location,
      'website': ?website,
      'intent': ?intent,
      'isPrivate': ?isPrivate,
      'dmPermission': ?dmPermission,
      'showOnlineStatus': ?showOnlineStatus,
      'twoFactorEnabled': ?twoFactorEnabled,
    };

    final decoded =
        await _apiClient.patch(ApiConstants.currentUserEndpoint, body: payload);
    if (decoded['data'] is Map<String, dynamic>) {
      _currentUser =
          UserProfile.fromJson(decoded['data'] as Map<String, dynamic>);
      await _cacheUserProfile(_currentUser);
      _notify();
    }
  }

  /// Hisobni butunlay o'chiradi (Play Store "Account deletion" talabi).
  /// Muvaffaqiyatli bo'lsa sessiya tozalanadi va foydalanuvchi mehmon holatiga
  /// qaytadi. Xatolik yuz bersa, xabar `ApiException` sifatida qaytadi.
  Future<void> deleteAccount() async {
    await _apiClient.delete(ApiConstants.accountEndpoint);
    await logout();
  }

  Future<void> logout() async {
    final prevUserId = _currentUser.id;
    try {
      await onBeforeLogout?.call();
    } catch (_) {}
    try {
      await _apiClient.post(ApiConstants.authLogoutEndpoint);
    } catch (_) {}
    await RevenueCatService.logOut();
    await _persistSessionMeta(null, null);
    await _cacheStore.clearUserScope(prevUserId);
    _cacheStore.setUserScope('guest');
    _apiClient.setAuthToken(null);
    _currentUser = _guestProfile();
    _setAuthenticated(false);
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _apiClient.close();
    _isAuthenticatedNotifier.dispose();
    super.dispose();
  }
}
