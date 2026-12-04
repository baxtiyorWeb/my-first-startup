import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';

class FormattedTextEditingController extends TextEditingController {
  bool isDark;

  FormattedTextEditingController({
    super.text,
    this.isDark = false,
  });

  static final RegExp _inlineRegex = RegExp(
    r'(\*\*[^\*\n]+?\*\*)|(?<!\*)(\*[^\*\n]+?\*)(?!\*)|(`[^`\n]+?`)|(\[[^\]\n]+\]\([^\)\n]+\))',
  );
  static final RegExp _numberedHeadingRegex = RegExp(r'^\d+[\.\)]\s+');
  static final RegExp _linkRegex = RegExp(r'^\[([^\]]+)\]\(([^\)]+)\)$');

  String? _cachedText;
  TextStyle? _cachedBaseStyle;
  bool? _cachedDark;
  TextRange? _cachedComposing;
  TextSpan? _cachedSpan;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final baseStyle = style ?? const TextStyle(fontSize: 16, height: 1.5);
    final text = value.text;
    if (text.isEmpty) {
      return TextSpan(text: '', style: baseStyle);
    }

    final effectiveComposing =
        (withComposing &&
                value.isComposingRangeValid &&
                !value.composing.isCollapsed)
            ? value.composing
            : TextRange.empty;

    if (_cachedSpan != null &&
        _cachedText == text &&
        _cachedBaseStyle == baseStyle &&
        _cachedDark == dark &&
        _cachedComposing == effectiveComposing) {
      return _cachedSpan!;
    }

    final markerColor =
        (baseStyle.color ?? (dark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight))
            .withAlpha(45);
    final headingColor =
        dark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
    final children = <TextSpan>[];
    final lines = text.split('\n');

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      final isLast = i == lines.length - 1;

      if (line.startsWith('## ')) {
        children.add(
          TextSpan(
            text: '## ',
            style: baseStyle.copyWith(
              color: markerColor,
              fontWeight: FontWeight.normal,
              fontSize: 11,
            ),
          ),
        );
        children.addAll(_parseInline(
          line.substring(3),
          baseStyle.copyWith(
            fontWeight: FontWeight.w800,
            fontSize: (baseStyle.fontSize ?? 16) + 3,
            color: headingColor,
          ),
          dark,
        ));
      } else if (line.startsWith('### ')) {
        children.add(
          TextSpan(
            text: '### ',
            style: baseStyle.copyWith(
              color: markerColor,
              fontWeight: FontWeight.normal,
              fontSize: 10,
            ),
          ),
        );
        children.addAll(_parseInline(
          line.substring(4),
          baseStyle.copyWith(
            fontWeight: FontWeight.w700,
            fontSize: (baseStyle.fontSize ?? 16) + 1.5,
            color: headingColor,
          ),
          dark,
        ));
      } else if (line.startsWith('> ') || line.startsWith('>')) {
        final prefix = line.startsWith('> ') ? '> ' : '>';
        children.add(
          TextSpan(
            text: prefix,
            style: baseStyle.copyWith(
              color: AppColors.primary.withAlpha(120),
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        );
        children.addAll(_parseInline(
          line.substring(prefix.length),
          baseStyle.copyWith(
            fontStyle: FontStyle.italic,
            color: dark ? AppColors.primaryLight : AppColors.primaryDark,
          ),
          dark,
        ));
      } else if (line.startsWith('• ') || line.startsWith('- ')) {
        final prefix = line.startsWith('• ') ? '• ' : '- ';
        children.add(
          TextSpan(
            text: '• ',
            style: baseStyle.copyWith(
              color: AppColors.primary,
              fontWeight: FontWeight.w900,
            ),
          ),
        );
        children.addAll(_parseInline(
          line.substring(prefix.length),
          baseStyle,
          dark,
        ));
      } else if (_numberedHeadingRegex.hasMatch(line) && line.length < 120) {
        // Automatically style numbered section headings as bold headings!
        children.addAll(_parseInline(
          line,
          baseStyle.copyWith(
            fontWeight: FontWeight.w800,
            fontSize: (baseStyle.fontSize ?? 16) + 1.5,
            color: headingColor,
          ),
          dark,
        ));
      } else {
        children.addAll(_parseInline(line, baseStyle, dark));
      }

      if (!isLast) {
        children.add(TextSpan(text: '\n', style: baseStyle));
      }
    }

    final finalChildren = effectiveComposing != TextRange.empty
        ? _applyComposingUnderline(children, effectiveComposing, baseStyle)
        : children;

    final result = TextSpan(children: finalChildren, style: baseStyle);
    _cachedText = text;
    _cachedBaseStyle = baseStyle;
    _cachedDark = dark;
    _cachedComposing = effectiveComposing;
    _cachedSpan = result;
    return result;
  }

  List<TextSpan> _applyComposingUnderline(
    List<TextSpan> spans,
    TextRange composing,
    TextStyle baseStyle,
  ) {
    final result = <TextSpan>[];
    int offset = 0;

    for (final span in spans) {
      final spanText = span.text ?? '';
      final len = spanText.length;
      final spanStart = offset;
      final spanEnd = offset + len;
      offset = spanEnd;

      if (len == 0 || spanEnd <= composing.start || spanStart >= composing.end) {
        result.add(span);
        continue;
      }

      final overlapStart =
          composing.start > spanStart ? composing.start - spanStart : 0;
      final overlapEnd =
          composing.end < spanEnd ? composing.end - spanStart : len;
      final spanStyle = span.style ?? baseStyle;

      if (overlapStart > 0) {
        result.add(
          TextSpan(text: spanText.substring(0, overlapStart), style: spanStyle),
        );
      }
      result.add(
        TextSpan(
          text: spanText.substring(overlapStart, overlapEnd),
          style: spanStyle.copyWith(decoration: TextDecoration.underline),
        ),
      );
      if (overlapEnd < len) {
        result.add(
          TextSpan(text: spanText.substring(overlapEnd), style: spanStyle),
        );
      }
    }

    return result;
  }

  List<TextSpan> _parseInline(String text, TextStyle baseStyle, bool dark) {
    if (text.isEmpty) return const [];
    final spans = <TextSpan>[];
    int lastMatchEnd = 0;
    final markerColor =
        (baseStyle.color ?? (dark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight))
            .withAlpha(40);
    final markerStyle = baseStyle.copyWith(
      color: markerColor,
      fontWeight: FontWeight.normal,
      fontStyle: FontStyle.normal,
      fontSize: (baseStyle.fontSize ?? 16) * 0.75,
    );

    for (final match in _inlineRegex.allMatches(text)) {
      if (match.start > lastMatchEnd) {
        spans.add(TextSpan(
          text: text.substring(lastMatchEnd, match.start),
          style: baseStyle,
        ));
      }

      final matchedText = match.group(0)!;
      if (match.group(1) != null) {
        // Bold: **text**
        final content = matchedText.substring(2, matchedText.length - 2);
        spans.add(TextSpan(text: '**', style: markerStyle));
        spans.add(TextSpan(
          text: content,
          style: baseStyle.copyWith(fontWeight: FontWeight.w800),
        ));
        spans.add(TextSpan(text: '**', style: markerStyle));
      } else if (match.group(2) != null) {
        // Italic: *text*
        final content = matchedText.substring(1, matchedText.length - 1);
        spans.add(TextSpan(text: '*', style: markerStyle));
        spans.add(TextSpan(
          text: content,
          style: baseStyle.copyWith(fontStyle: FontStyle.italic),
        ));
        spans.add(TextSpan(text: '*', style: markerStyle));
      } else if (match.group(3) != null) {
        // Code: `code` (preserve backticks dimmed for 1:1 length invariant)
        final content = matchedText.substring(1, matchedText.length - 1);
        final codeStyle = baseStyle.copyWith(
          fontFamily: 'monospace',
          backgroundColor: dark
              ? AppColors.surfaceDarkElevated
              : AppColors.surfaceLightElevated,
          color: AppColors.primary,
        );
        spans.add(TextSpan(text: '`', style: markerStyle));
        spans.add(TextSpan(text: content, style: codeStyle));
        spans.add(TextSpan(text: '`', style: markerStyle));
      } else if (match.group(4) != null) {
        // Link: [title](url) (preserve brackets & url dimmed for 1:1 length invariant)
        final linkMatch = _linkRegex.firstMatch(matchedText);
        if (linkMatch != null) {
          final label = linkMatch.group(1) ?? '';
          final url = linkMatch.group(2) ?? '';
          spans.add(TextSpan(text: '[', style: markerStyle));
          spans.add(TextSpan(
            text: label,
            style: baseStyle.copyWith(
              color: AppColors.primary,
              decoration: TextDecoration.underline,
            ),
          ));
          spans.add(TextSpan(text: ']($url)', style: markerStyle));
        } else {
          spans.add(TextSpan(text: matchedText, style: baseStyle));
        }
      }

      lastMatchEnd = match.end;
    }

    if (lastMatchEnd < text.length) {
      spans.add(TextSpan(
        text: text.substring(lastMatchEnd),
        style: baseStyle,
      ));
    }

    return spans;
  }

  void applyFormat(String prefix, [String suffix = '']) {
    final sel = selection;
    final curText = text;

    if (!sel.isValid || sel.isCollapsed) {
      final cursorPos = sel.isValid ? sel.start : curText.length;
      final newText = curText.replaceRange(cursorPos, cursorPos, '$prefix$suffix');
      value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: cursorPos + prefix.length),
      );
      return;
    }

    final start = sel.start;
    final end = sel.end;
    final selectedText = curText.substring(start, end);

    if (suffix.isNotEmpty &&
        selectedText.startsWith(prefix) &&
        selectedText.endsWith(suffix) &&
        selectedText.length >= prefix.length + suffix.length) {
      final unwrapped = selectedText.substring(
        prefix.length,
        selectedText.length - suffix.length,
      );
      final newText = curText.replaceRange(start, end, unwrapped);
      value = TextEditingValue(
        text: newText,
        selection: TextSelection(
          baseOffset: start,
          extentOffset: start + unwrapped.length,
        ),
      );
      return;
    }

    final replacement = '$prefix$selectedText$suffix';
    final newText = curText.replaceRange(start, end, replacement);
    value = TextEditingValue(
      text: newText,
      selection: TextSelection(
        baseOffset: start,
        extentOffset: start + replacement.length,
      ),
    );
  }

  void applyLinePrefix(String prefix) {
    final sel = selection;
    final curText = text;
    final cursorPos = sel.isValid ? sel.start : curText.length;

    int lineStart = 0;
    if (cursorPos > 0) {
      final prevNewline = curText.lastIndexOf('\n', (cursorPos - 1).clamp(0, curText.isEmpty ? 0 : curText.length - 1));
      lineStart = prevNewline == -1 ? 0 : prevNewline + 1;
    }

    int lineEnd = curText.indexOf('\n', cursorPos);
    if (lineEnd == -1) lineEnd = curText.length;

    final line = curText.substring(lineStart, lineEnd);

    if (line.startsWith(prefix)) {
      final newText = curText.replaceRange(lineStart, lineStart + prefix.length, '');
      value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(
          offset: (cursorPos - prefix.length).clamp(0, newText.length),
        ),
      );
      return;
    }

    final existingPrefixes = ['## ', '### ', '> ', '• '];
    for (final p in existingPrefixes) {
      if (line.startsWith(p)) {
        final newText = curText.replaceRange(lineStart, lineStart + p.length, prefix);
        final offsetDelta = prefix.length - p.length;
        value = TextEditingValue(
          text: newText,
          selection: TextSelection.collapsed(
            offset: (cursorPos + offsetDelta).clamp(0, newText.length),
          ),
        );
        return;
      }
    }

    final newText = curText.replaceRange(lineStart, lineStart, prefix);
    value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(
        offset: cursorPos + prefix.length,
      ),
    );
  }

  static final RegExp _outerMdLinkRegex =
      RegExp(r'^\[([^\[\]]*)\]\(([^\)\n]*)\)$');

  void insertLink({String defaultLabel = 'Havola', String defaultUrl = 'https://'}) {
    final sel = selection;
    final curText = text;
    final hasRealUrl = defaultUrl != 'https://' &&
        defaultUrl != 'http://' &&
        defaultUrl.trim().isNotEmpty;

    if (!sel.isValid || sel.isCollapsed) {
      final cursorPos = sel.isValid ? sel.start : curText.length;
      final snippet = '[$defaultLabel]($defaultUrl)';
      final newText = curText.replaceRange(cursorPos, cursorPos, snippet);
      value = TextEditingValue(
        text: newText,
        selection: hasRealUrl
            ? TextSelection.collapsed(offset: cursorPos + snippet.length)
            : TextSelection(
                baseOffset: cursorPos + 1,
                extentOffset: cursorPos + 1 + defaultLabel.length,
              ),
      );
      return;
    }

    final start = sel.start;
    final end = sel.end;
    var selectedText = curText.substring(start, end);
    final existingLinkMatch = _outerMdLinkRegex.firstMatch(selectedText.trim());
    if (existingLinkMatch != null) {
      final innerLabel = (existingLinkMatch.group(1) ?? '').trim();
      selectedText = innerLabel.isNotEmpty ? innerLabel : defaultLabel;
    }
    final snippet = '[$selectedText]($defaultUrl)';
    final newText = curText.replaceRange(start, end, snippet);
    final urlStart = start + selectedText.length + 3;
    value = TextEditingValue(
      text: newText,
      selection: hasRealUrl
          ? TextSelection.collapsed(offset: start + snippet.length)
          : TextSelection(
              baseOffset: urlStart,
              extentOffset: urlStart + defaultUrl.length,
            ),
    );
  }
}
