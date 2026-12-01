import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/theme/theme_controller.dart';
import 'package:mobile/core/theme/theme_reveal_scope.dart';
import 'package:mobile/core/widgets/app_button.dart';
import 'package:mobile/core/widgets/confirm_dialog.dart';
import 'package:mobile/core/widgets/empty_state.dart';
import 'package:mobile/core/widgets/keyboard_inset_padding.dart';
import 'package:mobile/core/widgets/report_bottom_sheet.dart';
import 'package:mobile/features/auth/data/auth_controller.dart';
import 'package:mobile/features/cheatsheets/presentation/cheatsheets_screen.dart';
import 'package:mobile/features/feed/data/feed_controller.dart';
import 'package:mobile/features/feed/data/feed_repository.dart';
import 'package:mobile/features/feed/presentation/create_post_screen.dart';
import 'package:mobile/features/profile/presentation/profile_edit_sheet.dart';
import 'package:mobile/features/shell/widgets/main_bottom_nav.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('ReportBottomSheet fits cleanly under large keyboard insets without overflow', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 720),
            viewInsets: EdgeInsets.only(bottom: 340),
          ),
          child: const Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ReportBottomSheet(
                targetId: 'post_1',
                targetType: 'post',
                authorName: 'Sardor Dev',
                snippet: 'Test post snippet',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    await tester.enterText(find.byType(TextField), 'Qoidani buzuvchi reklama');
    expect(find.text('Shikoyatni yuborish'), findsOneWidget);
  });

  testWidgets('ProfileEditSheet handles keyboard insets, validates name inline, and saves updates', (WidgetTester tester) async {
    final mockHttp = MockClient((req) async {
      if (req.method == 'PATCH') {
        final body = json.decode(req.body) as Map<String, dynamic>;
        return http.Response(
          json.encode({
            'success': true,
            'data': {
              'id': 'u_1',
              'name': body['name'] ?? 'Baxtiyor Dev',
              'handle': 'founder',
              'role': body['role'] ?? 'Engineer',
              'bio': body['bio'] ?? '',
              'location': body['location'],
              'website': body['website'],
            },
          }),
          200,
        );
      }
      return http.Response(json.encode({'success': true, 'data': {}}), 200);
    });
    final apiClient = ApiClient(client: mockHttp, baseUrl: 'http://localhost:3000/api');
    final auth = AuthController(apiClient: apiClient, initialAuthenticated: true);
    addTearDown(auth.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 720),
            viewInsets: EdgeInsets.only(bottom: 320),
          ),
          child: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => ProfileEditSheet.show(context, authController: auth),
                child: const Text('Open Edit'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Edit'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.enterText(find.byType(TextField).first, 'A');
    await tester.tap(find.text('Saqlash'));
    await tester.pumpAndSettle();
    expect(find.text('Ism kamida 2 ta belgidan iborat bo\'lishi kerak'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Baxtiyor Dev');
    await tester.pump();
    expect(find.text('Ism kamida 2 ta belgidan iborat bo\'lishi kerak'), findsNothing);

    await tester.tap(find.text('Saqlash'));
    await tester.pumpAndSettle();
    expect(auth.currentUser.name, 'Baxtiyor Dev');
  });

  testWidgets('AppButton shows muted disabled opacity when onPressed is null', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AppButton(
            text: 'Disabled CTA',
            onPressed: null,
          ),
        ),
      ),
    );
    await tester.pump();

    final opacityWidget = tester.widget<AnimatedOpacity>(
      find.descendant(
        of: find.byType(AppButton),
        matching: find.byType(AnimatedOpacity),
      ),
    );
    expect(opacityWidget.opacity, 0.48);
  });

  testWidgets('CreatePostScreen updates character counter smoothly via ValueListenableBuilder', (WidgetTester tester) async {
    final mockHttp = MockClient((_) async => http.Response('{"success":true,"data":[]}', 200));
    final apiClient = ApiClient(client: mockHttp, baseUrl: 'http://localhost:3000/api');
    final auth = AuthController(apiClient: apiClient, initialAuthenticated: true);
    final feed = FeedController(
      FeedRepositoryImpl(apiClient: apiClient),
      autoLoad: false,
    );
    addTearDown(() {
      auth.dispose();
      feed.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: CreatePostScreen(
          feedController: feed,
          authController: auth,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('0 / 280'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('create_post_content_field')), 'Salom Dunyo');
    await tester.pump();

    expect(find.text('11 / 280'), findsOneWidget);
  });

  test('ThemeController persists and restores ThemeMode preference', () async {
    final ctrl1 = ThemeController();
    await ctrl1.setThemeMode(ThemeMode.dark);
    expect(ctrl1.themeMode, ThemeMode.dark);
    ctrl1.dispose();

    final ctrl2 = ThemeController();
    await ctrl2.load();
    expect(ctrl2.themeMode, ThemeMode.dark);
    ctrl2.dispose();
  });

  testWidgets('CheatSheetsScreen displays EmptyStateWidget on empty filter and resets via button', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: CheatSheetsScreen(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'zzz_nonexistent_cmd');
    await tester.pump();

    expect(find.byType(EmptyStateWidget), findsOneWidget);
    expect(find.text('Qo\'llanma topilmadi'), findsOneWidget);

    await tester.tap(find.text('Tozalash'));
    await tester.pump();
    expect(find.byType(EmptyStateWidget), findsNothing);
  });

  testWidgets('CreatePostScreen isolates Scaffold from keyboard viewInsets frames', (WidgetTester tester) async {
    final mockHttp = MockClient((_) async => http.Response('{"success":true,"data":[]}', 200));
    final apiClient = ApiClient(client: mockHttp, baseUrl: 'http://localhost:3000/api');
    final auth = AuthController(apiClient: apiClient, initialAuthenticated: true);
    final feed = FeedController(
      FeedRepositoryImpl(apiClient: apiClient),
      autoLoad: false,
    );
    addTearDown(() {
      auth.dispose();
      feed.dispose();
    });

    double insetBottom = 0;
    late StateSetter setInsetState;

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            setInsetState = setState;
            return MediaQuery(
              data: MediaQueryData(
                size: const Size(390, 720),
                viewInsets: EdgeInsets.only(bottom: insetBottom),
              ),
              child: CreatePostScreen(
                feedController: feed,
                authController: auth,
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.resizeToAvoidBottomInset, isFalse);

    for (final nextInset in [80.0, 200.0, 320.0, 0.0]) {
      setInsetState(() => insetBottom = nextInset);
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('KeyboardInsetPadding preserves max(viewInsets, viewPadding), MainBottomNav hits center create, and AppConfirmDialog scrolls safely', (WidgetTester tester) async {
    final mockHttp = MockClient((_) async => http.Response('{"success":true}', 200));
    final apiClient = ApiClient(client: mockHttp, baseUrl: 'http://localhost:3000/api');
    final auth = AuthController(apiClient: apiClient, initialAuthenticated: false);
    addTearDown(auth.dispose);

    double insetBottom = 0;
    bool createTapped = false;
    late StateSetter setInset;

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            setInset = setState;
            return MediaQuery(
              data: MediaQueryData(
                size: const Size(360, 640),
                viewPadding: const EdgeInsets.only(bottom: 28),
                viewInsets: EdgeInsets.only(bottom: insetBottom),
              ),
              child: Scaffold(
                resizeToAvoidBottomInset: false,
                bottomNavigationBar: MainBottomNav(
                  currentIndex: 0,
                  isDark: false,
                  authController: auth,
                  onSelectTab: (_) {},
                  onCreateTap: () => createTapped = true,
                ),
                body: Builder(
                  builder: (innerCtx) => KeyboardInsetPadding(
                    includeBottomSafeArea: true,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: ElevatedButton(
                        onPressed: () {
                          AppConfirmDialog.show(
                            innerCtx,
                            title: 'Uzun sarlavha',
                            message: List.filled(18, 'Tasdiqlash xabari matni.').join(' '),
                            isDanger: true,
                          );
                        },
                        child: const Text('Ochish'),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pump();

    Padding paddingWidget = tester.widget<Padding>(
      find.descendant(
        of: find.byType(KeyboardInsetPadding),
        matching: find.byType(Padding),
      ).first,
    );
    expect((paddingWidget.padding as EdgeInsets).bottom, 28.0);

    setInset(() => insetBottom = 260);
    await tester.pump();
    paddingWidget = tester.widget<Padding>(
      find.descendant(
        of: find.byType(KeyboardInsetPadding),
        matching: find.byType(Padding),
      ).first,
    );
    expect((paddingWidget.padding as EdgeInsets).bottom, 260.0);

    setInset(() => insetBottom = 0);
    await tester.pump();

    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pump();
    expect(createTapped, isTrue);

    await tester.tap(find.text('Ochish'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
    expect(dialog.scrollable, isTrue);
  });

  test('ThemeRevealScope.computeMaxRadius covers farthest corner from tap origin', () {
    const size = Size(400, 800);
    expect(ThemeRevealScope.computeMaxRadius(size, Offset.zero), closeTo(894.427, 0.01));
    expect(
      ThemeRevealScope.computeMaxRadius(size, const Offset(350, 50)),
      closeTo(827.647, 0.01),
    );
  });

  test('ThemeRevealScope.buildRevealClipPath cuts a circular hole inside full screen', () {
    final path = ThemeRevealScope.buildRevealClipPath(
      const Size(400, 800),
      const Offset(200, 100),
      80,
    );
    expect(path.fillType, PathFillType.evenOdd);
    expect(path.contains(const Offset(200, 100)), isFalse);
    expect(path.contains(const Offset(390, 790)), isTrue);
  });

  testWidgets('ThemeRevealScope switches and toggles ThemeController smoothly', (WidgetTester tester) async {
    final themeController = ThemeController();
    await themeController.setThemeMode(ThemeMode.light);
    addTearDown(themeController.dispose);

    await tester.pumpWidget(
      ThemeRevealScope(
        child: ListenableBuilder(
          listenable: themeController,
          builder: (context, _) {
            return MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: themeController.themeMode,
              themeAnimationDuration: Duration.zero,
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => Column(
                    children: [
                      TextButton(
                        onPressed: () => ThemeRevealScope.toggleLightDark(
                          ctx,
                          themeController,
                          origin: const Offset(200, 120),
                        ),
                        child: const Text('Toggle'),
                      ),
                      TextButton(
                        onPressed: () => ThemeRevealScope.switchTheme(
                          ctx,
                          themeController,
                          ThemeMode.light,
                          origin: const Offset(100, 600),
                        ),
                        child: const Text('Light'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Toggle'));
    await tester.pumpAndSettle();
    expect(themeController.themeMode, ThemeMode.dark);

    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();
    expect(themeController.themeMode, ThemeMode.light);
  });
}
