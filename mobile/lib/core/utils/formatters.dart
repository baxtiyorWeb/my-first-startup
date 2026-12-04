import 'dart:collection';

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
  static const int _maxMemoEntries = 256;
  static const int _maxHtmlToMdEntries = 128;

  static final RegExp _brRegex = RegExp(r'<br\s*/?>', caseSensitive: false);
  static final RegExp _blockEndRegex =
      RegExp(r'</(?:p|div|h[1-6]|blockquote)>', caseSensitive: false);
  static final RegExp _olBlockRegex =
      RegExp(r'<ol[^>]*>(.*?)</ol>', caseSensitive: false, dotAll: true);
  static final RegExp _liExtractRegex =
      RegExp(r'<li[^>]*>(.*?)</li>', caseSensitive: false, dotAll: true);
  static final RegExp _liEndRegex = RegExp(r'</li>', caseSensitive: false);
  static final RegExp _liStartRegex = RegExp(r'<li[^>]*>', caseSensitive: false);
  static final RegExp _h12Regex = RegExp(r'<h[12][^>]*>(.*?)</h[12]>', caseSensitive: false, dotAll: true);
  static final RegExp _h36Regex = RegExp(r'<h[3-6][^>]*>(.*?)</h[3-6]>', caseSensitive: false, dotAll: true);
  static final RegExp _boldRegex = RegExp(r'<(?:b|strong)[^>]*>(.*?)</(?:b|strong)>', caseSensitive: false, dotAll: true);
  static final RegExp _italicRegex = RegExp(r'<(?:i|em)[^>]*>(.*?)</(?:i|em)>', caseSensitive: false, dotAll: true);
  static final RegExp _strikeRegex = RegExp(r'<(?:s|del)[^>]*>(.*?)</(?:s|del)>', caseSensitive: false, dotAll: true);
  static final RegExp _quoteRegex = RegExp(r'<blockquote[^>]*>(.*?)</blockquote>', caseSensitive: false, dotAll: true);
  static final RegExp _preCodeRegex = RegExp(r'<pre[^>]*><code[^>]*>(.*?)</code></pre>', caseSensitive: false, dotAll: true);
  static final RegExp _codeRegex = RegExp(r'<code[^>]*>(.*?)</code>', caseSensitive: false, dotAll: true);
  static final RegExp _anchorRegex = RegExp(r'<a\s+[^>]*href=["\x27]([^"\x27]+)["\x27][^>]*>(.*?)</a>', caseSensitive: false, dotAll: true);
  static final RegExp _htmlTagRegex = RegExp(r'<[^>]*>');
  static final RegExp _whitespaceRegex = RegExp(r'\s+');
  static final RegExp _multiNewlineRegex = RegExp(r'\n{3,}');
  static final RegExp _hashtagRegex =
      RegExp(r'#[a-zA-Z0-9_\u0400-\u04FF\u0100-\u024F]+');
  static final RegExp _emptyFormattingTagRegex = RegExp(
    r'<(?:b|strong|i|em|h[1-6]|span|code|s|del|mark|pre|blockquote)[^>]*>(?:\s|<br\s*/?>|&nbsp;)*</(?:b|strong|i|em|h[1-6]|span|code|s|del|mark|pre|blockquote)>',
    caseSensitive: false,
  );
  static final RegExp _emptyParagraphRegex = RegExp(
    r'<p[^>]*>(?:\s|<br\s*/?>|&nbsp;)*</p>',
    caseSensitive: false,
  );
  static final RegExp _headingMarkerRegex = RegExp(r'[*#_]');
  static final RegExp _isolatedMarkerLineRegex =
      RegExp(r'^\s*(?:[*#]{1,6}|`{1,2}|~{1,4})\s*$', multiLine: true);
  static final RegExp _emptyBacktickPairRegex = RegExp(r'(?<!`)``(?!`)');
  static final RegExp _danglingBoldEndRegex =
      RegExp(r'(\s+)\*\*$', multiLine: true);
  static final RegExp _danglingBoldStartRegex =
      RegExp(r'^\*\*(\s+)', multiLine: true);
  static final RegExp _boldInHeadingRegex =
      RegExp(r'^(#{1,6}\s+)\*+(.+?)\*+$', multiLine: true);
  static final RegExp _boldNumberedHeadingRegex = RegExp(
    r'^\*\*((\d+[\.\)]|[A-Z\u0400-\u04FF\u0100-\u024F]).+?)\*\*$',
    multiLine: true,
  );
  static final RegExp _mdLinkTriggerRegex = RegExp(r'\[.+?\]\(.+?\)');
  static final RegExp _paragraphSplitRegex = RegExp(r'\n\s*\n');
  static final RegExp _bulletBlockRegex =
      RegExp(r'^[•\-\*]\s+', multiLine: true);
  static final RegExp _bulletLineRegex = RegExp(r'^[•\-\*]\s+');
  static final RegExp _inlineBoldRegex = RegExp(r'\*\*(.+?)\*\*');
  static final RegExp _inlineItalicRegex =
      RegExp(r'(?<!\*)\*([^\*]+?)\*(?!\*)');
  static final RegExp _inlineCodeRegex = RegExp(r'`([^`]+?)`');
  static final RegExp _inlineLinkRegex =
      RegExp(r'\[([^\[\]]+)\]\(([^\s\)]+)\)');
  static final RegExp _bareUrlCandidateRegex = RegExp(
    r'^[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+(?:[/:?#][^\s]*)?$',
  );
  static final RegExp _trailingPunctRegex = RegExp(r'[.,;:!?]+$');
  static final RegExp _htmlEntityRegex =
      RegExp(r'&(?:nbsp|quot|#39|apos|lt|gt|amp);');
  static const Map<String, String> _htmlEntityMap = {
    '&nbsp;': ' ',
    '&quot;': '"',
    '&#39;': "'",
    '&apos;': "'",
    '&lt;': '<',
    '&gt;': '>',
    '&amp;': '&',
  };

  static final LinkedHashMap<String, String> _stripHtmlCache =
      LinkedHashMap<String, String>();
  static final LinkedHashMap<String, String> _htmlToMarkdownCache =
      LinkedHashMap<String, String>();
  static final LinkedHashMap<(String, String, String, String), List<String>>
      _displayTagsCache =
      LinkedHashMap<(String, String, String, String), List<String>>();

  /// Converts HTML to clean Markdown text so formatting is retained in editors.
  static String htmlToMarkdown(String raw) {
    if (!raw.contains('<') && !raw.contains('&')) {
      return cleanMarkdownArtifacts(raw.trim());
    }
    final cached = _htmlToMarkdownCache.remove(raw);
    if (cached != null) {
      _htmlToMarkdownCache[raw] = cached;
      return cached;
    }

    var text = raw;

    // 1. Remove empty formatting tags and empty paragraphs (e.g. <b><br /></b>, <p><br /></p>)
    text = text.replaceAll(_emptyFormattingTagRegex, '');
    text = text.replaceAll(_emptyParagraphRegex, '\n\n');

    // 2. Convert pre/code
    text = text.replaceAllMapped(_preCodeRegex, (m) {
      final inner = (m.group(1) ?? '').trim();
      return inner.isNotEmpty ? '\n```\n$inner\n```\n' : '';
    });
    text = text.replaceAllMapped(_codeRegex, (m) {
      final inner = (m.group(1) ?? '').trim();
      return inner.isNotEmpty ? '`$inner`' : '';
    });

    // 3. Convert headings - strip any inner tags or asterisks inside headings
    text = text.replaceAllMapped(_h12Regex, (m) {
      final inner = (m.group(1) ?? '')
          .replaceAll(_htmlTagRegex, '')
          .replaceAll(_headingMarkerRegex, '')
          .trim();
      return inner.isNotEmpty ? '\n\n## $inner\n\n' : '';
    });
    text = text.replaceAllMapped(_h36Regex, (m) {
      final inner = (m.group(1) ?? '')
          .replaceAll(_htmlTagRegex, '')
          .replaceAll(_headingMarkerRegex, '')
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

    // 5. Convert lists (<ol> -> numbered, <ul> -> bulleted)
    text = text.replaceAllMapped(_olBlockRegex, (m) {
      final inner = m.group(1) ?? '';
      final items = <String>[];
      int index = 1;
      for (final li in _liExtractRegex.allMatches(inner)) {
        final item = (li.group(1) ?? '').trim();
        if (item.isNotEmpty) {
          items.add('${index++}. $item');
        }
      }
      return items.isNotEmpty ? '\n${items.join('\n')}\n' : '';
    });
    text = text.replaceAllMapped(_liStartRegex, (_) => '\n• ');
    text = text.replaceAll(_liEndRegex, '\n');

    // 6. Convert links
    text = text.replaceAllMapped(_anchorRegex, (m) {
      final label = (m.group(2) ?? '').replaceAll(_htmlTagRegex, '').trim();
      final url = (m.group(1) ?? '').trim();
      return '[$label]($url)';
    });

    // 7. Convert bold, italic, and strikethrough: ONLY format non-empty inline text
    text = text.replaceAllMapped(_strikeRegex, (m) {
      final inner = (m.group(1) ?? '').replaceAll(_htmlTagRegex, '').trim();
      if (inner.isEmpty || inner.contains('\n') || inner.length > 180) {
        return inner;
      }
      return '~~$inner~~';
    });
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
    final cleaned = cleanMarkdownArtifacts(text);
    if (raw.length <= 8192) {
      _htmlToMarkdownCache[raw] = cleaned;
      while (_htmlToMarkdownCache.length > _maxHtmlToMdEntries) {
        _htmlToMarkdownCache.remove(_htmlToMarkdownCache.keys.first);
      }
    }
    return cleaned;
  }

  /// Cleans leftover markdown residue like isolated `**` lines, empty `` `` ``, dangling `**`, and double markers.
  static String cleanMarkdownArtifacts(String text) {
    if (!text.contains('*') &&
        !text.contains('#') &&
        !text.contains('`') &&
        !text.contains('~') &&
        !text.contains('\n\n\n')) {
      return text.trim();
    }
    var out = text;
    // Remove lines that consist ONLY of stars, hashes, 1-2 backticks, or tildes
    out = out.replaceAll(_isolatedMarkerLineRegex, '');

    // Remove empty inline marker pairs without touching ``` code fences
    out = out.replaceAll(_emptyBacktickPairRegex, '');
    out = out.replaceAll('~~~~', '');

    // Remove dangling ** or * at the end of a line (e.g. "...savol o'tyapti **")
    out = out.replaceAll(_danglingBoldEndRegex, '');
    out = out.replaceAll(_danglingBoldStartRegex, '');

    // Remove ** from within headings (e.g. "### **Title**" -> "### Title")
    out = out.replaceAllMapped(
      _boldInHeadingRegex,
      (m) => '${m.group(1)}${m.group(2)}',
    );

    // Normalize numbered section headings that were bolded (e.g. "**1. Title**" -> "## 1. Title")
    out = out.replaceAllMapped(
      _boldNumberedHeadingRegex,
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
        _mdLinkTriggerRegex.hasMatch(trimmed);

    if (!hasMdTriggers && (trimmed.startsWith('<p>') || trimmed.startsWith('<div>') || trimmed.startsWith('<h2>'))) {
      return trimmed;
    }

    final blocks = trimmed.split(_paragraphSplitRegex);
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
      } else if (block.contains(_bulletBlockRegex)) {
        final items = block.split('\n').map((l) {
          final cleaned = l.replaceFirst(_bulletLineRegex, '').trim();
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
    out = out.replaceAllMapped(_inlineBoldRegex, (m) => '<b>${m.group(1)}</b>');
    // Italic
    out = out.replaceAllMapped(_inlineItalicRegex, (m) => '<i>${m.group(1)}</i>');
    // Inline code
    out = out.replaceAllMapped(_inlineCodeRegex, (m) => '<code>${_escapeHtml(m.group(1)!)}</code>');
    // Links [text](url)
    out = out.replaceAllMapped(
      _inlineLinkRegex,
      (m) {
        final label = (m.group(1) ?? '').trim();
        final rawUrl = (m.group(2) ?? '').trim();
        final normalized = normalizeExternalUrl(rawUrl);
        if (normalized == null) {
          return label;
        }
        return '<a href="${_escapeHtml(normalized)}" target="_blank" rel="noopener noreferrer">$label</a>';
      },
    );
    return out;
  }

  /// Normalizes user-entered or pasted external URLs (`geters.uz` -> `https://geters.uz`)
  /// and rejects placeholders (`https://`) or unsafe schemes (`javascript:`).
  static String? normalizeExternalUrl(String raw) {
    var cleaned = raw.trim();
    if (cleaned.isEmpty) return null;

    cleaned = cleaned.replaceFirst(_trailingPunctRegex, '');
    if (!cleaned.contains('(')) {
      cleaned = cleaned.replaceFirst(RegExp(r'\)+$'), '');
    }
    cleaned = cleaned.trim();
    if (cleaned.isEmpty) return null;

    if (cleaned.contains('://')) {
      final uri = Uri.tryParse(cleaned);
      if (uri == null) return null;
      final scheme = uri.scheme.toLowerCase();
      if ((scheme != 'http' && scheme != 'https') || uri.host.trim().isEmpty) {
        return null;
      }
      if (!uri.host.contains('.') && uri.host != 'localhost') {
        return null;
      }
      return uri.toString();
    }

    if (cleaned.contains(':') || !_bareUrlCandidateRegex.hasMatch(cleaned)) {
      return null;
    }

    final withScheme = 'https://$cleaned';
    final uri = Uri.tryParse(withScheme);
    if (uri == null || uri.host.trim().isEmpty || !uri.host.contains('.')) {
      return null;
    }
    return uri.toString();
  }

  /// Validates http(s), mailto, internal `/path` (excluding `//`), and `#anchor` hrefs.
  static String? normalizeSafeHref(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('#')) {
      return RegExp(r'^#[a-zA-Z0-9_-]{1,120}$').hasMatch(trimmed) ? trimmed : null;
    }
    if (trimmed.startsWith('/') && !trimmed.startsWith('//')) {
      return trimmed.contains(RegExp(r'\s')) ? null : trimmed;
    }
    if (trimmed.toLowerCase().startsWith('mailto:')) {
      final email = trimmed.substring(7).trim();
      return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)
          ? 'mailto:$email'
          : null;
    }
    return normalizeExternalUrl(trimmed);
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
    if (!raw.contains('&')) return raw;
    return raw.replaceAllMapped(
      _htmlEntityRegex,
      (m) => _htmlEntityMap[m.group(0)] ?? m.group(0)!,
    );
  }

  static String htmlToCleanEditableText(String raw) {
    return htmlToMarkdown(raw);
  }

  static String stripHtml(String raw) {
    if (!raw.contains('<') && !raw.contains('&')) {
      return raw.trim();
    }
    final cached = _stripHtmlCache.remove(raw);
    if (cached != null) {
      _stripHtmlCache[raw] = cached;
      return cached;
    }
    var cleaned = raw;
    if (cleaned.contains('<')) {
      cleaned = cleaned
          .replaceAll(_blockEndRegex, '\n\n')
          .replaceAll(_liEndRegex, '\n')
          .replaceAll(_liStartRegex, '• ')
          .replaceAll(_brRegex, '\n')
          .replaceAll(_htmlTagRegex, '');
    }
    if (cleaned.contains('&')) {
      cleaned = decodeHtmlEntities(cleaned);
    }
    if (cleaned.contains('\n\n\n')) {
      cleaned = cleaned.replaceAll(_multiNewlineRegex, '\n\n');
    }
    cleaned = cleaned.trim();
    if (raw.length <= 8192) {
      _stripHtmlCache[raw] = cleaned;
      while (_stripHtmlCache.length > _maxMemoEntries) {
        _stripHtmlCache.remove(_stripHtmlCache.keys.first);
      }
    }
    return cleaned;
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
    var hasExplicit = false;
    for (final t in explicitTags) {
      if (t.trim().isNotEmpty) {
        hasExplicit = true;
        break;
      }
    }
    final key = (
      explicitTags.join('\x01'),
      hasExplicit ? '' : content,
      topic ?? '',
      projectStage ?? '',
    );
    final cached = _displayTagsCache.remove(key);
    if (cached != null) {
      _displayTagsCache[key] = cached;
      return cached;
    }

    final tags = <String>{};
    if (hasExplicit) {
      for (final t in explicitTags) {
        final trimmed = t.trim();
        if (trimmed.isNotEmpty) {
          tags.add(trimmed.startsWith('#') ? trimmed : '#$trimmed');
        }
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
    final result = List<String>.unmodifiable(tags.take(4));
    if (hasExplicit || content.length <= 4096) {
      _displayTagsCache[key] = result;
      while (_displayTagsCache.length > _maxMemoEntries) {
        _displayTagsCache.remove(_displayTagsCache.keys.first);
      }
    }
    return result;
  }
}
