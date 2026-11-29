abstract class NumberFormatter {
  static String compact(int count) {
    if (count >= 1000000) {
      final val = (count / 1000000).toStringAsFixed(1);
      return '${val.endsWith('.0') ? val.substring(0, val.length - 2) : val}M';
    }
    if (count >= 1000) {
      final val = (count / 1000).toStringAsFixed(1);
      return '${val.endsWith('.0') ? val.substring(0, val.length - 2) : val}K';
    }
    return count.toString();
  }
}

abstract class ContentUtils {
  static final RegExp _brRegex = RegExp(r'<br\s*/?>', caseSensitive: false);
  static final RegExp _blockEndRegex =
      RegExp(r'</(?:p|div|h[1-6]|blockquote)>', caseSensitive: false);
  static final RegExp _liEndRegex = RegExp(r'</li>', caseSensitive: false);
  static final RegExp _liStartRegex = RegExp(r'<li[^>]*>', caseSensitive: false);
  static final RegExp _h12Regex = RegExp(r'<h[12][^>]*>(.*?)</h[12]>', caseSensitive: false, dotAll: true);
  static final RegExp _h36Regex = RegExp(r'<h[3-6][^>]*>(.*?)</h[3-6]>', caseSensitive: false, dotAll: true);
  static final RegExp _boldRegex = RegExp(r'<(?:b|strong)[^>]*>(.*?)</(?:b|strong)>', caseSensitive: false, dotAll: true);
  static final RegExp _italicRegex = RegExp(r'<(?:i|em)[^>]*>(.*?)</(?:i|em)>', caseSensitive: false, dotAll: true);
  static final RegExp _quoteRegex = RegExp(r'<blockquote[^>]*>(.*?)</blockquote>', caseSensitive: false, dotAll: true);
  static final RegExp _preCodeRegex = RegExp(r'<pre[^>]*><code[^>]*>(.*?)</code></pre>', caseSensitive: false, dotAll: true);
  static final RegExp _codeRegex = RegExp(r'<code[^>]*>(.*?)</code>', caseSensitive: false, dotAll: true);
  static final RegExp _anchorRegex = RegExp(r'<a\s+[^>]*href=["\x27]([^"\x27]+)["\x27][^>]*>(.*?)</a>', caseSensitive: false, dotAll: true);
  static final RegExp _htmlTagRegex = RegExp(r'<[^>]*>');
  static final RegExp _whitespaceRegex = RegExp(r'\s+');
  static final RegExp _multiNewlineRegex = RegExp(r'\n{3,}');
  static final RegExp _hashtagRegex =
      RegExp(r'#[a-zA-Z0-9_\u0400-\u04FF\u0100-\u024F]+');

  /// Converts HTML to clean Markdown text so formatting is retained in editors.
  static String htmlToMarkdown(String raw) {
    if (!raw.contains('<') && !raw.contains('&')) {
      return cleanMarkdownArtifacts(raw.trim());
    }

    var text = raw;

    // 1. Remove empty formatting tags and empty paragraphs (e.g. <b><br /></b>, <p><br /></p>)
    text = text.replaceAll(
      RegExp(r'<(?:b|strong|i|em|h[1-6]|span)[^>]*>(?:\s|<br\s*/?>|&nbsp;)*</(?:b|strong|i|em|h[1-6]|span)>', caseSensitive: false),
      '',
    );
    text = text.replaceAll(
      RegExp(r'<p[^>]*>(?:\s|<br\s*/?>|&nbsp;)*</p>', caseSensitive: false),
      '\n\n',
    );
    text = text.replaceAll(
      RegExp(r'<(?:b|strong|i|em|h[1-6]|span)[^>]*>(?:\s|<br\s*/?>|&nbsp;)*</(?:b|strong|i|em|h[1-6]|span)>', caseSensitive: false),
      '',
    );

    // 2. Convert pre/code
    text = text.replaceAllMapped(_preCodeRegex, (m) => '\n```\n${m.group(1)?.trim() ?? ''}\n```\n');
    text = text.replaceAllMapped(_codeRegex, (m) => '`${m.group(1)?.trim() ?? ''}`');

    // 3. Convert headings - strip any inner tags or asterisks inside headings
    text = text.replaceAllMapped(_h12Regex, (m) {
      final inner = (m.group(1) ?? '')
          .replaceAll(_htmlTagRegex, '')
          .replaceAll(RegExp(r'[*#_]'), '')
          .trim();
      return inner.isNotEmpty ? '\n\n## $inner\n\n' : '';
    });
    text = text.replaceAllMapped(_h36Regex, (m) {
      final inner = (m.group(1) ?? '')
          .replaceAll(_htmlTagRegex, '')
          .replaceAll(RegExp(r'[*#_]'), '')
          .trim();
      return inner.isNotEmpty ? '\n\n### $inner\n\n' : '';
    });

    // 4. Convert blockquotes
    text = text.replaceAllMapped(_quoteRegex, (m) {
      final rawInner = (m.group(1) ?? '').replaceAll(_brRegex, '\n');
      final inner = rawInner.replaceAll(_htmlTagRegex, '').trim();
      final lines = inner
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .map((l) => '> $l')
          .join('\n');
      return lines.isNotEmpty ? '\n\n$lines\n\n' : '';
    });

    // 5. Convert lists
    text = text.replaceAllMapped(_liStartRegex, (_) => '\n• ');
    text = text.replaceAll(_liEndRegex, '\n');

    // 6. Convert links
    text = text.replaceAllMapped(_anchorRegex, (m) {
      final label = (m.group(2) ?? '').replaceAll(_htmlTagRegex, '').trim();
      final url = (m.group(1) ?? '').trim();
      return '[$label]($url)';
    });

    // 7. Convert bold and italic: ONLY format non-empty inline text (not whole paragraphs or multiline blocks)
    text = text.replaceAllMapped(_boldRegex, (m) {
      final inner = (m.group(1) ?? '').replaceAll(_htmlTagRegex, '').trim();
      if (inner.isEmpty || inner == '<br />') return '';
      // If it's a huge block (like a whole paragraph) or contains newlines, don't wrap in **
      if (inner.contains('\n') || inner.length > 180) {
        return inner;
      }
      return '**$inner**';
    });

    text = text.replaceAllMapped(_italicRegex, (m) {
      final inner = (m.group(1) ?? '').replaceAll(_htmlTagRegex, '').trim();
      if (inner.isEmpty) return '';
      if (inner.contains('\n') || inner.length > 180) {
        return inner;
      }
      return '*$inner*';
    });

    // 8. Convert line breaks and paragraph ends
    text = text.replaceAll(_blockEndRegex, '\n\n');
    text = text.replaceAll(_brRegex, '\n');

    // 9. Strip remaining HTML tags
    text = text.replaceAll(_htmlTagRegex, '');

    // 10. Decode HTML entities
    text = decodeHtmlEntities(text);

    // 11. Clean up stray markdown residue (isolated **, dangling **, double markers)
    return cleanMarkdownArtifacts(text);
  }

  /// Cleans leftover markdown residue like isolated `**` lines, dangling `**`, and double markers.
  static String cleanMarkdownArtifacts(String text) {
    var out = text;
    // Remove lines that consist ONLY of stars or hashes or spaces (e.g. "**", "*", "###")
    out = out.replaceAll(RegExp(r'^\s*[*#]{1,6}\s*$', multiLine: true), '');

    // Remove dangling ** or * at the end of a line (e.g. "...savol o'tyapti **")
    out = out.replaceAll(RegExp(r'(\s+)\*\*$', multiLine: true), '');
    out = out.replaceAll(RegExp(r'^\*\*(\s+)', multiLine: true), '');

    // Remove ** from within headings (e.g. "### **Title**" -> "### Title")
    out = out.replaceAllMapped(
      RegExp(r'^(#{1,6}\s+)\*+(.+?)\*+$', multiLine: true),
      (m) => '${m.group(1)}${m.group(2)}',
    );

    // Normalize numbered section headings that were bolded (e.g. "**1. Title**" -> "## 1. Title")
    out = out.replaceAllMapped(
      RegExp(r'^\*\*((\d+[\.\)]|[A-Z\u0400-\u04FF\u0100-\u024F]).+?)\*\*$', multiLine: true),
      (m) => '## ${m.group(1)}',
    );

    // Remove any remaining empty bold pairs ****
    out = out.replaceAll('****', '');

    // Normalize newlines (max 2 consecutive newlines)
    out = out.replaceAll(_multiNewlineRegex, '\n\n');

    return out.trim();
  }

  /// Converts Markdown back into clean, semantic HTML for backend saving.
  static String markdownToHtml(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';

    // If it already contains HTML tags and no markdown triggers, return as is
    final hasMdTriggers = trimmed.contains('##') ||
        trimmed.contains('**') ||
        trimmed.contains('*') ||
        trimmed.contains('> ') ||
        trimmed.contains('• ') ||
        trimmed.contains('```') ||
        trimmed.contains('`') ||
        RegExp(r'\[.+?\]\(.+?\)').hasMatch(trimmed);

    if (!hasMdTriggers && (trimmed.startsWith('<p>') || trimmed.startsWith('<div>') || trimmed.startsWith('<h2>'))) {
      return trimmed;
    }

    final blocks = trimmed.split(RegExp(r'\n\s*\n'));
    final result = <String>[];

    for (var block in blocks) {
      block = block.trim();
      if (block.isEmpty) continue;

      if (block.startsWith('```') && block.endsWith('```')) {
        final code = block.substring(3, block.length - 3).trim();
        result.add('<pre><code>${_escapeHtml(code)}</code></pre>');
      } else if (block.startsWith('### ')) {
        final heading = _formatInline(block.substring(4).trim());
        result.add('<h3>$heading</h3>');
      } else if (block.startsWith('## ')) {
        final heading = _formatInline(block.substring(3).trim());
        result.add('<h2>$heading</h2>');
      } else if (block.startsWith('# ')) {
        final heading = _formatInline(block.substring(2).trim());
        result.add('<h2>$heading</h2>');
      } else if (block.startsWith('> ') || block.startsWith('>')) {
        final quoteLines = block.split('\n').map((l) {
          final stripped = l.startsWith('>') ? l.substring(1).trim() : l.trim();
          return _formatInline(stripped);
        }).join('<br />');
        result.add('<blockquote>$quoteLines</blockquote>');
      } else if (block.contains(RegExp(r'^[•\-\*]\s+', multiLine: true))) {
        final items = block.split('\n').map((l) {
          final cleaned = l.replaceFirst(RegExp(r'^[•\-\*]\s+'), '').trim();
          return '<li>${_formatInline(cleaned)}</li>';
        }).join('');
        result.add('<ul>$items</ul>');
      } else {
        final formatted = _formatInline(block).replaceAll('\n', '<br />');
        result.add('<p>$formatted</p>');
      }
    }

    return result.join('\n');
  }

  static String _formatInline(String text) {
    var out = text;
    // Bold
    out = out.replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => '<b>${m.group(1)}</b>');
    // Italic
    out = out.replaceAllMapped(RegExp(r'(?<!\*)\*([^\*]+?)\*(?!\*)'), (m) => '<i>${m.group(1)}</i>');
    // Inline code
    out = out.replaceAllMapped(RegExp(r'`([^`]+?)`'), (m) => '<code>${_escapeHtml(m.group(1)!)}</code>');
    // Links [text](url)
    out = out.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\((https?://[^\)]+)\)'),
      (m) => '<a href="${m.group(2)}" target="_blank" rel="noopener noreferrer">${m.group(1)}</a>',
    );
    return out;
  }

  static String _escapeHtml(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;');
  }

  static String decodeHtmlEntities(String raw) {
    return raw
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&');
  }

  static String htmlToCleanEditableText(String raw) {
    return htmlToMarkdown(raw);
  }

  static String stripHtml(String raw) {
    if (!raw.contains('<') && !raw.contains('&')) {
      return raw.trim();
    }
    return raw
        .replaceAll(_blockEndRegex, '\n\n')
        .replaceAll(_liEndRegex, '\n')
        .replaceAll(_liStartRegex, '• ')
        .replaceAll(_brRegex, '\n')
        .replaceAll(_htmlTagRegex, '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&')
        .replaceAll(_multiNewlineRegex, '\n\n')
        .trim();
  }

  static String excerpt(String raw, {int maxLength = 120}) {
    final clean = stripHtml(raw).replaceAll(_whitespaceRegex, ' ');
    if (clean.length <= maxLength) return clean;
    return '${clean.substring(0, maxLength)}...';
  }

  static List<String> extractDisplayTags({
    required List<String> explicitTags,
    required String content,
    String? topic,
    String? projectStage,
  }) {
    final tags = <String>{};
    for (final t in explicitTags) {
      if (t.trim().isNotEmpty) {
        tags.add(t.startsWith('#') ? t.trim() : '#${t.trim()}');
      }
    }
    if (tags.isEmpty) {
      final matches = _hashtagRegex.allMatches(content);
      for (final m in matches) {
        if (m.group(0) != null) tags.add(m.group(0)!);
        if (tags.length >= 4) break;
      }
    }
    if (tags.isEmpty && topic != null && topic.isNotEmpty) {
      tags.add('#${topic.replaceAll(' ', '')}');
    }
    if (projectStage != null && projectStage.isNotEmpty) {
      tags.add('#${projectStage.toUpperCase()}');
    }
    return tags.take(4).toList();
  }
}
