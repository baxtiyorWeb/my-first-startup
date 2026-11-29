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

    test('markdownToHtml converts markdown blocks to clean semantic HTML', () {
      const md = '## Katta sarlavha\n\n'
          'Bu **qalin matn** va *qiya matn*.\n\n'
          '> Bu muhim iqtibos\n\n'
          '• Ro\'yxat 1\n• Ro\'yxat 2\n\n'
          '[Geters](https://geters.uz)';

      final html = ContentUtils.markdownToHtml(md);

      expect(html, contains('<h2>Katta sarlavha</h2>'));
      expect(html, contains('<b>qalin matn</b>'));
      expect(html, contains('<i>qiya matn</i>'));
      expect(html, contains('<blockquote>Bu muhim iqtibos</blockquote>'));
      expect(html, contains('<ul><li>Ro\'yxat 1</li><li>Ro\'yxat 2</li></ul>'));
      expect(html, contains('<a href="https://geters.uz" target="_blank" rel="noopener noreferrer">Geters</a>'));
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
  });
}
