import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme/app_colors.dart';
import '../utils/formatters.dart';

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
  static final RegExp _linkMatchRegex = RegExp(r'\[([^\]]+)\]\(([^\)]+)\)');
  static final RegExp _inlineRegex = RegExp(
    r'(\*\*[^\*\n]+?\*\*)|(?<!\*)(\*[^\*\n]+?\*)(?!\*)|(`[^`\n]+?`)|(\[[^\]\n]+\]\([^\)\n]+\))',
  );

  late String _trimmedRaw;
  late List<_RichBlock> _blocks;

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
    }
  }

  void _recomputeBlocks() {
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

    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: _blocks
            .map((block) => _renderBlock(block, defaultStyle, context))
            .toList(),
      ),
    );
  }

  List<_RichBlock> _parseBlocks(String md) {
    final lines = md.split('\n');
    final blocks = <_RichBlock>[];

    List<String> listBuffer = [];
    List<String> quoteBuffer = [];
    List<String> codeBuffer = [];
    bool inCodeBlock = false;

    void flushList() {
      if (listBuffer.isNotEmpty) {
        blocks.add(_RichBlock(type: _BlockType.list, lines: List.from(listBuffer)));
        listBuffer.clear();
      }
    }

    void flushQuote() {
      if (quoteBuffer.isNotEmpty) {
        blocks.add(_RichBlock(type: _BlockType.quote, lines: List.from(quoteBuffer)));
        quoteBuffer.clear();
      }
    }

    void flushCode() {
      if (codeBuffer.isNotEmpty) {
        blocks.add(_RichBlock(type: _BlockType.code, lines: List.from(codeBuffer)));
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
        blocks.add(_RichBlock(type: _BlockType.h2, text: trimmed.substring(3).trim()));
      } else if (trimmed.startsWith('### ')) {
        flushList();
        flushQuote();
        blocks.add(_RichBlock(type: _BlockType.h3, text: trimmed.substring(4).trim()));
      } else if (trimmed.startsWith('> ') || trimmed.startsWith('>')) {
        flushList();
        final text = trimmed.startsWith('> ') ? trimmed.substring(2) : trimmed.substring(1);
        quoteBuffer.add(text.trim());
      } else if (trimmed.startsWith('• ') || trimmed.startsWith('- ') || _orderedListPrefixRegex.hasMatch(trimmed)) {
        flushQuote();
        final itemText = trimmed.replaceFirst(_listStripPrefixRegex, '');
        listBuffer.add(itemText.trim());
      } else if (trimmed.isEmpty) {
        flushList();
        flushQuote();
      } else {
        flushList();
        flushQuote();
        blocks.add(_RichBlock(type: _BlockType.paragraph, text: trimmed));
      }
    }

    flushList();
    flushQuote();
    flushCode();

    return blocks;
  }

  Widget _renderBlock(_RichBlock block, TextStyle baseStyle, BuildContext context) {
    switch (block.type) {
      case _BlockType.h2:
        return Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 8),
          child: Text.rich(
            TextSpan(children: _parseInlineSpans(block.text ?? '', baseStyle)),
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
            TextSpan(children: _parseInlineSpans(block.text ?? '', baseStyle)),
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
        final quoteText = block.lines.join('\n');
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
            border: const Border(
              left: BorderSide(
                color: AppColors.primary,
                width: 3.5,
              ),
            ),
          ),
          child: Text.rich(
            TextSpan(children: _parseInlineSpans(quoteText, baseStyle)),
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
            children: block.lines.map((item) {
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
                        decoration: const BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text.rich(
                        TextSpan(children: _parseInlineSpans(item, baseStyle)),
                        style: baseStyle,
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        );

      case _BlockType.code:
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.symmetric(vertical: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: widget.isDark ? const Color(0xFF131720) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: widget.isDark ? AppColors.borderDark : AppColors.borderLight,
            ),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Text(
              block.lines.join('\n'),
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                height: 1.45,
                color: widget.isDark ? const Color(0xFF81A1C1) : const Color(0xFF1E293B),
              ),
            ),
          ),
        );

      case _BlockType.paragraph:
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text.rich(
            TextSpan(children: _parseInlineSpans(block.text ?? '', baseStyle)),
            style: baseStyle,
          ),
        );
    }
  }

  List<InlineSpan> _parseInlineSpans(String text, TextStyle baseStyle) {
    if (text.isEmpty) return const [];
    final spans = <InlineSpan>[];
    int lastEnd = 0;

    for (final match in _inlineRegex.allMatches(text)) {
      if (match.start > lastEnd) {
        spans.add(TextSpan(
          text: text.substring(lastEnd, match.start),
          style: baseStyle,
        ));
      }

      final matched = match.group(0)!;
      if (match.group(1) != null) {
        // **bold**
        final content = matched.substring(2, matched.length - 2);
        spans.add(TextSpan(
          text: content,
          style: baseStyle.copyWith(
            fontWeight: FontWeight.w800,
            color: widget.isDark
                ? AppColors.textPrimaryDark
                : AppColors.textPrimaryLight,
          ),
        ));
      } else if (match.group(2) != null) {
        // *italic*
        final content = matched.substring(1, matched.length - 1);
        spans.add(TextSpan(
          text: content,
          style: baseStyle.copyWith(fontStyle: FontStyle.italic),
        ));
      } else if (match.group(3) != null) {
        // `code`
        final content = matched.substring(1, matched.length - 1);
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
            decoration: BoxDecoration(
              color: widget.isDark
                  ? AppColors.surfaceDarkElevated
                  : AppColors.surfaceLightElevated,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              content,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: (baseStyle.fontSize ?? 15) * 0.9,
                color: AppColors.primary,
              ),
            ),
          ),
        ));
      } else if (match.group(4) != null) {
        // [title](url)
        final linkMatch = _linkMatchRegex.firstMatch(matched);
        if (linkMatch != null) {
          final title = linkMatch.group(1) ?? '';
          final url = linkMatch.group(2) ?? '';
          spans.add(WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: GestureDetector(
              onTap: () async {
                final uri = Uri.tryParse(url);
                if (uri != null && await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
              child: Text(
                title,
                style: baseStyle.copyWith(
                  color: AppColors.primary,
                  decoration: TextDecoration.underline,
                  decorationColor: AppColors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ));
        } else {
          spans.add(TextSpan(text: matched, style: baseStyle));
        }
      }

      lastEnd = match.end;
    }

    if (lastEnd < text.length) {
      spans.add(TextSpan(
        text: text.substring(lastEnd),
        style: baseStyle,
      ));
    }

    return spans;
  }
}

enum _BlockType {
  h2,
  h3,
  paragraph,
  quote,
  list,
  code,
}

class _RichBlock {
  final _BlockType type;
  final String? text;
  final List<String> lines;

  _RichBlock({
    required this.type,
    this.text,
    this.lines = const [],
  });
}
