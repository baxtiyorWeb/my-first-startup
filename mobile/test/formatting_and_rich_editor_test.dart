import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/rich_text/rich_text_document.dart';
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

      expect(md.contains(RegExp(r'^\s*\*\*\s*$', multiLine: true)), isFalse);
      expect(md.contains('### **'), isFalse);
      expect(md.contains(RegExp(r'\s+\*\*$', multiLine: true)), isFalse);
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
  });

  group('Zero-Markdown WYSIWYG FormattedTextEditingController', () {
    test('applyFormat toggles bold without injecting raw ** into text', () {
      final controller = FormattedTextEditingController(text: 'Dasturchilik kelajagi');
      addTearDown(controller.dispose);
      controller.selection = const TextSelection(baseOffset: 0, extentOffset: 12);

      controller.applyFormat('**', '**');
      expect(controller.text, 'Dasturchilik kelajagi');
      expect(controller.text.contains('**'), isFalse);
      expect(controller.isMarkActive(RichInlineMark.bold), isTrue);
      expect(controller.toHtml(), contains('<b>Dasturchilik</b> kelajagi'));

      controller.applyFormat('**', '**');
      expect(controller.isMarkActive(RichInlineMark.bold), isFalse);
      expect(controller.text, 'Dasturchilik kelajagi');
    });

    test('applyLinePrefix toggles H2 and Quote without injecting raw ## or >', () {
      final controller = FormattedTextEditingController(text: 'Sarlavha matni');
      addTearDown(controller.dispose);
      controller.selection = const TextSelection.collapsed(offset: 4);

      controller.applyLinePrefix('## ');
      expect(controller.text, 'Sarlavha matni');
      expect(controller.currentBlockType, RichBlockType.heading2);
      expect(controller.toHtml(), '<h2>Sarlavha matni</h2>');

      // Toggle off back to paragraph
      controller.applyLinePrefix('## ');
      expect(controller.currentBlockType, RichBlockType.paragraph);

      // Apply quote without '>' leakage
      controller.applyLinePrefix('> ');
      expect(controller.text, 'Sarlavha matni');
      expect(controller.currentBlockType, RichBlockType.blockquote);
      expect(controller.toHtml(), '<blockquote>Sarlavha matni</blockquote>');
    });

    test('insertLink inserts clean visible text with zero [label](url) syntax', () {
      final controller = FormattedTextEditingController(text: 'Tashrif buyuring: ');
      addTearDown(controller.dispose);
      controller.selection = TextSelection.collapsed(offset: controller.text.length);

      controller.insertLink(defaultLabel: 'Geters', defaultUrl: 'https://geters.uz');
      expect(controller.text, 'Tashrif buyuring: Geters');
      expect(controller.text.contains('['), isFalse);
      expect(controller.text.contains('https://'), isFalse);
      expect(
        controller.toHtml(),
        '<p>Tashrif buyuring: <a href="https://geters.uz">Geters</a></p>',
      );
    });

    test('collapsed typing mark applies bold to newly typed characters and undo/redo restores state', () {
      final controller = FormattedTextEditingController(text: 'Salom ');
      addTearDown(controller.dispose);
      controller.selection = TextSelection.collapsed(offset: controller.text.length);

      controller.toggleMark(RichInlineMark.bold);
      expect(controller.isMarkActive(RichInlineMark.bold), isTrue);

      controller.value = const TextEditingValue(
        text: 'Salom Geters',
        selection: TextSelection.collapsed(offset: 12),
      );

      expect(controller.toHtml(), '<p>Salom <b>Geters</b></p>');
      expect(controller.canUndo, isTrue);

      controller.undo();
      expect(controller.text, 'Salom ');
      expect(controller.canRedo, isTrue);

      controller.redo();
      expect(controller.text, 'Salom Geters');
      expect(controller.toHtml(), '<p>Salom <b>Geters</b></p>');
    });

    test('loadHtml strips raw markdown/HTML delimiters and preserves clean visual editor text', () {
      final controller = FormattedTextEditingController();
      addTearDown(controller.dispose);

      controller.loadHtml('<h2>Yangilik</h2><p>Bu <b>qalin</b> va <a href="https://example.org">sayt</a></p>');
      expect(controller.text, 'Yangilik\nBu qalin va sayt');
      expect(controller.text.contains('##'), isFalse);
      expect(controller.text.contains('**'), isFalse);
      expect(controller.text.contains('[sayt]'), isFalse);

      final doc = controller.toDocument();
      expect(doc.blocks.length, 2);
      expect(doc.blocks[0].type, RichBlockType.heading2);
      expect(doc.blocks[1].type, RichBlockType.paragraph);
      expect(doc.blocks[1].spans.last.href, 'https://example.org');
    });
  });

  group('Cross-Platform RichTextDocument Parity (Shared Fixtures)', () {
    test('round-trips shared/rich-text-fixtures.json with zero semantic loss', () {
      final fixtureFile = File('../shared/rich-text-fixtures.json');
      expect(fixtureFile.existsSync(), isTrue);

      final fixtures = jsonDecode(fixtureFile.readAsStringSync()) as Map<String, dynamic>;
      final richArticleJson = fixtures['richArticle'] as Map<String, dynamic>;
      final doc = RichTextDocument.fromJson(richArticleJson);

      expect(doc.version, 1);
      expect(doc.blocks.length, 7);
      expect(doc.toPlainText(), contains('O‘zbekistonda Go-Getters 🚀'));

      final html = doc.toHtml();
      final reparsed = RichTextDocument.fromHtml(html);

      expect(reparsed.blocks.length, doc.blocks.length);
      expect(reparsed.blocks[0].type, RichBlockType.heading2);
      expect(reparsed.blocks[1].type, RichBlockType.heading3);
      expect(reparsed.blocks[3].type, RichBlockType.blockquote);
      expect(reparsed.blocks[4].type, RichBlockType.bulletList);
      expect(reparsed.blocks[5].type, RichBlockType.orderedList);
      expect(reparsed.blocks[6].type, RichBlockType.codeBlock);
      expect(reparsed.toHtml(), html);

      final legacyMdDoc = RichTextDocument.fromHtml(fixtures['legacyMarkdown'] as String);
      expect(legacyMdDoc.blocks.first.type, RichBlockType.heading2);
      expect(legacyMdDoc.toHtml(), contains('<a href="https://geters.uz"'));
    });
  });

  group('Formatting Toolbar & AppRichContentView Widgets', () {
    testWidgets('CreatePostFormatToolbar bold toggle updates styling without raw **', (tester) async {
      final controller = FormattedTextEditingController(text: 'Test matn');
      addTearDown(controller.dispose);
      controller.selection = const TextSelection(baseOffset: 0, extentOffset: 4);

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
      expect(find.byIcon(Icons.format_list_numbered_rounded), findsOneWidget);
      expect(find.byIcon(Icons.undo_rounded), findsOneWidget);

      await tester.tap(find.byIcon(Icons.format_bold_rounded));
      await tester.pump();

      expect(controller.text, 'Test matn');
      expect(controller.isMarkActive(RichInlineMark.bold), isTrue);
      expect(controller.toHtml(), '<p><b>Test</b> matn</p>');
    });

    testWidgets('CreatePostFormatToolbar link button inserts clean visual link without raw Markdown', (tester) async {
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

      expect(controller.text, 'Batafsil: Geters');
      expect(controller.text.contains('['), isFalse);
      expect(
        controller.toHtml(),
        '<p>Batafsil: <a href="https://geters.uz">Geters</a></p>',
      );
    });

    testWidgets('AppRichContentView renders headings, quotes, ordered lists, and paragraphs', (tester) async {
      const content = '<h2>Katta yangilik</h2><blockquote>Muhim fikr</blockquote><ol><li>Birinchi</li><li>Ikkinchi</li></ol><p>Oddiy matn qismi.</p>';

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
      expect(find.text('1.'), findsOneWidget);
      expect(find.text('Birinchi'), findsOneWidget);
      expect(find.text('Oddiy matn qismi.'), findsOneWidget);
    });

    testWidgets('FormattedTextEditingController preserves 1:1 character length with IME composing & AppRichContentView updates', (tester) async {
      final controller = FormattedTextEditingController();
      addTearDown(controller.dispose);
      controller.loadHtml('<h2>Sarlavha</h2><blockquote>Iqtibos</blockquote><ul><li>Element</li></ul><p><code>kod</code> va <a href="https://geters.uz">Geters</a></p>');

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

      controller.value = TextEditingValue(
        text: controller.text,
        selection: TextSelection.collapsed(offset: controller.text.length),
        composing: const TextRange(start: 0, end: 5),
      );
      final span = controller.buildTextSpan(
        context: capturedContext,
        style: const TextStyle(fontSize: 15),
        withComposing: true,
      );
      expect(span.toPlainText().length, controller.text.length);
      expect(find.textContaining('Birinchi'), findsOneWidget);

      setContentState(() => currentContent = '## Yangi blok\n\nIkkinchi matn');
      await tester.pump();
      expect(find.text('Yangi blok'), findsOneWidget);
      expect(find.text('Ikkinchi matn'), findsOneWidget);

      expect(ContentUtils.stripHtml('<p>Salom <b>Geters</b></p>'), 'Salom Geters');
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

    testWidgets('Feed preview & detail render headings, italics, empty code, and deep headings with zero leaked markers', (tester) async {
      const sampleHtml =
          "<h2>Assalomu Alaykum hammaga zo'rma</h2>\n<h3>nima gaplar</h3>\n<p><i>hamma zo'r</i></p>";
      final doc = RichTextDocument.fromHtml(sampleHtml);
      final compact = RichInlineTextHelper.toCompactMarkdownPreview(sampleHtml);
      expect(compact.contains('#'), isFalse);
      expect(compact.contains('`'), isFalse);
      expect(
        TextSpan(
          children: RichInlineTextHelper.buildInlineSpans(
            tokens: RichInlineTextHelper.tokenizeInline(compact),
            baseStyle: const TextStyle(fontSize: 14.5),
            isDark: true,
            recognizersOut: <TapGestureRecognizer>[],
          ),
        ).toPlainText().contains('*'),
        isFalse,
      );

      final recognizers = <TapGestureRecognizer>[];
      addTearDown(() {
        for (final r in recognizers) {
          r.dispose();
        }
      });
      final previewSpans = RichInlineTextHelper.buildDocumentPreviewSpans(
        doc: doc,
        baseStyle: const TextStyle(fontSize: 14.5),
        isDark: true,
        recognizersOut: recognizers,
      );
      final rootSpan = TextSpan(children: previewSpans);
      final visible = rootSpan.toPlainText();
      expect(visible, contains("Assalomu Alaykum hammaga zo'rma"));
      expect(visible, contains('nima gaplar'));
      expect(visible, contains("hamma zo'r"));
      expect(visible.contains('#'), isFalse);
      expect(visible.contains('>'), isFalse);
      expect(visible.contains('`'), isFalse);
      expect(visible.contains('*'), isFalse);

      final h2Span = previewSpans.first as TextSpan;
      expect(h2Span.style?.fontWeight, FontWeight.w800);
      final italicSpan = previewSpans.last as TextSpan;
      expect(italicSpan.style?.fontStyle, FontStyle.italic);

      final emptyArtifactsDoc = RichTextDocument.fromHtml(
        '<code></code><p>``</p><h4>Deep heading</h4>',
      );
      expect(emptyArtifactsDoc.toPlainText(), 'Deep heading');
      expect(emptyArtifactsDoc.toHtml(), '<h3>Deep heading</h3>');
      expect(
        RichInlineTextHelper.toCompactMarkdownPreview('<code></code>\n<p>``</p>'),
        '',
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppRichContentView(
              content: sampleHtml,
              isDark: true,
            ),
          ),
        ),
      );
      expect(find.text("Assalomu Alaykum hammaga zo'rma"), findsOneWidget);
      expect(find.text('nima gaplar'), findsOneWidget);
      expect(find.text("hamma zo'r"), findsOneWidget);
      expect(find.textContaining('##'), findsNothing);
    });
  });
}
