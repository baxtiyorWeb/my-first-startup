import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/app.dart';
import 'package:mobile/core/widgets/app_avatar.dart';
import 'package:mobile/features/shell/widgets/main_shell_menu_popover.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Unauthenticated app opens LoginScreen with Google and Yulemdo options', (WidgetTester tester) async {
    await tester.pumpWidget(const GoGettersApp());
    await tester.pump();

    expect(find.text('Tizimga kiring'), findsOneWidget);
    expect(find.text('Google orqali davom etish'), findsOneWidget);
    expect(find.text('Yulemdo orqali kirish'), findsOneWidget);
    expect(find.text('Mehmon sifatida kirish'), findsNothing);
  });

  testWidgets('Geters mobile app hides intent badges and opens full-screen CreatePostScreen', (WidgetTester tester) async {
    await tester.pumpWidget(const GoGettersApp(initialAuthenticated: true));
    await tester.pump();

    // Verify branding & bottom nav labels matching uploaded mockup
    expect(find.text('Geters'), findsOneWidget);
    expect(find.text('Asosiy'), findsOneWidget);
    expect(find.text('Kashf et'), findsOneWidget);
    expect(find.text('Shorts'), findsWidgets);

    // Ensure intent badges are completely removed
    expect(find.text('Ishga tayyor'), findsNothing);
    expect(find.text('Kofaunder qidirmoqda'), findsNothing);
    expect(find.text('Maslahatchi'), findsNothing);

    // Navigate to full-screen CreatePostScreen via center '+' icon
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Post yaratish'), findsOneWidget);
    expect(find.text('Chop etish'), findsOneWidget);
    expect(find.text('Ommaviy'), findsOneWidget);
    expect(find.text('0 / 280'), findsOneWidget);
    expect(find.text('Kamera'), findsOneWidget);
    expect(find.text('Video'), findsOneWidget);
    expect(find.text('Teglar'), findsOneWidget);
    expect(find.text('0/5'), findsOneWidget);
    expect(find.text("Teg qidirish yoki qo'shish..."), findsOneWidget);
  });

  testWidgets('Profile tab renders profile details and tabs', (WidgetTester tester) async {
    await tester.pumpWidget(const GoGettersApp(initialAuthenticated: true));
    await tester.pump();

    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();

    expect(find.text('Profilni tahrirlash'), findsOneWidget);
    expect(find.text('Postlar'), findsWidgets);

    await tester.drag(find.byType(NestedScrollView), const Offset(0, -280));
    await tester.pumpAndSettle();

    expect(find.text('Saqlanganlar'), findsOneWidget);
    expect(find.text('Faollik'), findsOneWidget);
    expect(find.text('Haqida'), findsOneWidget);

    await tester.tap(find.text('Haqida'));
    await tester.pumpAndSettle();
    expect(find.text('Profil haqida'), findsOneWidget);
  });

  testWidgets('Top AppBar uses Messages, Notifications, and Menu icons instead of duplicate Profile avatar and opens MainShellMenuPopover', (WidgetTester tester) async {
    await tester.pumpWidget(const GoGettersApp(initialAuthenticated: true));
    await tester.pump();

    // AppBar must not duplicate the bottom-nav Profil avatar.
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.byType(AppAvatar)),
      findsNothing,
    );
    expect(find.byIcon(Icons.chat_bubble_outline_rounded), findsOneWidget);
    expect(find.byIcon(Icons.notifications_none_rounded), findsOneWidget);
    expect(find.byIcon(Icons.menu_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();

    expect(find.byType(MainShellMenuPopover), findsOneWidget);
    expect(find.text('Saqlanganlar'), findsOneWidget);
    expect(find.text("Qo'llanmalar (Cheat Sheets)"), findsOneWidget);
    expect(find.text('Tariflar (Pro)'), findsOneWidget);
    expect(find.text('Sozlamalar'), findsOneWidget);
    expect(find.text('Tizimdan chiqish'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Profile tab never shows rogue Back button when opened via menu popover and system Back returns to previous tab', (WidgetTester tester) async {
    await tester.pumpWidget(const GoGettersApp(initialAuthenticated: true));
    await tester.pump();

    // Open menu popover from Home, then tap Profile header inside popover.
    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(MainShellMenuPopover),
        matching: find.byType(AppAvatar),
      ).first,
    );
    await tester.pumpAndSettle();

    // Embedded Profile tab must never render a Navigator back button.
    expect(find.text('Profilni tahrirlash'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_ios_new_rounded), findsNothing);
    expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);

    // System back from Profile must return to Home Feed instead of popping root route.
    final didHandlePop = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(didHandlePop, isTrue);
    expect(find.text('Geters'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('System Back unwinds tab visit history from Profile -> Explore -> Home', (WidgetTester tester) async {
    await tester.pumpWidget(const GoGettersApp(initialAuthenticated: true));
    await tester.pump();

    // Home (0) -> Explore (1) -> Profile (3)
    await tester.tap(find.text('Kashf et'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_back_ios_new_rounded), findsNothing);

    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    expect(find.text('Profilni tahrirlash'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_ios_new_rounded), findsNothing);

    // 1st back: Profile -> Explore
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Postlar, mavzular va mualliflar qidirish...'), findsOneWidget);

    // 2nd back: Explore -> Home
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Geters'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
