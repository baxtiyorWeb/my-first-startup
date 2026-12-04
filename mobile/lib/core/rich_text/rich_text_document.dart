import '../utils/formatters.dart';

const int kRichTextVersion = 1;

enum RichInlineMark {
  bold('bold'),
  italic('italic'),
  code('code'),
  strike('strike'),
  highlight('highlight');

  final String wireName;
  const RichInlineMark(this.wireName);

  static RichInlineMark? fromWire(String? raw) {
    if (raw == null) return null;
    for (final m in values) {
      if (m.wireName == raw) return m;
    }
    return null;
  }
}

enum RichBlockType {
  paragraph,
  heading2,
  heading3,
  blockquote,
  bulletList,
  orderedList,
  codeBlock,
}

class RichTextSpan {
  final String text;
  final Set<RichInlineMark> marks;
  final String? href;

  const RichTextSpan({
    required this.text,
    this.marks = const <RichInlineMark>{},
    this.href,
  });

  RichTextSpan copyWith({
    String? text,
    Set<RichInlineMark>? marks,
    String? href,
    bool clearHref = false,
  }) {
    return RichTextSpan(
      text: text ?? this.text,
      marks: marks ?? this.marks,
      href: clearHref ? null : (href ?? this.href),
    );
  }

  factory RichTextSpan.fromJson(Map<String, dynamic> json) {
    final rawMarks = json['marks'];
    final marks = <RichInlineMark>{};
    if (rawMarks is List) {
      for (final item in rawMarks) {
        final m = RichInlineMark.fromWire(item?.toString());
        if (m != null) marks.add(m);
      }
    }
    final rawHref = json['href']?.toString();
    final safeHref = rawHref != null && rawHref.isNotEmpty
        ? ContentUtils.normalizeSafeHref(rawHref)
        : null;
    return RichTextSpan(
      text: json['text']?.toString() ?? '',
      marks: marks,
      href: safeHref,
    );
  }

  Map<String, dynamic> toJson() {
    final sortedMarks = marks.map((m) => m.wireName).toList()..sort();
    return {
      'text': text,
      if (sortedMarks.isNotEmpty) 'marks': sortedMarks,
      if (href != null && href!.isNotEmpty) 'href': href,
    };
  }

  bool sameStyleAs(RichTextSpan other) {
    if ((href ?? '') != (other.href ?? '')) return false;
    if (marks.length != other.marks.length) return false;
    return marks.containsAll(other.marks);
  }
}

class RichTextBlock {
  final RichBlockType type;
  final List<RichTextSpan> spans;
  final List<List<RichTextSpan>> items;
  final String code;

  const RichTextBlock({
    required this.type,
    this.spans = const <RichTextSpan>[],
    this.items = const <List<RichTextSpan>>[],
    this.code = '',
  });

  factory RichTextBlock.paragraph(List<RichTextSpan> spans) => RichTextBlock(
        type: RichBlockType.paragraph,
        spans: normalizeRichSpans(spans),
      );

  factory RichTextBlock.heading(int level, List<RichTextSpan> spans) =>
      RichTextBlock(
        type: level == 3 ? RichBlockType.heading3 : RichBlockType.heading2,
        spans: normalizeRichSpans(spans),
      );

  factory RichTextBlock.blockquote(List<RichTextSpan> spans) => RichTextBlock(
        type: RichBlockType.blockquote,
        spans: normalizeRichSpans(spans),
      );

  factory RichTextBlock.bulletList(List<List<RichTextSpan>> items) =>
      RichTextBlock(
        type: RichBlockType.bulletList,
        items: items.map(normalizeRichSpans).toList(growable: false),
      );

  factory RichTextBlock.orderedList(List<List<RichTextSpan>> items) =>
      RichTextBlock(
        type: RichBlockType.orderedList,
        items: items.map(normalizeRichSpans).toList(growable: false),
      );

  factory RichTextBlock.codeBlock(String code) => RichTextBlock(
        type: RichBlockType.codeBlock,
        code: code,
      );

  static RichTextBlock? fromJson(Map<String, dynamic> json) {
    final type = json['type']?.toString();
    switch (type) {
      case 'paragraph':
        return RichTextBlock.paragraph(_parseSpansJson(json['spans']));
      case 'heading':
        final level = (json['level'] as num?)?.toInt() == 3 ? 3 : 2;
        return RichTextBlock.heading(level, _parseSpansJson(json['spans']));
      case 'blockquote':
        return RichTextBlock.blockquote(_parseSpansJson(json['spans']));
      case 'bullet_list':
        return RichTextBlock.bulletList(_parseItemsJson(json['items']));
      case 'ordered_list':
        return RichTextBlock.orderedList(_parseItemsJson(json['items']));
      case 'code_block':
        return RichTextBlock.codeBlock(json['code']?.toString() ?? '');
      default:
        return null;
    }
  }

  Map<String, dynamic> toJson() {
    switch (type) {
      case RichBlockType.paragraph:
        return {
          'type': 'paragraph',
          'spans': spans.map((s) => s.toJson()).toList(growable: false),
        };
      case RichBlockType.heading2:
        return {
          'type': 'heading',
          'level': 2,
          'spans': spans.map((s) => s.toJson()).toList(growable: false),
        };
      case RichBlockType.heading3:
        return {
          'type': 'heading',
          'level': 3,
          'spans': spans.map((s) => s.toJson()).toList(growable: false),
        };
      case RichBlockType.blockquote:
        return {
          'type': 'blockquote',
          'spans': spans.map((s) => s.toJson()).toList(growable: false),
        };
      case RichBlockType.bulletList:
        return {
          'type': 'bullet_list',
          'items': items
              .map((item) => item.map((s) => s.toJson()).toList(growable: false))
              .toList(growable: false),
        };
      case RichBlockType.orderedList:
        return {
          'type': 'ordered_list',
          'items': items
              .map((item) => item.map((s) => s.toJson()).toList(growable: false))
              .toList(growable: false),
        };
      case RichBlockType.codeBlock:
        return {
          'type': 'code_block',
          'code': code,
        };
    }
  }

  static List<RichTextSpan> _parseSpansJson(dynamic raw) {
    if (raw is! List) return const <RichTextSpan>[];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(RichTextSpan.fromJson)
        .where((s) => s.text.isNotEmpty)
        .toList(growable: false);
  }

  static List<List<RichTextSpan>> _parseItemsJson(dynamic raw) {
    if (raw is! List) return const <List<RichTextSpan>>[];
    return raw
        .whereType<List>()
        .map(
          (item) => item
              .whereType<Map<String, dynamic>>()
              .map(RichTextSpan.fromJson)
              .where((s) => s.text.isNotEmpty)
              .toList(growable: false),
        )
        .toList(growable: false);
  }
}

List<RichTextSpan> normalizeRichSpans(List<RichTextSpan> raw) {
  final merged = <RichTextSpan>[];
  for (final span in raw) {
    if (span.text.isEmpty) continue;
    final cleanHref =
        (span.href != null && span.href!.isNotEmpty)
            ? ContentUtils.normalizeSafeHref(span.href!)
            : null;
    final clean = RichTextSpan(
      text: span.text,
      marks: Set<RichInlineMark>.unmodifiable(span.marks),
      href: cleanHref,
    );
    if (merged.isNotEmpty && merged.last.sameStyleAs(clean)) {
      final prev = merged.removeLast();
      merged.add(prev.copyWith(text: '${prev.text}${clean.text}'));
    } else {
      merged.add(clean);
    }
  }
  return List<RichTextSpan>.unmodifiable(merged);
}

/// Canonical cross-platform rich-text document (`version == 1`) matching
/// `web/lib/rich-text/document.ts`.
class RichTextDocument {
  final int version;
  final List<RichTextBlock> blocks;

  const RichTextDocument({
    this.version = kRichTextVersion,
    this.blocks = const <RichTextBlock>[],
  });

  bool get isEmpty => toPlainText().trim().isEmpty;

  bool get hasRichFormatting => blocks.any(
        (b) =>
            b.type != RichBlockType.paragraph ||
            b.spans.any((s) => s.marks.isNotEmpty || s.href != null),
      );

  factory RichTextDocument.fromJson(Map<String, dynamic> json) {
    final version = (json['version'] as num?)?.toInt() ?? kRichTextVersion;
    final rawBlocks = json['blocks'];
    final blocks = <RichTextBlock>[];
    if (rawBlocks is List) {
      for (final item in rawBlocks) {
        if (item is Map<String, dynamic>) {
          final parsed = RichTextBlock.fromJson(item);
          if (parsed != null) blocks.add(parsed);
        }
      }
    }
    return RichTextDocument(
      version: version == kRichTextVersion ? version : kRichTextVersion,
      blocks: List<RichTextBlock>.unmodifiable(blocks),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'version': version,
      'blocks': blocks.map((b) => b.toJson()).toList(growable: false),
    };
  }

  /// Parses semantic HTML, plain text with `\n`, or legacy Markdown into
  /// a normalized `RichTextDocument` v1.
  factory RichTextDocument.fromHtml(String raw) {
    final input = raw.trim();
    if (input.isEmpty) {
      return const RichTextDocument(blocks: <RichTextBlock>[]);
    }

    if (!_hasHtmlTagRegex.hasMatch(input)) {
      return RichTextDocument(
        blocks: _parseMarkdownToBlocks(ContentUtils.decodeHtmlEntities(input)),
      );
    }

    final blocks = <RichTextBlock>[];
    int lastIndex = 0;

    void pushLoose(String segment) {
      final trimmed = segment.trim();
      if (trimmed.isEmpty) return;
      final spans = _parseInlineHtml(trimmed);
      if (spans.isNotEmpty) blocks.add(RichTextBlock.paragraph(spans));
    }

    for (final match in _htmlBlockRegex.allMatches(input)) {
      if (match.start > lastIndex) {
        pushLoose(input.substring(lastIndex, match.start));
      }

      final tag = (match.group(1) ?? '').toLowerCase();
      final inner = match.group(2) ?? '';

      if (tag == 'h1' || tag == 'h2') {
        final spans = _parseInlineHtml(inner);
        if (spans.isNotEmpty) blocks.add(RichTextBlock.heading(2, spans));
      } else if (tag == 'h3' || tag == 'h4' || tag == 'h5' || tag == 'h6') {
        final spans = _parseInlineHtml(inner);
        if (spans.isNotEmpty) blocks.add(RichTextBlock.heading(3, spans));
      } else if (tag == 'blockquote') {
        final cleaned = inner
            .replaceAll(_quoteInnerParagraphSplitRegex, '<br />')
            .replaceAll(_quoteOuterParagraphRegex, '');
        final spans = _parseInlineHtml(cleaned);
        if (spans.isNotEmpty) blocks.add(RichTextBlock.blockquote(spans));
      } else if (tag == 'pre') {
        final codeInner = inner.replaceAll(_codeTagWrapRegex, '');
        final code = ContentUtils.decodeHtmlEntities(
          codeInner
              .replaceAll(_brRegex, '\n')
              .replaceAll(_anyTagRegex, ''),
        ).trim();
        if (code.isNotEmpty) blocks.add(RichTextBlock.codeBlock(code));
      } else if (tag == 'ul' || tag == 'ol') {
        final items = <List<RichTextSpan>>[];
        for (final li in _liRegex.allMatches(inner)) {
          final spans = _parseInlineHtml(li.group(1) ?? '');
          if (spans.isNotEmpty) items.add(spans);
        }
        if (items.isNotEmpty) {
          blocks.add(
            tag == 'ol'
                ? RichTextBlock.orderedList(items)
                : RichTextBlock.bulletList(items),
          );
        }
      } else {
        final spans = _parseInlineHtml(inner);
        if (spans.isNotEmpty) {
          final isPlain = spans.every((s) => s.marks.isEmpty && s.href == null);
          final plain = isPlain ? spans.map((s) => s.text).join().trim() : '';
          if (isPlain && _legacyMdBlockTriggerRegex.hasMatch(plain)) {
            blocks.addAll(_parseMarkdownToBlocks(plain));
          } else {
            blocks.add(RichTextBlock.paragraph(spans));
          }
        } else if (_brRegex.hasMatch(inner) || inner.trim().isEmpty) {
          blocks.add(RichTextBlock.paragraph(const <RichTextSpan>[]));
        }
      }

      lastIndex = match.end;
    }

    if (lastIndex < input.length) {
      pushLoose(input.substring(lastIndex));
    }

    return RichTextDocument(blocks: List<RichTextBlock>.unmodifiable(blocks));
  }

  /// Deterministic semantic HTML serialization identical to `renderDocumentToHtml` on Web.
  String toHtml() {
    if (blocks.isEmpty) return '';
    final parts = <String>[];
    for (final block in blocks) {
      switch (block.type) {
        case RichBlockType.heading2:
          final inner = normalizeRichSpans(block.spans).map(_renderSpanHtml).join();
          if (inner.trim().isNotEmpty) parts.add('<h2>$inner</h2>');
        case RichBlockType.heading3:
          final inner = normalizeRichSpans(block.spans).map(_renderSpanHtml).join();
          if (inner.trim().isNotEmpty) parts.add('<h3>$inner</h3>');
        case RichBlockType.paragraph:
          parts.add('<p>${_renderSpansHtml(block.spans)}</p>');
        case RichBlockType.blockquote:
          final inner = _renderSpansHtml(block.spans);
          if (inner != '<br />') parts.add('<blockquote>$inner</blockquote>');
        case RichBlockType.bulletList:
          final lis = block.items
              .map((i) => '<li>${normalizeRichSpans(i).map(_renderSpanHtml).join()}</li>')
              .join();
          if (lis.isNotEmpty) parts.add('<ul>$lis</ul>');
        case RichBlockType.orderedList:
          final lis = block.items
              .map((i) => '<li>${normalizeRichSpans(i).map(_renderSpanHtml).join()}</li>')
              .join();
          if (lis.isNotEmpty) parts.add('<ol>$lis</ol>');
        case RichBlockType.codeBlock:
          final code = block.code.replaceAll('\r\n', '\n');
          if (code.trim().isNotEmpty) {
            parts.add('<pre><code>${_escapeHtml(code)}</code></pre>');
          }
      }
    }
    return parts.join('\n');
  }

  String toPlainText() {
    final buf = <String>[];
    for (final block in blocks) {
      switch (block.type) {
        case RichBlockType.heading2:
        case RichBlockType.heading3:
        case RichBlockType.paragraph:
        case RichBlockType.blockquote:
          final t = block.spans.map((s) => s.text).join();
          if (t.isNotEmpty) buf.add(t);
        case RichBlockType.bulletList:
        case RichBlockType.orderedList:
          final t = block.items
              .map((item) => item.map((s) => s.text).join())
              .where((s) => s.isNotEmpty)
              .join('\n');
          if (t.isNotEmpty) buf.add(t);
        case RichBlockType.codeBlock:
          if (block.code.isNotEmpty) buf.add(block.code);
      }
    }
    return buf.join('\n\n').trim();
  }

  static final RegExp _hasHtmlTagRegex = RegExp(
    r'<(?:h[1-6]|p|div|blockquote|pre|code|ul|ol|li|b|strong|i|em|s|del|mark|a|br)\b[^>]*>',
    caseSensitive: false,
  );
  static final RegExp _htmlBlockRegex = RegExp(
    r'<(h[1-6]|blockquote|pre|ul|ol|p|div)\b[^>]*>([\s\S]*?)</\1>',
    caseSensitive: false,
  );
  static final RegExp _liRegex = RegExp(
    r'<li\b[^>]*>([\s\S]*?)</li>',
    caseSensitive: false,
  );
  static final RegExp _brRegex = RegExp(r'<br\s*/?>', caseSensitive: false);
  static final RegExp _anyTagRegex = RegExp(r'<[^>]+>');
  static final RegExp _quoteInnerParagraphSplitRegex = RegExp(
    r'</p>\s*<p[^>]*>',
    caseSensitive: false,
  );
  static final RegExp _quoteOuterParagraphRegex = RegExp(
    r'^<p[^>]*>|</p>$',
    caseSensitive: false,
  );
  static final RegExp _codeTagWrapRegex = RegExp(
    r'^<code[^>]*>|</code>$',
    caseSensitive: false,
  );
  static final RegExp _htmlTokenRegex = RegExp(r'<[^>]+>|[^<]+');
  static final RegExp _closeTagRegex = RegExp(r'^</([a-z0-9]+)', caseSensitive: false);
  static final RegExp _openTagRegex = RegExp(r'^<([a-z0-9]+)([^>]*)>', caseSensitive: false);
  static final RegExp _hrefAttrRegex = RegExp(
    r'href\s*=\s*(?:"([^"]*)"|\x27([^\x27]*)\x27|([^\s>]+))',
    caseSensitive: false,
  );
  static final RegExp _inlineMdOrUrlRegex = RegExp(
    r'(\*\*[^*\n]+?\*\*)|(?<!\*)(\*[^*\n]+?\*)(?!\*)|(`[^`\n]+?`)|(~~[^~\n]+?~~)|(\[[^\[\]\n]+\]\([^\s\)\n]+\))|((?:https?:\/\/|www\.)[^\s<>\[\]]+)',
    caseSensitive: false,
  );
  static final RegExp _mdLinkExtractRegex = RegExp(r'^\[([^\[\]]+)\]\(([^\s\)]+)\)$');
  static final RegExp _trailingPunctRegex = RegExp(r'[.,;:!?]+$');
  static final RegExp _bulletPrefixRegex = RegExp(r'^[•\-]\s+');
  static final RegExp _orderedPrefixRegex = RegExp(r'^\d+\.\s+');
  static final RegExp _headingLineRegex = RegExp(r'^(#{1,6})\s+(.+)$');
  static final RegExp _legacyMdBlockTriggerRegex =
      RegExp(r'^(?:#{1,6}\s+|>\s+)', multiLine: true);
  static final RegExp _emptyInlineMarkerRegex =
      RegExp(r'(?<!`)``(?!`)|\*\*\*\*|~~~~');

  static bool _isInternalHref(String href) {
    if (href.startsWith('#') || (href.startsWith('/') && !href.startsWith('//'))) {
      return true;
    }
    final uri = Uri.tryParse(href);
    final host = (uri?.host ?? '').toLowerCase();
    return host == 'geters.uz' || host == 'www.geters.uz';
  }

  static String _escapeHtml(String value) {
    return value
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;');
  }

  static String _renderSpanHtml(RichTextSpan span) {
    if (span.text.isEmpty) return '';
    var rendered = _escapeHtml(span.text).replaceAll('\r\n', '\n').replaceAll('\n', '<br />');
    if (span.marks.contains(RichInlineMark.code)) rendered = '<code>$rendered</code>';
    if (span.marks.contains(RichInlineMark.bold)) rendered = '<b>$rendered</b>';
    if (span.marks.contains(RichInlineMark.italic)) rendered = '<i>$rendered</i>';
    if (span.marks.contains(RichInlineMark.strike)) rendered = '<s>$rendered</s>';
    if (span.marks.contains(RichInlineMark.highlight)) rendered = '<mark>$rendered</mark>';

    if (span.href != null && span.href!.isNotEmpty) {
      final safeHref = ContentUtils.normalizeSafeHref(span.href!);
      if (safeHref != null) {
        final attrs = _isInternalHref(safeHref)
            ? 'href="${_escapeHtml(safeHref)}"'
            : 'href="${_escapeHtml(safeHref)}" target="_blank" rel="noopener noreferrer nofollow"';
        rendered = '<a $attrs>$rendered</a>';
      }
    }
    return rendered;
  }

  static String _renderSpansHtml(List<RichTextSpan> spans) {
    final normalized = normalizeRichSpans(spans);
    if (normalized.isEmpty) return '<br />';
    final out = normalized.map(_renderSpanHtml).join();
    return out.isEmpty ? '<br />' : out;
  }

  static List<RichTextSpan> _parseInlineMarkdown(
    String text, [
    Set<RichInlineMark> inheritedMarks = const <RichInlineMark>{},
    String? inheritedHref,
  ]) {
    if (text.isEmpty) return const <RichTextSpan>[];
    final sanitized = text.replaceAll(_emptyInlineMarkerRegex, '');
    if (sanitized.isEmpty) return const <RichTextSpan>[];
    final out = <RichTextSpan>[];
    int lastIndex = 0;

    for (final match in _inlineMdOrUrlRegex.allMatches(sanitized)) {
      if (match.start > lastIndex) {
        out.add(RichTextSpan(
          text: sanitized.substring(lastIndex, match.start),
          marks: inheritedMarks,
          href: inheritedHref,
        ));
      }

      final full = match.group(0)!;
      if (match.group(1) != null) {
        out.addAll(_parseInlineMarkdown(
          full.substring(2, full.length - 2),
          {...inheritedMarks, RichInlineMark.bold},
          inheritedHref,
        ));
      } else if (match.group(2) != null) {
        out.addAll(_parseInlineMarkdown(
          full.substring(1, full.length - 1),
          {...inheritedMarks, RichInlineMark.italic},
          inheritedHref,
        ));
      } else if (match.group(3) != null) {
        out.add(RichTextSpan(
          text: full.substring(1, full.length - 1),
          marks: {...inheritedMarks, RichInlineMark.code},
          href: inheritedHref,
        ));
      } else if (match.group(4) != null) {
        out.addAll(_parseInlineMarkdown(
          full.substring(2, full.length - 2),
          {...inheritedMarks, RichInlineMark.strike},
          inheritedHref,
        ));
      } else if (match.group(5) != null) {
        final m = _mdLinkExtractRegex.firstMatch(full);
        final label = (m?.group(1) ?? '').trim();
        final normalized = ContentUtils.normalizeSafeHref(m?.group(2));
        if (normalized != null && label.isNotEmpty) {
          out.add(RichTextSpan(
            text: label,
            marks: inheritedMarks,
            href: normalized,
          ));
        } else {
          out.add(RichTextSpan(
            text: label.isNotEmpty ? label : full,
            marks: inheritedMarks,
            href: inheritedHref,
          ));
        }
      } else if (match.group(6) != null) {
        var bare = full;
        var trailing = '';
        final punct = _trailingPunctRegex.firstMatch(bare);
        if (punct != null) {
          trailing = punct.group(0)!;
          bare = bare.substring(0, bare.length - trailing.length);
        }
        if (bare.endsWith(')') && !bare.contains('(')) {
          trailing = ')$trailing';
          bare = bare.substring(0, bare.length - 1);
        }
        final normalized = ContentUtils.normalizeSafeHref(bare);
        if (normalized != null) {
          out.add(RichTextSpan(
            text: bare,
            marks: inheritedMarks,
            href: normalized,
          ));
        } else {
          out.add(RichTextSpan(text: bare));
        }
        if (trailing.isNotEmpty) {
          out.add(RichTextSpan(text: trailing));
        }
      }

      lastIndex = match.end;
    }

    if (lastIndex < sanitized.length) {
      out.add(RichTextSpan(
        text: sanitized.substring(lastIndex),
        marks: inheritedMarks,
        href: inheritedHref,
      ));
    }
    return normalizeRichSpans(out);
  }

  static List<RichTextSpan> _parseInlineHtml(String fragment) {
    final spans = <RichTextSpan>[];
    final stack = <_HtmlFrame>[];

    Set<RichInlineMark> currentMarks() {
      final s = <RichInlineMark>{};
      for (final f in stack) {
        s.addAll(f.marks);
      }
      return s;
    }

    String? currentHref() {
      for (int i = stack.length - 1; i >= 0; i--) {
        if (stack[i].href != null) return stack[i].href;
      }
      return null;
    }

    for (final match in _htmlTokenRegex.allMatches(fragment)) {
      final token = match.group(0)!;
      if (!token.startsWith('<')) {
        final decoded = ContentUtils.decodeHtmlEntities(token);
        if (decoded.isNotEmpty) {
          spans.addAll(_parseInlineMarkdown(decoded, currentMarks(), currentHref()));
        }
        continue;
      }

      if (_brRegex.hasMatch(token)) {
        spans.add(RichTextSpan(
          text: '\n',
          marks: currentMarks(),
          href: currentHref(),
        ));
        continue;
      }

      final closeMatch = _closeTagRegex.firstMatch(token);
      if (closeMatch != null) {
        final closeTag = closeMatch.group(1)!.toLowerCase();
        for (int i = stack.length - 1; i >= 0; i--) {
          if (stack[i].tag == closeTag) {
            stack.removeAt(i);
            break;
          }
        }
        continue;
      }

      final openMatch = _openTagRegex.firstMatch(token);
      if (openMatch == null) continue;
      if (token.trimRight().endsWith('/>')) continue;

      final tag = openMatch.group(1)!.toLowerCase();
      final attrs = openMatch.group(2) ?? '';
      final marks = <RichInlineMark>{};
      String? href;

      if (tag == 'b' || tag == 'strong') {
        marks.add(RichInlineMark.bold);
      } else if (tag == 'i' || tag == 'em') {
        marks.add(RichInlineMark.italic);
      } else if (tag == 'code') {
        marks.add(RichInlineMark.code);
      } else if (tag == 's' || tag == 'del') {
        marks.add(RichInlineMark.strike);
      } else if (tag == 'mark') {
        marks.add(RichInlineMark.highlight);
      } else if (tag == 'a') {
        final hrefMatch = _hrefAttrRegex.firstMatch(attrs);
        final rawHref = ContentUtils.decodeHtmlEntities(
          hrefMatch?.group(1) ?? hrefMatch?.group(2) ?? hrefMatch?.group(3) ?? '',
        );
        href = ContentUtils.normalizeSafeHref(rawHref);
      }

      stack.add(_HtmlFrame(tag: tag, marks: marks, href: href));
    }

    return normalizeRichSpans(spans);
  }

  static List<RichTextBlock> _parseMarkdownToBlocks(String md) {
    final lines = md.replaceAll('\r\n', '\n').split('\n');
    final blocks = <RichTextBlock>[];
    final paraLines = <String>[];
    final quoteLines = <String>[];
    final bulletItems = <String>[];
    final orderedItems = <String>[];
    final codeLines = <String>[];
    bool inCode = false;

    void flushPara() {
      if (paraLines.isEmpty) return;
      blocks.add(RichTextBlock.paragraph(_parseInlineMarkdown(paraLines.join('\n'))));
      paraLines.clear();
    }

    void flushQuote() {
      if (quoteLines.isEmpty) return;
      blocks.add(RichTextBlock.blockquote(_parseInlineMarkdown(quoteLines.join('\n'))));
      quoteLines.clear();
    }

    void flushBullet() {
      if (bulletItems.isEmpty) return;
      blocks.add(RichTextBlock.bulletList(bulletItems.map(_parseInlineMarkdown).toList()));
      bulletItems.clear();
    }

    void flushOrdered() {
      if (orderedItems.isEmpty) return;
      blocks.add(RichTextBlock.orderedList(orderedItems.map(_parseInlineMarkdown).toList()));
      orderedItems.clear();
    }

    void flushCode() {
      if (codeLines.isEmpty) return;
      blocks.add(RichTextBlock.codeBlock(codeLines.join('\n')));
      codeLines.clear();
    }

    for (final rawLine in lines) {
      final trimmed = rawLine.trim();
      if (trimmed.startsWith('```')) {
        flushPara();
        flushQuote();
        flushBullet();
        flushOrdered();
        if (inCode) {
          flushCode();
          inCode = false;
        } else {
          inCode = true;
        }
        continue;
      }
      if (inCode) {
        codeLines.add(rawLine);
        continue;
      }
      if (trimmed.isEmpty) {
        flushPara();
        flushQuote();
        flushBullet();
        flushOrdered();
        continue;
      }
      final headingMatch = _headingLineRegex.firstMatch(trimmed);
      if (headingMatch != null) {
        flushPara();
        flushQuote();
        flushBullet();
        flushOrdered();
        final level = (headingMatch.group(1)!.length >= 3) ? 3 : 2;
        blocks.add(
          RichTextBlock.heading(
            level,
            _parseInlineMarkdown(headingMatch.group(2)!.trim()),
          ),
        );
      } else if (trimmed.startsWith('>')) {
        flushPara();
        flushBullet();
        flushOrdered();
        quoteLines.add(
          trimmed.startsWith('> ') ? trimmed.substring(2).trim() : trimmed.substring(1).trim(),
        );
      } else if (_bulletPrefixRegex.hasMatch(trimmed)) {
        flushPara();
        flushQuote();
        flushOrdered();
        bulletItems.add(trimmed.replaceFirst(_bulletPrefixRegex, '').trim());
      } else if (_orderedPrefixRegex.hasMatch(trimmed)) {
        flushPara();
        flushQuote();
        flushBullet();
        orderedItems.add(trimmed.replaceFirst(_orderedPrefixRegex, '').trim());
      } else {
        flushQuote();
        flushBullet();
        flushOrdered();
        paraLines.add(rawLine);
      }
    }

    flushPara();
    flushQuote();
    flushBullet();
    flushOrdered();
    flushCode();

    return blocks;
  }
}

class _HtmlFrame {
  final String tag;
  final Set<RichInlineMark> marks;
  final String? href;

  const _HtmlFrame({
    required this.tag,
    required this.marks,
    this.href,
  });
}
