import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../network/api_client.dart';

enum AppUpdateUrgency {
  none,
  soft,
  force,
}

class AppReleaseInfo {
  static const String defaultPlayStoreUrl =
      'https://play.google.com/store/apps/details?id=uz.kelishamizgroup.geters';

  final bool enabled;
  final String latestVersion;
  final int latestBuildNumber;
  final String minVersion;
  final int minBuildNumber;
  final bool forceUpdate;
  final String title;
  final String releaseNotes;
  final String androidStoreUrl;
  final String iosStoreUrl;

  const AppReleaseInfo({
    required this.enabled,
    required this.latestVersion,
    required this.latestBuildNumber,
    required this.minVersion,
    required this.minBuildNumber,
    required this.forceUpdate,
    required this.title,
    required this.releaseNotes,
    required this.androidStoreUrl,
    required this.iosStoreUrl,
  });

  factory AppReleaseInfo.fromJson(Map<String, dynamic> json) {
    int parseBuild(dynamic raw, int fallback) {
      if (raw is int && raw > 0) return raw;
      if (raw is num && raw > 0) return raw.toInt();
      final parsed = int.tryParse(raw?.toString() ?? '');
      return (parsed != null && parsed > 0) ? parsed : fallback;
    }

    return AppReleaseInfo(
      enabled: json['enabled'] == true,
      latestVersion:
          (json['latestVersion']?.toString().trim().isNotEmpty ?? false)
              ? json['latestVersion'].toString().trim()
              : '1.0.0',
      latestBuildNumber: parseBuild(json['latestBuildNumber'], 1),
      minVersion:
          (json['minVersion']?.toString().trim().isNotEmpty ?? false)
              ? json['minVersion'].toString().trim()
              : '1.0.0',
      minBuildNumber: parseBuild(json['minBuildNumber'], 1),
      forceUpdate: json['forceUpdate'] == true,
      title: (json['title']?.toString().trim().isNotEmpty ?? false)
          ? json['title'].toString().trim()
          : 'Geters yangilandi!',
      releaseNotes: json['releaseNotes']?.toString().trim() ?? '',
      androidStoreUrl:
          (json['androidStoreUrl']?.toString().trim().isNotEmpty ?? false)
              ? json['androidStoreUrl'].toString().trim()
              : defaultPlayStoreUrl,
      iosStoreUrl: json['iosStoreUrl']?.toString().trim() ?? '',
    );
  }

  String resolveStoreUrl({required bool isIos}) {
    if (isIos && iosStoreUrl.isNotEmpty) return iosStoreUrl;
    if (androidStoreUrl.isNotEmpty) return androidStoreUrl;
    return defaultPlayStoreUrl;
  }
}

class AppUpdateDecision {
  final AppUpdateUrgency urgency;
  final AppReleaseInfo release;
  final String currentVersion;
  final int currentBuildNumber;

  const AppUpdateDecision({
    required this.urgency,
    required this.release,
    required this.currentVersion,
    required this.currentBuildNumber,
  });
}

/// Pure comparison and urgency evaluation logic for mobile release announcements.
abstract class AppUpdateEvaluator {
  static List<int> _parseSemverParts(String version) {
    final clean = version.split('+').first.split('-').first.trim();
    final parts = clean.split('.');
    return List<int>.generate(3, (index) {
      if (index >= parts.length) return 0;
      return int.tryParse(parts[index].trim()) ?? 0;
    });
  }

  /// Returns negative if `a < b`, 0 if equal, positive if `a > b`.
  static int compareSemver(String a, String b) {
    final pa = _parseSemverParts(a);
    final pb = _parseSemverParts(b);
    for (int i = 0; i < 3; i++) {
      if (pa[i] != pb[i]) return pa[i] - pb[i];
    }
    return 0;
  }

  static AppUpdateDecision evaluate({
    required AppReleaseInfo release,
    required String currentVersion,
    required int currentBuildNumber,
    int? dismissedBuildNumber,
  }) {
    if (!release.enabled) {
      return AppUpdateDecision(
        urgency: AppUpdateUrgency.none,
        release: release,
        currentVersion: currentVersion,
        currentBuildNumber: currentBuildNumber,
      );
    }

    final isOlderThanMin = currentBuildNumber < release.minBuildNumber ||
        compareSemver(currentVersion, release.minVersion) < 0;
    final isOlderThanLatest = currentBuildNumber < release.latestBuildNumber ||
        compareSemver(currentVersion, release.latestVersion) < 0;

    if (isOlderThanMin || (release.forceUpdate && isOlderThanLatest)) {
      return AppUpdateDecision(
        urgency: AppUpdateUrgency.force,
        release: release,
        currentVersion: currentVersion,
        currentBuildNumber: currentBuildNumber,
      );
    }

    if (isOlderThanLatest && dismissedBuildNumber != release.latestBuildNumber) {
      return AppUpdateDecision(
        urgency: AppUpdateUrgency.soft,
        release: release,
        currentVersion: currentVersion,
        currentBuildNumber: currentBuildNumber,
      );
    }

    return AppUpdateDecision(
      urgency: AppUpdateUrgency.none,
      release: release,
      currentVersion: currentVersion,
      currentBuildNumber: currentBuildNumber,
    );
  }
}

/// Non-blocking startup service that checks `/api/app-release` against installed app metadata.
abstract class AppUpdateService {
  static const String _dismissedBuildKey = 'app_update_dismissed_build';

  static Future<AppUpdateDecision?> checkForUpdate(ApiClient apiClient) async {
    try {
      final response = await apiClient.get(
        '/app-release',
        timeout: const Duration(seconds: 6),
      );
      final rawData = response['data'];
      final payload =
          rawData is Map<String, dynamic> ? rawData : response;
      final release = AppReleaseInfo.fromJson(payload);

      final info = await PackageInfo.fromPlatform();
      final currentBuild = int.tryParse(info.buildNumber.trim()) ?? 1;
      final prefs = await SharedPreferences.getInstance();
      final dismissedBuild = prefs.getInt(_dismissedBuildKey);

      final decision = AppUpdateEvaluator.evaluate(
        release: release,
        currentVersion: info.version,
        currentBuildNumber: currentBuild,
        dismissedBuildNumber: dismissedBuild,
      );

      return decision.urgency == AppUpdateUrgency.none ? null : decision;
    } catch (_) {
      return null;
    }
  }

  static Future<void> dismissBuild(int buildNumber) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_dismissedBuildKey, buildNumber);
    } catch (_) {
      // Non-blocking preference write
    }
  }
}
