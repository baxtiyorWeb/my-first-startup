import 'dart:async';
import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';

enum AppDeepLinkRoute {
  post,
  profile,
  messages,
  community,
  notifications,
  pricing,
  shorts,
  feed,
  yulemdoCallback,
}

class AppDeepLinkTarget {
  final AppDeepLinkRoute route;
  final String? postId;
  final String? handle;
  final String? conversationId;
  final String? code;
  final String? state;
  final String? error;
  final Uri? rawUri;

  const AppDeepLinkTarget({
    required this.route,
    this.postId,
    this.handle,
    this.conversationId,
    this.code,
    this.state,
    this.error,
    this.rawUri,
  });

  factory AppDeepLinkTarget.post(String postId, {Uri? rawUri}) =>
      AppDeepLinkTarget(
        route: AppDeepLinkRoute.post,
        postId: postId,
        rawUri: rawUri,
      );

  factory AppDeepLinkTarget.profile(String handle, {Uri? rawUri}) =>
      AppDeepLinkTarget(
        route: AppDeepLinkRoute.profile,
        handle: handle,
        rawUri: rawUri,
      );

  factory AppDeepLinkTarget.messages({String? conversationId, Uri? rawUri}) =>
      AppDeepLinkTarget(
        route: AppDeepLinkRoute.messages,
        conversationId: conversationId,
        rawUri: rawUri,
      );

  factory AppDeepLinkTarget.community({Uri? rawUri}) => AppDeepLinkTarget(
        route: AppDeepLinkRoute.community,
        rawUri: rawUri,
      );

  factory AppDeepLinkTarget.notifications({Uri? rawUri}) => AppDeepLinkTarget(
        route: AppDeepLinkRoute.notifications,
        rawUri: rawUri,
      );

  factory AppDeepLinkTarget.pricing({Uri? rawUri}) => AppDeepLinkTarget(
        route: AppDeepLinkRoute.pricing,
        rawUri: rawUri,
      );

  factory AppDeepLinkTarget.shorts({Uri? rawUri}) => AppDeepLinkTarget(
        route: AppDeepLinkRoute.shorts,
        rawUri: rawUri,
      );

  factory AppDeepLinkTarget.feed({Uri? rawUri}) => AppDeepLinkTarget(
        route: AppDeepLinkRoute.feed,
        rawUri: rawUri,
      );

  factory AppDeepLinkTarget.yulemdoCallback({
    String? code,
    String? state,
    String? error,
    Uri? rawUri,
  }) =>
      AppDeepLinkTarget(
        route: AppDeepLinkRoute.yulemdoCallback,
        code: code,
        state: state,
        error: error,
        rawUri: rawUri,
      );
}

/// Parses relative app paths, Universal/App Links (`https://www.geters.uz/...`),
/// legacy `thegogetters.uz` links, custom `geters://` URIs, and FCM payloads.
class AppDeepLinkParser {
  static const Set<String> _allowedHosts = {
    'geters.uz',
    'www.geters.uz',
    'thegogetters.uz',
    'www.thegogetters.uz',
  };

  static const Set<String> _localePrefixes = {'uz', 'ru', 'en'};

  static AppDeepLinkTarget? parse(String? raw) {
    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) return null;

    final Uri uri;
    try {
      uri = Uri.parse(trimmed);
    } catch (_) {
      return null;
    }

    final scheme = uri.scheme.toLowerCase();
    final List<String> segments;

    if (scheme == 'geters') {
      final host = uri.host.trim();
      final rawSegs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if (host.isNotEmpty && !_allowedHosts.contains(host.toLowerCase())) {
        segments = [host, ...rawSegs];
      } else {
        segments = rawSegs;
      }
    } else if (scheme == 'http' || scheme == 'https') {
      final host = uri.host.toLowerCase();
      if (!_allowedHosts.contains(host)) return null;
      segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    } else if (!uri.hasScheme) {
      segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    } else {
      return null;
    }

    var idx = 0;
    if (idx < segments.length &&
        _localePrefixes.contains(segments[idx].toLowerCase())) {
      idx++;
    }
    if (idx < segments.length &&
        segments[idx].toLowerCase() == 'dashboard') {
      idx++;
    }

    final remaining = segments.sublist(idx);
    if (remaining.isEmpty) {
      return AppDeepLinkTarget.feed(rawUri: uri);
    }

    final head = remaining.first.toLowerCase();
    final isYulemdoCallbackPath =
        head == 'yulemdo-callback' ||
        head == 'yulemdo-callback.html' ||
        (head == 'auth' &&
            remaining.length >= 3 &&
            remaining[1].toLowerCase() == 'yulemdo' &&
            remaining[2].toLowerCase() == 'callback') ||
        (head == 'api' &&
            remaining.length >= 4 &&
            remaining[1].toLowerCase() == 'auth' &&
            remaining[2].toLowerCase() == 'yulemdo' &&
            remaining[3].toLowerCase() == 'callback');
    if (isYulemdoCallbackPath) {
      return AppDeepLinkTarget.yulemdoCallback(
        code: uri.queryParameters['code'],
        state: uri.queryParameters['state'],
        error: uri.queryParameters['error'],
        rawUri: uri,
      );
    }

    if ((head == 'posts' || head == 'post') && remaining.length >= 2) {
      final postId = Uri.decodeComponent(remaining[1]).trim();
      if (postId.isEmpty) return null;
      return AppDeepLinkTarget.post(postId, rawUri: uri);
    }

    if (head == 'u' && remaining.length >= 2) {
      final handle = Uri.decodeComponent(remaining[1])
          .replaceFirst('@', '')
          .trim();
      if (handle.isEmpty) return null;
      return AppDeepLinkTarget.profile(handle, rawUri: uri);
    }

    if (head == 'profile') {
      if (remaining.length >= 2) {
        final handle = Uri.decodeComponent(remaining[1])
            .replaceFirst('@', '')
            .trim();
        if (handle.isNotEmpty) {
          return AppDeepLinkTarget.profile(handle, rawUri: uri);
        }
      }
      final queryHandle = (uri.queryParameters['user'] ??
              uri.queryParameters['handle'] ??
              '')
          .replaceFirst('@', '')
          .trim();
      if (queryHandle.isNotEmpty) {
        return AppDeepLinkTarget.profile(queryHandle, rawUri: uri);
      }
    }

    if (head == 'messages') {
      final convId = (uri.queryParameters['conv'] ??
              uri.queryParameters['convId'] ??
              uri.queryParameters['conversationId'] ??
              (remaining.length >= 2
                  ? Uri.decodeComponent(remaining[1])
                  : ''))
          .trim();
      return AppDeepLinkTarget.messages(
        conversationId: convId.isEmpty ? null : convId,
        rawUri: uri,
      );
    }

    if (head == 'community') {
      return AppDeepLinkTarget.community(rawUri: uri);
    }
    if (head == 'notifications') {
      return AppDeepLinkTarget.notifications(rawUri: uri);
    }
    if (head == 'pricing') {
      return AppDeepLinkTarget.pricing(rawUri: uri);
    }
    if (head == 'shorts') {
      return AppDeepLinkTarget.shorts(rawUri: uri);
    }

    return null;
  }

  static AppDeepLinkTarget? fromPushData(Map<String, dynamic> data) {
    final linkTarget =
        parse(data['link']?.toString() ?? data['url']?.toString());
    if (linkTarget != null) return linkTarget;

    final postId = (data['postId'] ?? data['post_id'] ?? '').toString().trim();
    if (postId.isNotEmpty) {
      return AppDeepLinkTarget.post(postId);
    }

    final handle = (data['handle'] ?? data['userHandle'] ?? '')
        .toString()
        .replaceFirst('@', '')
        .trim();
    if (handle.isNotEmpty) {
      return AppDeepLinkTarget.profile(handle);
    }

    final convId = (data['conversationId'] ?? data['conv'] ?? '')
        .toString()
        .trim();
    if (convId.isNotEmpty) {
      return AppDeepLinkTarget.messages(conversationId: convId);
    }

    return null;
  }
}

/// Listens to cold-start and warm-start App Links / Universal Links via `app_links`.
class DeepLinkService {
  final ValueChanged<AppDeepLinkTarget> onTarget;
  final AppLinks _appLinks;
  StreamSubscription<Uri>? _subscription;
  bool _started = false;

  DeepLinkService({
    required this.onTarget,
    AppLinks? appLinks,
  }) : _appLinks = appLinks ?? AppLinks();

  Future<void> start() async {
    if (_started) return;
    _started = true;

    try {
      _subscription = _appLinks.uriLinkStream.listen(
        (uri) {
          final target = AppDeepLinkParser.parse(uri.toString());
          if (target != null) onTarget(target);
        },
        onError: (_) {},
      );
    } catch (_) {}

    try {
      final initialUri = await _appLinks.getInitialLink();
      if (initialUri != null) {
        final target = AppDeepLinkParser.parse(initialUri.toString());
        if (target != null) onTarget(target);
      }
    } catch (_) {}
  }

  void dispose() {
    _subscription?.cancel();
    _subscription = null;
  }
}
