import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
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
      RegExp(r'^(?:#{1,6}\s+|>\s?|```.*)$', multiLine: true);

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
          return line.replaceFirst(_feedLinePrefixRegex, '');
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
}

/// Renders rich formatted post content (Headings, Bold, Italic, Quotes, Lists,
/// Code blocks, and Links) supporting both semantic HTML and Markdown.
class AppRichContentView extends StatefulWidget {
  final String content;
  final bool isDark;
  final TextStyle? baseStyle;

  const AppRichContentView({
    super.key,
    required this.content,
    required this.isDark,
    this.baseStyle,
  });

  @override
  State<AppRichContentView> createState() => _AppRichContentViewState();
}

class _AppRichContentViewState extends State<AppRichContentView> {
  static final RegExp _orderedListPrefixRegex = RegExp(r'^\d+\.\s+');
  static final RegExp _listStripPrefixRegex = RegExp(r'^(?:[•\-]|(?:\d+\.))\s+');

  late String _trimmedRaw;
  late List<_RichBlock> _blocks;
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
    if (widget.content != oldWidget.content) {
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
    if (_trimmedRaw.isEmpty) {
      _blocks = const [];
      return;
    }
    final markdown = ContentUtils.htmlToMarkdown(_trimmedRaw);
    _blocks = _parseBlocks(markdown);
  }

  @override
  Widget build(BuildContext context) {
    if (_trimmedRaw.isEmpty || _blocks.isEmpty) {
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
          .toList(growable: false);
    }

    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: _cachedBlockWidgets!,
      ),
    );
  }

  List<_RichBlock> _parseBlocks(String md) {
    final lines = md.split('\n');
    final blocks = <_RichBlock>[];

    List<String> listBuffer = [];
    bool listOrdered = false;
    List<String> quoteBuffer = [];
    List<String> codeBuffer = [];
    bool inCodeBlock = false;

    void flushList() {
      if (listBuffer.isNotEmpty) {
        blocks.add(
          _RichBlock(
            type: listOrdered ? _BlockType.orderedList : _BlockType.list,
            lineTokens: listBuffer
                .map(RichInlineTextHelper.tokenizeInline)
                .toList(growable: false),
          ),
        );
        listBuffer.clear();
      }
    }

    void flushQuote() {
      if (quoteBuffer.isNotEmpty) {
        blocks.add(
          _RichBlock(
            type: _BlockType.quote,
            tokens: RichInlineTextHelper.tokenizeInline(quoteBuffer.join('\n')),
          ),
        );
        quoteBuffer.clear();
      }
    }

    void flushCode() {
      if (codeBuffer.isNotEmpty) {
        blocks.add(
          _RichBlock(
            type: _BlockType.code,
            text: codeBuffer.join('\n'),
          ),
        );
        codeBuffer.clear();
      }
    }

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.trim();

      if (trimmed.startsWith('```')) {
        if (inCodeBlock) {
          flushCode();
          inCodeBlock = false;
        } else {
          flushList();
          flushQuote();
          inCodeBlock = true;
        }
        continue;
      }

      if (inCodeBlock) {
        codeBuffer.add(line);
        continue;
      }

      if (trimmed.startsWith('## ')) {
        flushList();
        flushQuote();
        blocks.add(
          _RichBlock(
            type: _BlockType.h2,
            tokens: RichInlineTextHelper.tokenizeInline(
              trimmed.substring(3).trim(),
            ),
          ),
        );
      } else if (trimmed.startsWith('### ')) {
        flushList();
        flushQuote();
        blocks.add(
          _RichBlock(
            type: _BlockType.h3,
            tokens: RichInlineTextHelper.tokenizeInline(
              trimmed.substring(4).trim(),
            ),
          ),
        );
      } else if (trimmed.startsWith('> ') || trimmed.startsWith('>')) {
        flushList();
        final text =
            trimmed.startsWith('> ') ? trimmed.substring(2) : trimmed.substring(1);
        quoteBuffer.add(text.trim());
      } else if (trimmed.startsWith('• ') || trimmed.startsWith('- ')) {
        flushQuote();
        if (listBuffer.isNotEmpty && listOrdered) flushList();
        listOrdered = false;
        final itemText = trimmed.replaceFirst(_listStripPrefixRegex, '');
        listBuffer.add(itemText.trim());
      } else if (_orderedListPrefixRegex.hasMatch(trimmed)) {
        flushQuote();
        if (listBuffer.isNotEmpty && !listOrdered) flushList();
        listOrdered = true;
        final itemText = trimmed.replaceFirst(_listStripPrefixRegex, '');
        listBuffer.add(itemText.trim());
      } else if (trimmed.isEmpty) {
        flushList();
        flushQuote();
      } else {
        flushList();
        flushQuote();
        blocks.add(
          _RichBlock(
            type: _BlockType.paragraph,
            tokens: RichInlineTextHelper.tokenizeInline(trimmed),
          ),
        );
      }
    }

    flushList();
    flushQuote();
    flushCode();

    return blocks;
  }

  Widget _renderBlock(_RichBlock block, TextStyle baseStyle) {
    switch (block.type) {
      case _BlockType.h2:
        return Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 8),
          child: Text.rich(
            TextSpan(children: _buildInlineSpans(block.tokens, baseStyle)),
            style: TextStyle(
              fontSize: 18.5,
              fontWeight: FontWeight.w800,
              height: 1.35,
              letterSpacing: -0.3,
              color: widget.isDark
                  ? AppColors.textPrimaryDark
                  : AppColors.textPrimaryLight,
            ),
          ),
        );

      case _BlockType.h3:
        return Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 6),
          child: Text.rich(
            TextSpan(children: _buildInlineSpans(block.tokens, baseStyle)),
            style: TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w700,
              height: 1.4,
              color: widget.isDark
                  ? AppColors.textPrimaryDark
                  : AppColors.textPrimaryLight,
            ),
          ),
        );

      case _BlockType.quote:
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
            TextSpan(children: _buildInlineSpans(block.tokens, baseStyle)),
            style: TextStyle(
              fontSize: 14.5,
              fontStyle: FontStyle.italic,
              height: 1.55,
              color: widget.isDark
                  ? AppColors.textPrimaryDark
                  : AppColors.textPrimaryLight,
            ),
          ),
        );

      case _BlockType.list:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: block.lineTokens.map((itemTokens) {
              return Padding(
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
                        TextSpan(
                          children: _buildInlineSpans(itemTokens, baseStyle),
                        ),
                        style: baseStyle,
                      ),
                    ),
                  ],
                ),
              );
            }).toList(growable: false),
          ),
        );

      case _BlockType.orderedList:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: List.generate(block.lineTokens.length, (idx) {
              final itemTokens = block.lineTokens[idx];
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text(
                        '${idx + 1}.',
                        style: baseStyle.copyWith(
                          color: AppColors.accent(widget.isDark),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: _buildInlineSpans(itemTokens, baseStyle),
                        ),
                        style: baseStyle,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ),
        );

      case _BlockType.code:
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
              block.text ?? '',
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

      case _BlockType.paragraph:
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text.rich(
            TextSpan(children: _buildInlineSpans(block.tokens, baseStyle)),
            style: baseStyle,
          ),
        );
    }
  }

  List<InlineSpan> _buildInlineSpans(
    List<RichInlineToken> tokens,
    TextStyle baseStyle,
  ) {
    return RichInlineTextHelper.buildInlineSpans(
      tokens: tokens,
      baseStyle: baseStyle,
      isDark: widget.isDark,
      recognizersOut: _recognizers,
    );
  }
}

enum _BlockType {
  h2,
  h3,
  paragraph,
  quote,
  list,
  orderedList,
  code,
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

class _RichBlock {
  final _BlockType type;
  final String? text;
  final List<RichInlineToken> tokens;
  final List<List<RichInlineToken>> lineTokens;

  _RichBlock({
    required this.type,
    this.text,
    this.tokens = const [],
    this.lineTokens = const [],
  });
}
