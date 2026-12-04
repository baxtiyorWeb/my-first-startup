import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/utils/formatters.dart';
import 'package:mobile/core/widgets/app_rich_content_view.dart';
import 'package:mobile/features/feed/presentation/widgets/create_post_format_toolbar.dart';
import 'package:mobile/features/feed/presentation/widgets/formatted_text_editing_controller.dart';

void main() {
  group('ContentUtils HTML <-> Markdown conversion', () {
    test('htmlToMarkdown converts headings, bold, italic, quotes, lists and links', () {
      const html = '<h2>Katta sarlavha</h2>'
          '<p>Bu <b>qalin matn</b> va <i>qiya so\'z</i> hamda <a href="https://geters.uz">Geters sayti</a>.</p>'
          '<blockquote>Dasturlash tili bu ingliz tili</blockquote>'
          '<ul><li>Element 1</li><li>Element 2</li></ul>'
          '<pre><code>print("hello")</code></pre>';

      final md = ContentUtils.htmlToMarkdown(html);

      expect(md, contains('## Katta sarlavha'));
      expect(md, contains('**qalin matn**'));
      expect(md, contains('*qiya so\'z*'));
      expect(md, contains('[Geters sayti](https://geters.uz)'));
      expect(md, contains('> Dasturlash tili bu ingliz tili'));
      expect(md, contains('• Element 1'));
      expect(md, contains('• Element 2'));
      expect(md, contains('print("hello")'));
    });

    test('htmlToMarkdown cleans empty tags, nested markers, and prevents stray stars/hashes', () {
      const html = '<p>Bitta xavotirli savol o\'tyapti&nbsp;<p><br /></p>'
          '<p><b><br /></b></p>'
          '<p><b>1. Dasturchilik o\'lyaptimi? Yo\'q, u endi voyaga yetdi</b></p>'
          '<p><b><br /></b></p>'
          '<h3><b>2. AI tarjima qilsa, ingliz tilining nima keragi bor?</b></h3>'
          '<p><b><br /></b></p>'
          '<p><b>Dunyodagi eng katta loyihalar matni juda uzun va butun boshli katta paragraf bo\'lgani uchun uni qalin qilib o\'rash shart emas, chunki bu butun boshli abzas hisoblanadi.</b></p>';

      final md = ContentUtils.htmlToMarkdown(html);

      // Must not contain stray ** on an empty line
      expect(md.contains(RegExp(r'^\s*\*\*\s*$', multiLine: true)), isFalse);
      // Must not contain nested ### **
      expect(md.contains('### **'), isFalse);
      // Must not contain trailing **
      expect(md.contains(RegExp(r'\s+\*\*$', multiLine: true)), isFalse);
      // Headings should be clean
      expect(md, contains('## 1. Dasturchilik o\'lyaptimi? Yo\'q, u endi voyaga yetdi'));
      expect(md, contains('### 2. AI tarjima qilsa, ingliz tilining nima keragi bor?'));
    });

    test('cleanMarkdownArtifacts removes isolated stars and dangling markers', () {
      const dirty = 'Salom **\n\n**\n\n### **Sarlavha**\n\n**\n\nMatn';
      final cleaned = ContentUtils.cleanMarkdownArtifacts(dirty);
      expect(cleaned.contains('Salom **'), isFalse);
      expect(cleaned.contains(RegExp(r'^\s*\*\*\s*$', multiLine: true)), isFalse);
      expect(cleaned, contains('### Sarlavha'));
      expect(cleaned, contains('Matn'));
    });
  });

  group('FormattedTextEditingController formatting actions', () {
    test('applyFormat wraps selection and toggles unwrapping', () {
      final controller = FormattedTextEditingController(text: 'Dasturchilik kelajagi');
      controller.selection = const TextSelection(baseOffset: 0, extentOffset: 12); // "Dasturchilik"

      controller.applyFormat('**', '**');
      expect(controller.text, '**Dasturchilik** kelajagi');

      // Now toggle off
      controller.selection = const TextSelection(baseOffset: 0, extentOffset: 16); // "**Dasturchilik**"
      controller.applyFormat('**', '**');
      expect(controller.text, 'Dasturchilik kelajagi');
    });

    test('applyLinePrefix toggles heading and quote prefixes', () {
      final controller = FormattedTextEditingController(text: 'Sarlavha matni');
      controller.selection = const TextSelection.collapsed(offset: 4);

      controller.applyLinePrefix('## ');
      expect(controller.text, '## Sarlavha matni');

      // Toggling again removes prefix
      controller.selection = const TextSelection.collapsed(offset: 6);
      controller.applyLinePrefix('## ');
      expect(controller.text, 'Sarlavha matni');

      // Applying quote prefix
      controller.selection = const TextSelection.collapsed(offset: 0);
      controller.applyLinePrefix('> ');
      expect(controller.text, '> Sarlavha matni');
    });

    test('insertLink inserts link markdown snippet', () {
      final controller = FormattedTextEditingController(text: 'Tashrif buyuring: ');
      controller.selection = TextSelection.collapsed(offset: controller.text.length);

      controller.insertLink(defaultLabel: 'Geters', defaultUrl: 'https://geters.uz');
      expect(controller.text, 'Tashrif buyuring: [Geters](https://geters.uz)');
    });
  });

  group('Formatting Toolbar & AppRichContentView Widgets', () {
    testWidgets('CreatePostFormatToolbar buttons trigger formatting', (tester) async {
      final controller = FormattedTextEditingController(text: 'Test matn');
      controller.selection = const TextSelection(baseOffset: 0, extentOffset: 4); // "Test"

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CreatePostFormatToolbar(
              controller: controller,
              isDark: false,
            ),
          ),
        ),
      );

      expect(find.text('H2'), findsOneWidget);
      expect(find.text('H3'), findsOneWidget);
      expect(find.byIcon(Icons.format_bold_rounded), findsOneWidget);

      await tester.tap(find.byIcon(Icons.format_bold_rounded));
      await tester.pump();

      expect(controller.text, '**Test** matn');
    });

    testWidgets('AppRichContentView renders headings, quotes, and paragraphs', (tester) async {
      const content = '## Katta yangilik\n\n> Muhim fikr\n\nOddiy matn qismi.';

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppRichContentView(
              content: content,
              isDark: false,
            ),
          ),
        ),
      );

      expect(find.text('Katta yangilik'), findsOneWidget);
      expect(find.text('Muhim fikr'), findsOneWidget);
      expect(find.text('Oddiy matn qismi.'), findsOneWidget);
    });

    testWidgets('FormattedTextEditingController preserves 1:1 character length and AppRichContentView updates blocks cleanly', (tester) async {
      const sample = '## Sarlavha\n> Iqtibos\n• Element\n`kod` va [Geters](https://geters.uz)';
      final controller = FormattedTextEditingController(text: sample);
      addTearDown(controller.dispose);

      late BuildContext capturedContext;
      String currentContent = '<p>Birinchi <b>matn</b></p>';
      late StateSetter setContentState;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                capturedContext = context;
                setContentState = setState;
                return AppRichContentView(
                  content: currentContent,
                  isDark: false,
                );
              },
            ),
          ),
        ),
      );

      final span = controller.buildTextSpan(
        context: capturedContext,
        style: const TextStyle(fontSize: 15),
        withComposing: false,
      );
      expect(span.toPlainText().length, sample.length);
      expect(find.textContaining('Birinchi'), findsOneWidget);

      setContentState(() => currentContent = '## Yangi blok\n\nIkkinchi matn');
      await tester.pump();
      expect(find.text('Yangi blok'), findsOneWidget);
      expect(find.text('Ikkinchi matn'), findsOneWidget);

      expect(ContentUtils.stripHtml('<p>Salom <b>Geters</b></p>'), 'Salom Geters');
      expect(ContentUtils.stripHtml('<p>Salom <b>Geters</b></p>'), 'Salom Geters');
    });

    test('ContentUtils converts valid/schemeless links and strips broken placeholders', () {
      expect(
        ContentUtils.markdownToHtml('Tashrif: [Geters](https://geters.uz)'),
        '<p>Tashrif: <a href="https://geters.uz" target="_blank" rel="noopener noreferrer">Geters</a></p>',
      );
      expect(
        ContentUtils.markdownToHtml('Sayt: [Geters](geters.uz)'),
        '<p>Sayt: <a href="https://geters.uz" target="_blank" rel="noopener noreferrer">Geters</a></p>',
      );
      expect(
        ContentUtils.markdownToHtml('Test: [Havola](https://)'),
        '<p>Test: Havola</p>',
      );
    });

    testWidgets('CreatePostFormatToolbar link button opens dialog and inserts normalized link', (tester) async {
      final controller = FormattedTextEditingController(text: 'Batafsil: ');
      addTearDown(controller.dispose);
      controller.selection = TextSelection.collapsed(offset: controller.text.length);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CreatePostFormatToolbar(
              controller: controller,
              isDark: false,
            ),
          ),
        ),
      );

      await tester.tap(find.byIcon(Icons.link_rounded));
      await tester.pumpAndSettle();

      expect(find.text('Havola qo‘shish'), findsOneWidget);

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Geters');
      await tester.enterText(fields.at(1), 'geters.uz');
      await tester.tap(find.text('Qo‘shish'));
      await tester.pumpAndSettle();

      expect(controller.text, 'Batafsil: [Geters](https://geters.uz)');
    });

    testWidgets('AppRichContentView renders markdown and bare links cleanly', (tester) async {
      const content = '<p><a href="https://geters.uz">Geters sayti</a> va https://example.org/docs</p>';

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppRichContentView(
              content: content,
              isDark: false,
            ),
          ),
        ),
      );

      expect(find.textContaining('Geters sayti'), findsOneWidget);
      expect(find.textContaining('https://example.org/docs'), findsOneWidget);
      expect(find.textContaining('[Geters sayti]'), findsNothing);
    });
  });
}
