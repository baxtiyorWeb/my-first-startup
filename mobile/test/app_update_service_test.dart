import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/services/app_update_service.dart';
import 'package:mobile/core/widgets/app_update_dialog.dart';

void main() {
  AppReleaseInfo makeRelease({
    bool enabled = true,
    String latestVersion = '1.0.5',
    int latestBuildNumber = 6,
    String minVersion = '1.0.0',
    int minBuildNumber = 1,
    bool forceUpdate = false,
  }) {
    return AppReleaseInfo(
      enabled: enabled,
      latestVersion: latestVersion,
      latestBuildNumber: latestBuildNumber,
      minVersion: minVersion,
      minBuildNumber: minBuildNumber,
      forceUpdate: forceUpdate,
      title: 'Geters yangilandi!',
      releaseNotes: '• Yangi editor\n• Tezlik oshirildi',
      androidStoreUrl:
          'https://play.google.com/store/apps/details?id=uz.kelishamizgroup.geters',
      iosStoreUrl: '',
    );
  }

  group('AppUpdateEvaluator', () {
    test('returns none when release banner is disabled', () {
      final decision = AppUpdateEvaluator.evaluate(
        release: makeRelease(enabled: false),
        currentVersion: '1.0.0',
        currentBuildNumber: 1,
      );
      expect(decision.urgency, AppUpdateUrgency.none);
    });

    test('returns none when current app matches or exceeds latest', () {
      final exact = AppUpdateEvaluator.evaluate(
        release: makeRelease(latestVersion: '1.0.5', latestBuildNumber: 6),
        currentVersion: '1.0.5',
        currentBuildNumber: 6,
      );
      expect(exact.urgency, AppUpdateUrgency.none);

      final newer = AppUpdateEvaluator.evaluate(
        release: makeRelease(latestVersion: '1.0.5', latestBuildNumber: 6),
        currentVersion: '1.0.6',
        currentBuildNumber: 7,
      );
      expect(newer.urgency, AppUpdateUrgency.none);
    });

    test('returns soft update when newer build or semver is available', () {
      final byBuild = AppUpdateEvaluator.evaluate(
        release: makeRelease(latestVersion: '1.0.4', latestBuildNumber: 6),
        currentVersion: '1.0.4',
        currentBuildNumber: 5,
      );
      expect(byBuild.urgency, AppUpdateUrgency.soft);

      final bySemver = AppUpdateEvaluator.evaluate(
        release: makeRelease(latestVersion: '1.1.0', latestBuildNumber: 5),
        currentVersion: '1.0.9',
        currentBuildNumber: 5,
      );
      expect(bySemver.urgency, AppUpdateUrgency.soft);
    });

    test('suppresses soft update if matching build was dismissed, then re-triggers on newer build', () {
      final dismissedSame = AppUpdateEvaluator.evaluate(
        release: makeRelease(latestVersion: '1.0.5', latestBuildNumber: 6),
        currentVersion: '1.0.4',
        currentBuildNumber: 5,
        dismissedBuildNumber: 6,
      );
      expect(dismissedSame.urgency, AppUpdateUrgency.none);

      final newerRelease = AppUpdateEvaluator.evaluate(
        release: makeRelease(latestVersion: '1.0.6', latestBuildNumber: 7),
        currentVersion: '1.0.4',
        currentBuildNumber: 5,
        dismissedBuildNumber: 6,
      );
      expect(newerRelease.urgency, AppUpdateUrgency.soft);
    });

    test('returns force update when below minBuild/minVersion or forceUpdate is true', () {
      final belowMinBuild = AppUpdateEvaluator.evaluate(
        release: makeRelease(
          latestVersion: '1.0.5',
          latestBuildNumber: 6,
          minVersion: '1.0.0',
          minBuildNumber: 5,
        ),
        currentVersion: '1.0.3',
        currentBuildNumber: 4,
        dismissedBuildNumber: 6,
      );
      expect(belowMinBuild.urgency, AppUpdateUrgency.force);

      final belowMinSemver = AppUpdateEvaluator.evaluate(
        release: makeRelease(
          latestVersion: '1.2.0',
          latestBuildNumber: 10,
          minVersion: '1.1.0',
          minBuildNumber: 1,
        ),
        currentVersion: '1.0.9',
        currentBuildNumber: 5,
      );
      expect(belowMinSemver.urgency, AppUpdateUrgency.force);

      final explicitForce = AppUpdateEvaluator.evaluate(
        release: makeRelease(
          latestVersion: '1.0.5',
          latestBuildNumber: 6,
          forceUpdate: true,
        ),
        currentVersion: '1.0.4',
        currentBuildNumber: 5,
      );
      expect(explicitForce.urgency, AppUpdateUrgency.force);
    });

    test('AppUpdateDialog.resolveSafeStoreUri rejects non-https or untrusted hosts', () {
      expect(
        AppUpdateDialog.resolveSafeStoreUri('javascript:alert(1)').toString(),
        AppReleaseInfo.defaultPlayStoreUrl,
      );
      expect(
        AppUpdateDialog.resolveSafeStoreUri('https://evil.example/apk').toString(),
        AppReleaseInfo.defaultPlayStoreUrl,
      );
      expect(
        AppUpdateDialog.resolveSafeStoreUri(
          'https://play.google.com/store/apps/details?id=uz.kelishamizgroup.geters',
        ).toString(),
        'https://play.google.com/store/apps/details?id=uz.kelishamizgroup.geters',
      );
    });
  });

  group('AppUpdateDialog widget', () {
    testWidgets('soft update shows Keyinroq and Yangilash buttons and invokes callbacks', (tester) async {
      bool dismissed = false;
      Uri? launchedUri;
      final decision = AppUpdateEvaluator.evaluate(
        release: makeRelease(latestVersion: '1.0.5', latestBuildNumber: 6),
        currentVersion: '1.0.4',
        currentBuildNumber: 5,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppUpdateDialog(
              decision: decision,
              onDismiss: () => dismissed = true,
              onLaunchStore: (uri) async => launchedUri = uri,
            ),
          ),
        ),
      );

      expect(find.text('Geters yangilandi!'), findsOneWidget);
      expect(find.text('v1.0.4 → v1.0.5'), findsOneWidget);
      expect(find.text('• Yangi editor'), findsOneWidget);
      expect(find.text('Keyinroq'), findsOneWidget);
      expect(find.text('Yangilash'), findsOneWidget);

      await tester.tap(find.text('Keyinroq'));
      await tester.pump();
      expect(dismissed, isTrue);

      await tester.tap(find.text('Yangilash'));
      await tester.pump();
      expect(
        launchedUri?.toString(),
        'https://play.google.com/store/apps/details?id=uz.kelishamizgroup.geters',
      );
    });

    testWidgets('force update hides Keyinroq and locks dismissal', (tester) async {
      final decision = AppUpdateEvaluator.evaluate(
        release: makeRelease(
          latestVersion: '1.0.5',
          latestBuildNumber: 6,
          forceUpdate: true,
        ),
        currentVersion: '1.0.4',
        currentBuildNumber: 5,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppUpdateDialog(
              decision: decision,
              onDismiss: () {},
            ),
          ),
        ),
      );

      expect(find.text('Keyinroq'), findsNothing);
      expect(find.text('Yangilash'), findsOneWidget);
    });
  });
}
