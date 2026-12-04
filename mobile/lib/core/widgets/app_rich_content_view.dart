import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../rich_text/rich_text_document.dart';
import '../theme/app_colors.dart';
import '../utils/formatters.dart';

/// Shared inline rich-text tokenizer and clickable-span builder used by both
/// [AppRichContentView] (detail view) and feed [PostCard] previews.
class RichInlineTextHelper {
  static final RegExp _linkMatchRegex =
      RegExp(r'^\[([^\[\]]+)\]\(([^\)\s]+)\)$');
  static final RegExp _trailingBarePunctRegex = RegExp(r'[.,;:!?]+$');
  static final RegExp _inlineRegex = RegExp(
    r'(\*\*[^\*\n]+?\*\*)|(?<!\*)(\*[^\*\n]+?\*)(?!\*)|(`[^`\n]+?`)|(~~[^~\n]+?~~)|(\[[^\[\]\n]+\]\([^\)\s\n]+\))|((?:https?:\/\/|www\.)[^\s<>\[\]]+)',
    caseSensitive: false,
  );
  static final RegExp _feedLinePrefixRegex =
      RegExp(r'^(?:#{1,6}\s+|>\s?|```.*$)', multiLine: true);
  static final RegExp _emptyInlineMarkerRegex =
      RegExp(r'(?<!`)``(?!`)|\*\*\*\*|~~~~');

  /// Prepares raw HTML/Markdown content for compact feed preview while retaining
  /// inline formatting (**bold**, *italic*, `code`, `[label](url)`, bare URLs).
  static String toCompactMarkdownPreview(String rawContent) {
    final md = ContentUtils.htmlToMarkdown(rawContent);
    if (md.isEmpty) return '';
    return md
        .split('\n')
        .map((line) {
          final trimmed = line.trim();
          if (trimmed.startsWith('```')) return '';
          return line
              .replaceFirst(_feedLinePrefixRegex, '')
              .replaceAll(_emptyInlineMarkerRegex, '');
        })
        .where((line) => line.trim().isNotEmpty || line.isEmpty)
        .join('\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  static List<RichInlineToken> tokenizeInline(String text) {
    if (text.isEmpty) return const [];
    final tokens = <RichInlineToken>[];
    int lastEnd = 0;

    for (final match in _inlineRegex.allMatches(text)) {
      if (match.start > lastEnd) {
        tokens.add(
          RichInlineToken.plain(text.substring(lastEnd, match.start)),
        );
      }

      final matched = match.group(0)!;
      if (match.group(1) != null) {
        tokens.add(
          RichInlineToken.bold(matched.substring(2, matched.length - 2)),
        );
      } else if (match.group(2) != null) {
        tokens.add(
          RichInlineToken.italic(matched.substring(1, matched.length - 1)),
        );
      } else if (match.group(3) != null) {
        tokens.add(
          RichInlineToken.code(matched.substring(1, matched.length - 1)),
        );
      } else if (match.group(4) != null) {
        tokens.add(
          RichInlineToken.strike(matched.substring(2, matched.length - 2)),
        );
      } else if (match.group(5) != null) {
        final linkMatch = _linkMatchRegex.firstMatch(matched);
        final label = (linkMatch?.group(1) ?? '').trim();
        final rawUrl = (linkMatch?.group(2) ?? '').trim();
        final normalized = ContentUtils.normalizeExternalUrl(rawUrl);
        if (normalized != null && label.isNotEmpty) {
          tokens.add(RichInlineToken.link(label, normalized));
        } else {
          tokens.add(RichInlineToken.plain(label.isNotEmpty ? label : matched));
        }
      } else if (match.group(6) != null) {
        var bare = matched;
        var trailing = '';
        final punctMatch = _trailingBarePunctRegex.firstMatch(bare);
        if (punctMatch != null) {
          trailing = punctMatch.group(0)!;
          bare = bare.substring(0, bare.length - trailing.length);
        }
        if (bare.endsWith(')') && !bare.contains('(')) {
          trailing = ')$trailing';
          bare = bare.substring(0, bare.length - 1);
        }
        final normalized = ContentUtils.normalizeExternalUrl(bare);
        if (normalized != null) {
          tokens.add(RichInlineToken.link(bare, normalized));
        } else {
          tokens.add(RichInlineToken.plain(bare));
        }
        if (trailing.isNotEmpty) {
          tokens.add(RichInlineToken.plain(trailing));
        }
      }

      lastEnd = match.end;
    }

    if (lastEnd < text.length) {
      tokens.add(RichInlineToken.plain(text.substring(lastEnd)));
    }

    return tokens;
  }

  static Future<void> openExternalUrl(String url) async {
    final normalized = ContentUtils.normalizeExternalUrl(url);
    if (normalized == null) return;
    final uri = Uri.tryParse(normalized);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // Ignore failures when no external browser/handler is installed.
    }
  }

  static List<InlineSpan> buildInlineSpans({
    required List<RichInlineToken> tokens,
    required TextStyle baseStyle,
    required bool isDark,
    required List<TapGestureRecognizer> recognizersOut,
    bool useCodePillWidget = true,
  }) {
    if (tokens.isEmpty) return const [];
    final accent = AppColors.accent(isDark);
    final codeSurface = AppColors.inputSurface(isDark);
    final boldColor =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;

    return tokens.map<InlineSpan>((token) {
      switch (token.kind) {
        case RichInlineKind.plain:
          return TextSpan(text: token.text, style: baseStyle);
        case RichInlineKind.bold:
          return TextSpan(
            text: token.text,
            style: baseStyle.copyWith(
              fontWeight: FontWeight.w800,
              color: boldColor,
            ),
          );
        case RichInlineKind.italic:
          return TextSpan(
            text: token.text,
            style: baseStyle.copyWith(fontStyle: FontStyle.italic),
          );
        case RichInlineKind.code:
          if (!useCodePillWidget) {
            return TextSpan(
              text: token.text,
              style: baseStyle.copyWith(
                fontFamily: 'monospace',
                fontSize: (baseStyle.fontSize ?? 14.5) * 0.92,
                color: accent,
                backgroundColor: codeSurface,
              ),
            );
          }
          return WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
              decoration: BoxDecoration(
                color: codeSurface,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                token.text,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: (baseStyle.fontSize ?? 15) * 0.9,
                  color: accent,
                ),
              ),
            ),
          );
        case RichInlineKind.strike:
          return TextSpan(
            text: token.text,
            style: baseStyle.copyWith(decoration: TextDecoration.lineThrough),
          );
        case RichInlineKind.link:
          final url = token.url ?? '';
          final recognizer = TapGestureRecognizer()
            ..onTap = () => openExternalUrl(url);
          recognizersOut.add(recognizer);
          return TextSpan(
            text: token.text,
            recognizer: recognizer,
            style: baseStyle.copyWith(
              color: accent,
              decoration: TextDecoration.underline,
              decorationColor: accent,
              fontWeight: FontWeight.w600,
            ),
          );
      }
    }).toList(growable: false);
  }

  /// Renders canonical [RichTextSpan] nodes with combined inline marks (`bold`,
  /// `italic`, `code`, `strike`, `highlight`) and clickable links.
  static List<InlineSpan> buildDocumentInlineSpans({
    required List<RichTextSpan> spans,
    required TextStyle baseStyle,
    required bool isDark,
    required List<TapGestureRecognizer> recognizersOut,
    bool useCodePillWidget = true,
  }) {
    if (spans.isEmpty) return const [];
    final accent = AppColors.accent(isDark);
    final codeSurface = AppColors.inputSurface(isDark);
    final boldColor =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
    final highlightColor = accent.withValues(alpha: isDark ? 0.28 : 0.20);

    final out = <InlineSpan>[];
    for (final span in spans) {
      if (span.text.isEmpty) continue;
      final isCode = span.marks.contains(RichInlineMark.code);
      final isBold = span.marks.contains(RichInlineMark.bold);
      final isItalic = span.marks.contains(RichInlineMark.italic);
      final isStrike = span.marks.contains(RichInlineMark.strike);
      final isHighlight = span.marks.contains(RichInlineMark.highlight);
      final href = span.href;

      if (isCode && useCodePillWidget && !span.text.contains('\n')) {
        Widget pill = Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
          decoration: BoxDecoration(
            color: codeSurface,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(
            span.text,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: (baseStyle.fontSize ?? 15) * 0.9,
              fontWeight: isBold ? FontWeight.w700 : null,
              fontStyle: isItalic ? FontStyle.italic : null,
              decoration: isStrike ? TextDecoration.lineThrough : null,
              color: accent,
            ),
          ),
        );
        if (href != null && href.isNotEmpty) {
          pill = GestureDetector(
            onTap: () => openExternalUrl(href),
            child: pill,
          );
        }
        out.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: pill,
          ),
        );
        continue;
      }

      var style = baseStyle;
      if (isBold) {
        style = style.copyWith(
          fontWeight: FontWeight.w800,
          color: baseStyle.color ?? boldColor,
        );
      }
      if (isItalic) {
        style = style.copyWith(fontStyle: FontStyle.italic);
      }
      if (isCode) {
        style = style.copyWith(
          fontFamily: 'monospace',
          fontSize: (style.fontSize ?? 14.5) * 0.92,
          color: accent,
          backgroundColor: codeSurface,
        );
      }
      if (isHighlight && !isCode) {
        style = style.copyWith(backgroundColor: highlightColor);
      }

      TapGestureRecognizer? recognizer;
      if (href != null && href.isNotEmpty) {
        recognizer = TapGestureRecognizer()..onTap = () => openExternalUrl(href);
        recognizersOut.add(recognizer);
        final decorations = <TextDecoration>[TextDecoration.underline];
        if (isStrike) decorations.add(TextDecoration.lineThrough);
        style = style.copyWith(
          color: accent,
          decoration: TextDecoration.combine(decorations),
          decorationColor: accent,
          fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
        );
      } else if (isStrike) {
        style = style.copyWith(decoration: TextDecoration.lineThrough);
      }

      out.add(
        TextSpan(
          text: span.text,
          style: style,
          recognizer: recognizer,
        ),
      );
    }
    return out;
  }

  /// Builds styled compact feed-preview spans directly from a canonical
  /// [RichTextDocument], eliminating raw Markdown delimiters (`##`, `>`, etc.).
  static List<InlineSpan> buildDocumentPreviewSpans({
    required RichTextDocument doc,
    required TextStyle baseStyle,
    required bool isDark,
    required List<TapGestureRecognizer> recognizersOut,
  }) {
    if (doc.blocks.isEmpty) return const [];
    final out = <InlineSpan>[];
    final primaryColor =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
    final accent = AppColors.accent(isDark);
    final codeSurface = AppColors.inputSurface(isDark);
    final baseFontSize = baseStyle.fontSize ?? 14.5;

    bool hasEmittedBlock = false;
    void appendSeparatorIfNeeded() {
      if (hasEmittedBlock) {
        out.add(TextSpan(text: '\n\n', style: baseStyle));
      }
    }

    for (final block in doc.blocks) {
      switch (block.type) {
        case RichBlockType.heading2:
          final h2Style = baseStyle.copyWith(
            fontSize: baseFontSize + 2,
            fontWeight: FontWeight.w800,
            color: primaryColor,
          );
          final spans = buildDocumentInlineSpans(
            spans: block.spans,
            baseStyle: h2Style,
            isDark: isDark,
            recognizersOut: recognizersOut,
            useCodePillWidget: false,
          );
          if (spans.isNotEmpty) {
            appendSeparatorIfNeeded();
            out.addAll(spans);
            hasEmittedBlock = true;
          }
        case RichBlockType.heading3:
          final h3Style = baseStyle.copyWith(
            fontSize: baseFontSize + 1,
            fontWeight: FontWeight.w700,
            color: primaryColor,
          );
          final spans = buildDocumentInlineSpans(
            spans: block.spans,
            baseStyle: h3Style,
            isDark: isDark,
            recognizersOut: recognizersOut,
            useCodePillWidget: false,
          );
          if (spans.isNotEmpty) {
            appendSeparatorIfNeeded();
            out.addAll(spans);
            hasEmittedBlock = true;
          }
        case RichBlockType.blockquote:
          final quoteStyle = baseStyle.copyWith(
            fontStyle: FontStyle.italic,
            color: isDark
                ? AppColors.textPrimaryDark
                : AppColors.textSecondaryLight,
          );
          final spans = buildDocumentInlineSpans(
            spans: block.spans,
            baseStyle: quoteStyle,
            isDark: isDark,
            recognizersOut: recognizersOut,
            useCodePillWidget: false,
          );
          if (spans.isNotEmpty) {
            appendSeparatorIfNeeded();
            out.add(
              TextSpan(
                text: '│ ',
                style: quoteStyle.copyWith(
                  color: accent,
                  fontStyle: FontStyle.normal,
                  fontWeight: FontWeight.w700,
                ),
              ),
            );
            out.addAll(spans);
            hasEmittedBlock = true;
          }
        case RichBlockType.paragraph:
          final spans = buildDocumentInlineSpans(
            spans: block.spans,
            baseStyle: baseStyle,
            isDark: isDark,
            recognizersOut: recognizersOut,
            useCodePillWidget: false,
          );
          if (spans.isNotEmpty) {
            appendSeparatorIfNeeded();
            out.addAll(spans);
            hasEmittedBlock = true;
          }
        case RichBlockType.bulletList:
          final itemBlocks = <List<InlineSpan>>[];
          for (final item in block.items) {
            final itemSpans = buildDocumentInlineSpans(
              spans: item,
              baseStyle: baseStyle,
              isDark: isDark,
              recognizersOut: recognizersOut,
              useCodePillWidget: false,
            );
            if (itemSpans.isNotEmpty) itemBlocks.add(itemSpans);
          }
          if (itemBlocks.isNotEmpty) {
            appendSeparatorIfNeeded();
            for (int i = 0; i < itemBlocks.length; i++) {
              if (i > 0) out.add(TextSpan(text: '\n', style: baseStyle));
              out.add(
                TextSpan(
                  text: '• ',
                  style: baseStyle.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              );
              out.addAll(itemBlocks[i]);
            }
            hasEmittedBlock = true;
          }
        case RichBlockType.orderedList:
          final itemBlocks = <List<InlineSpan>>[];
          for (final item in block.items) {
            final itemSpans = buildDocumentInlineSpans(
              spans: item,
              baseStyle: baseStyle,
              isDark: isDark,
              recognizersOut: recognizersOut,
              useCodePillWidget: false,
            );
            if (itemSpans.isNotEmpty) itemBlocks.add(itemSpans);
          }
          if (itemBlocks.isNotEmpty) {
            appendSeparatorIfNeeded();
            for (int i = 0; i < itemBlocks.length; i++) {
              if (i > 0) out.add(TextSpan(text: '\n', style: baseStyle));
              out.add(
                TextSpan(
                  text: '${i + 1}. ',
                  style: baseStyle.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              );
              out.addAll(itemBlocks[i]);
            }
            hasEmittedBlock = true;
          }
        case RichBlockType.codeBlock:
          if (block.code.trim().isNotEmpty) {
            appendSeparatorIfNeeded();
            out.add(
              TextSpan(
                text: block.code,
                style: baseStyle.copyWith(
                  fontFamily: 'monospace',
                  fontSize: baseFontSize * 0.9,
                  color: accent,
                  backgroundColor: codeSurface,
                ),
              ),
            );
            hasEmittedBlock = true;
          }
      }
    }

    return out;
  }
}

/// Renders rich formatted post content (Headings, Bold, Italic, Quotes, Lists,
/// Code blocks, and Links) from a canonical [RichTextDocument] or raw HTML/Markdown.
class AppRichContentView extends StatefulWidget {
  final String content;
  final RichTextDocument? contentDoc;
  final bool isDark;
  final TextStyle? baseStyle;

  const AppRichContentView({
    super.key,
    required this.content,
    this.contentDoc,
    required this.isDark,
    this.baseStyle,
  });

  @override
  State<AppRichContentView> createState() => _AppRichContentViewState();
}

class _AppRichContentViewState extends State<AppRichContentView> {
  late String _trimmedRaw;
  late List<RichTextBlock> _blocks;
  final List<TapGestureRecognizer> _recognizers = [];
  bool? _cachedIsDark;
  TextStyle? _cachedBaseStyle;
  List<Widget>? _cachedBlockWidgets;

  @override
  void initState() {
    super.initState();
    _recomputeBlocks();
  }

  @override
  void didUpdateWidget(covariant AppRichContentView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.content != oldWidget.content ||
        widget.contentDoc != oldWidget.contentDoc) {
      _recomputeBlocks();
    } else if (widget.isDark != oldWidget.isDark ||
        widget.baseStyle != oldWidget.baseStyle) {
      _invalidateRenderedCache();
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  void _invalidateRenderedCache() {
    _disposeRecognizers();
    _cachedBlockWidgets = null;
    _cachedIsDark = null;
    _cachedBaseStyle = null;
  }

  void _recomputeBlocks() {
    _invalidateRenderedCache();
    _trimmedRaw = widget.content.trim();
    if (widget.contentDoc != null) {
      _blocks = widget.contentDoc!.blocks;
      return;
    }
    if (_trimmedRaw.isEmpty) {
      _blocks = const [];
      return;
    }
    _blocks = RichTextDocument.fromHtml(_trimmedRaw).blocks;
  }

  @override
  Widget build(BuildContext context) {
    if ((widget.contentDoc == null && _trimmedRaw.isEmpty) || _blocks.isEmpty) {
      return const SizedBox.shrink();
    }

    final defaultStyle = widget.baseStyle ??
        TextStyle(
          fontSize: 15,
          height: 1.6,
          color: widget.isDark
              ? AppColors.textSecondaryDark
              : AppColors.textSecondaryLight,
        );

    if (_cachedBlockWidgets == null ||
        _cachedIsDark != widget.isDark ||
        _cachedBaseStyle != defaultStyle) {
      _disposeRecognizers();
      _cachedIsDark = widget.isDark;
      _cachedBaseStyle = defaultStyle;
      _cachedBlockWidgets = _blocks
          .map((block) => _renderBlock(block, defaultStyle))
          .whereType<Widget>()
          .toList(growable: false);
    }

    if (_cachedBlockWidgets!.isEmpty) {
      return const SizedBox.shrink();
    }

    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: _cachedBlockWidgets!,
      ),
    );
  }

  Widget? _renderBlock(RichTextBlock block, TextStyle baseStyle) {
    switch (block.type) {
      case RichBlockType.heading2:
        final headingStyle = TextStyle(
          fontSize: 18.5,
          fontWeight: FontWeight.w800,
          height: 1.35,
          letterSpacing: -0.3,
          color: widget.isDark
              ? AppColors.textPrimaryDark
              : AppColors.textPrimaryLight,
        );
        final inline = _buildInlineSpans(block.spans, headingStyle);
        if (inline.isEmpty) return null;
        return Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 8),
          child: Text.rich(
            TextSpan(children: inline, style: headingStyle),
          ),
        );

      case RichBlockType.heading3:
        final headingStyle = TextStyle(
          fontSize: 16.5,
          fontWeight: FontWeight.w700,
          height: 1.4,
          color: widget.isDark
              ? AppColors.textPrimaryDark
              : AppColors.textPrimaryLight,
        );
        final inline = _buildInlineSpans(block.spans, headingStyle);
        if (inline.isEmpty) return null;
        return Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 6),
          child: Text.rich(
            TextSpan(children: inline, style: headingStyle),
          ),
        );

      case RichBlockType.blockquote:
        final quoteStyle = TextStyle(
          fontSize: 14.5,
          fontStyle: FontStyle.italic,
          height: 1.55,
          color: widget.isDark
              ? AppColors.textPrimaryDark
              : AppColors.textPrimaryLight,
        );
        final inline = _buildInlineSpans(block.spans, quoteStyle);
        if (inline.isEmpty) return null;
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 10),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: widget.isDark
                ? AppColors.surfaceDarkSubtle
                : AppColors.surfaceLightElevated,
            borderRadius: const BorderRadius.only(
              topRight: Radius.circular(10),
              bottomRight: Radius.circular(10),
            ),
            border: Border(
              left: BorderSide(
                color: AppColors.accent(widget.isDark),
                width: 3.5,
              ),
            ),
          ),
          child: Text.rich(
            TextSpan(children: inline, style: quoteStyle),
          ),
        );

      case RichBlockType.bulletList:
        final itemRows = <Widget>[];
        for (final itemSpans in block.items) {
          final inline = _buildInlineSpans(itemSpans, baseStyle);
          if (inline.isEmpty) continue;
          itemRows.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 7, right: 10),
                    child: Container(
                      width: 5.5,
                      height: 5.5,
                      decoration: BoxDecoration(
                        color: AppColors.accent(widget.isDark),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text.rich(
                      TextSpan(children: inline, style: baseStyle),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        if (itemRows.isEmpty) return null;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: itemRows,
          ),
        );

      case RichBlockType.orderedList:
        final itemRows = <Widget>[];
        int index = 1;
        for (final itemSpans in block.items) {
          final inline = _buildInlineSpans(itemSpans, baseStyle);
          if (inline.isEmpty) continue;
          itemRows.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      '${index++}.',
                      style: baseStyle.copyWith(
                        color: AppColors.accent(widget.isDark),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text.rich(
                      TextSpan(children: inline, style: baseStyle),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        if (itemRows.isEmpty) return null;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: itemRows,
          ),
        );

      case RichBlockType.codeBlock:
        if (block.code.trim().isEmpty) return null;
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.symmetric(vertical: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: widget.isDark
                ? AppColors.codeSurfaceDark
                : AppColors.codeSurfaceLight,
            borderRadius: BorderRadius.circular(12),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Text(
              block.code,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                height: 1.48,
                color: widget.isDark
                    ? AppColors.codeText
                    : AppColors.textPrimaryLight,
              ),
            ),
          ),
        );

      case RichBlockType.paragraph:
        final inline = _buildInlineSpans(block.spans, baseStyle);
        if (inline.isEmpty) return null;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text.rich(
            TextSpan(children: inline, style: baseStyle),
          ),
        );
    }
  }

  List<InlineSpan> _buildInlineSpans(
    List<RichTextSpan> spans,
    TextStyle baseStyle,
  ) {
    return RichInlineTextHelper.buildDocumentInlineSpans(
      spans: spans,
      baseStyle: baseStyle,
      isDark: widget.isDark,
      recognizersOut: _recognizers,
    );
  }
}

enum RichInlineKind {
  plain,
  bold,
  italic,
  code,
  strike,
  link,
}

class RichInlineToken {
  final RichInlineKind kind;
  final String text;
  final String? url;

  const RichInlineToken._(this.kind, this.text, [this.url]);

  const RichInlineToken.plain(String text) : this._(RichInlineKind.plain, text);
  const RichInlineToken.bold(String text) : this._(RichInlineKind.bold, text);
  const RichInlineToken.italic(String text) : this._(RichInlineKind.italic, text);
  const RichInlineToken.code(String text) : this._(RichInlineKind.code, text);
  const RichInlineToken.strike(String text) : this._(RichInlineKind.strike, text);
  const RichInlineToken.link(String title, String url)
      : this._(RichInlineKind.link, title, url);
}
