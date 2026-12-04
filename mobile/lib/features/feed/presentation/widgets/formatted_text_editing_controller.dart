import 'package:material_ui/material_ui.dart';
import '../../../../core/rich_text/rich_text_document.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';

class _CharAttr {
  final Set<RichInlineMark> marks;
  final String? href;

  const _CharAttr({
    this.marks = const <RichInlineMark>{},
    this.href,
  });

  static const empty = _CharAttr();

  bool sameStyleAs(_CharAttr other) {
    if ((href ?? '') != (other.href ?? '')) return false;
    if (marks.length != other.marks.length) return false;
    return marks.containsAll(other.marks);
  }

  _CharAttr copyWith({
    Set<RichInlineMark>? marks,
    String? href,
    bool clearHref = false,
  }) {
    return _CharAttr(
      marks: marks ?? this.marks,
      href: clearHref ? null : (href ?? this.href),
    );
  }
}

class _EditorSnapshot {
  final String text;
  final TextSelection selection;
  final List<_CharAttr> attrs;
  final List<RichBlockType> lineBlocks;

  const _EditorSnapshot({
    required this.text,
    required this.selection,
    required this.attrs,
    required this.lineBlocks,
  });
}

/// Native zero-Markdown WYSIWYG [TextEditingController].
///
/// Stores ONLY clean visible text in [TextEditingValue.text] while maintaining
/// parallel per-character inline attributes (`bold`, `italic`, `code`, `strike`,
/// `highlight`, `href`) and per-line block semantics (`paragraph`, `heading2`,
/// `heading3`, `blockquote`, `bulletList`, `orderedList`, `codeBlock`).
///
/// Guarantees a strict 1:1 plain-text character mapping in [buildTextSpan]
/// so Android/iOS IME composing, cursor placement, and selection never drift.
class FormattedTextEditingController extends TextEditingController {
  bool isDark;

  static const int _maxHistory = 50;
  static const Duration _typingCoalesceWindow = Duration(milliseconds: 600);
  static final RegExp _bulletPrefixRegex = RegExp(r'^[•\-]\s+');
  static final RegExp _orderedPrefixRegex = RegExp(r'^\d+\.\s+');

  final List<_CharAttr> _attrs = <_CharAttr>[];
  final List<RichBlockType> _lineBlocks = <RichBlockType>[RichBlockType.paragraph];
  final Set<RichInlineMark> _pendingMarks = <RichInlineMark>{};

  final List<_EditorSnapshot> _undoStack = <_EditorSnapshot>[];
  final List<_EditorSnapshot> _redoStack = <_EditorSnapshot>[];
  DateTime? _lastTypingSnapshotAt;
  bool _isInternalMutation = false;
  int _styleVersion = 0;

  String? _cachedText;
  TextStyle? _cachedBaseStyle;
  bool? _cachedDark;
  TextRange? _cachedComposing;
  int? _cachedStyleVersion;
  TextSpan? _cachedSpan;

  FormattedTextEditingController({
    super.text,
    this.isDark = false,
  }) {
    _resetAttrsFromPlainText(super.text);
    _recordSnapshot(force: true);
  }

  // ---------------------------------------------------------------------------
  // Active state inspection (for toolbar highlights)
  // ---------------------------------------------------------------------------

  bool get canUndo => _undoStack.length > 1;
  bool get canRedo => _redoStack.isNotEmpty;

  bool get hasFormatting =>
      _lineBlocks.any((b) => b != RichBlockType.paragraph) ||
      _attrs.any((a) => a.marks.isNotEmpty || a.href != null);

  bool isMarkActive(RichInlineMark mark) {
    final sel = selection;
    final len = text.length;
    if (!sel.isValid || len == 0) {
      return _pendingMarks.contains(mark);
    }
    if (sel.isCollapsed) {
      if (_pendingMarks.contains(mark)) return true;
      final idx = (sel.baseOffset - 1).clamp(0, len - 1);
      if (sel.baseOffset > 0 && idx < _attrs.length) {
        return _attrs[idx].marks.contains(mark);
      }
      return false;
    }
    final start = sel.start.clamp(0, len);
    final end = sel.end.clamp(0, len);
    if (start >= end) return _pendingMarks.contains(mark);
    for (int i = start; i < end && i < _attrs.length; i++) {
      if (!_attrs[i].marks.contains(mark)) return false;
    }
    return true;
  }

  RichBlockType get currentBlockType {
    final idx = _currentLineIndex();
    if (idx < 0 || idx >= _lineBlocks.length) return RichBlockType.paragraph;
    return _lineBlocks[idx];
  }

  String? get activeLinkHref {
    final sel = selection;
    final len = text.length;
    if (!sel.isValid || len == 0) return null;
    if (sel.isCollapsed) {
      if (sel.baseOffset <= 0 || sel.baseOffset > _attrs.length) return null;
      return _attrs[sel.baseOffset - 1].href;
    }
    final start = sel.start.clamp(0, len);
    if (start < _attrs.length) return _attrs[start].href;
    return null;
  }

  // ---------------------------------------------------------------------------
  // Document / HTML / Legacy Markdown interoperability
  // ---------------------------------------------------------------------------

  void loadDocument(RichTextDocument doc) {
    final buf = StringBuffer();
    final newAttrs = <_CharAttr>[];
    final newLineBlocks = <RichBlockType>[];

    void appendSpans(List<RichTextSpan> spans) {
      for (final s in spans) {
        if (s.text.isEmpty) continue;
        final normalizedText = s.text.replaceAll('\r\n', '\n');
        for (int i = 0; i < normalizedText.length; i++) {
          final ch = normalizedText[i];
          buf.write(ch);
          newAttrs.add(
            ch == '\n'
                ? _CharAttr.empty
                : _CharAttr(
                    marks: Set<RichInlineMark>.unmodifiable(s.marks),
                    href: s.href,
                  ),
          );
          if (ch == '\n' && newLineBlocks.isNotEmpty) {
            newLineBlocks.add(newLineBlocks.last);
          }
        }
      }
    }

    for (int bIdx = 0; bIdx < doc.blocks.length; bIdx++) {
      final block = doc.blocks[bIdx];
      if (bIdx > 0) {
        buf.write('\n');
        newAttrs.add(_CharAttr.empty);
      }

      switch (block.type) {
        case RichBlockType.heading2:
        case RichBlockType.heading3:
        case RichBlockType.paragraph:
        case RichBlockType.blockquote:
          newLineBlocks.add(block.type);
          appendSpans(block.spans);
        case RichBlockType.bulletList:
          for (int i = 0; i < block.items.length; i++) {
            if (i > 0) {
              buf.write('\n');
              newAttrs.add(_CharAttr.empty);
            }
            newLineBlocks.add(RichBlockType.bulletList);
            const prefix = '• ';
            buf.write(prefix);
            newAttrs.addAll(const [_CharAttr.empty, _CharAttr.empty]);
            appendSpans(block.items[i]);
          }
        case RichBlockType.orderedList:
          for (int i = 0; i < block.items.length; i++) {
            if (i > 0) {
              buf.write('\n');
              newAttrs.add(_CharAttr.empty);
            }
            newLineBlocks.add(RichBlockType.orderedList);
            final prefix = '${i + 1}. ';
            buf.write(prefix);
            for (int k = 0; k < prefix.length; k++) {
              newAttrs.add(_CharAttr.empty);
            }
            appendSpans(block.items[i]);
          }
        case RichBlockType.codeBlock:
          newLineBlocks.add(RichBlockType.codeBlock);
          final codeText = block.code.replaceAll('\r\n', '\n');
          for (int i = 0; i < codeText.length; i++) {
            final ch = codeText[i];
            buf.write(ch);
            newAttrs.add(_CharAttr.empty);
            if (ch == '\n') {
              newLineBlocks.add(RichBlockType.codeBlock);
            }
          }
      }
    }

    final finalText = buf.toString();
    if (newLineBlocks.isEmpty) {
      newLineBlocks.add(RichBlockType.paragraph);
    }

    _applyProgrammaticState(
      newValue: TextEditingValue(
        text: finalText,
        selection: TextSelection.collapsed(offset: finalText.length),
      ),
      newAttrs: newAttrs,
      newLineBlocks: newLineBlocks,
      recordUndo: true,
    );
  }

  void loadHtml(String raw) {
    if (raw.trim().isEmpty) {
      _applyProgrammaticState(
        newValue: TextEditingValue.empty,
        newAttrs: <_CharAttr>[],
        newLineBlocks: <RichBlockType>[RichBlockType.paragraph],
        recordUndo: true,
      );
      return;
    }
    loadDocument(RichTextDocument.fromHtml(raw));
  }

  RichTextDocument toDocument() {
    final curText = text;
    if (curText.isEmpty) {
      return const RichTextDocument(blocks: <RichTextBlock>[]);
    }

    final lines = curText.split('\n');
    final blocks = <RichTextBlock>[];
    int offset = 0;

    final bulletBuffer = <List<RichTextSpan>>[];
    final orderedBuffer = <List<RichTextSpan>>[];
    final quoteBuffer = <RichTextSpan>[];
    final codeBuffer = <String>[];

    void flushBullets() {
      if (bulletBuffer.isEmpty) return;
      blocks.add(RichTextBlock.bulletList(List<List<RichTextSpan>>.from(bulletBuffer)));
      bulletBuffer.clear();
    }

    void flushOrdered() {
      if (orderedBuffer.isEmpty) return;
      blocks.add(RichTextBlock.orderedList(List<List<RichTextSpan>>.from(orderedBuffer)));
      orderedBuffer.clear();
    }

    void flushQuote() {
      if (quoteBuffer.isEmpty) return;
      blocks.add(RichTextBlock.blockquote(List<RichTextSpan>.from(quoteBuffer)));
      quoteBuffer.clear();
    }

    void flushCode() {
      if (codeBuffer.isEmpty) return;
      blocks.add(RichTextBlock.codeBlock(codeBuffer.join('\n')));
      codeBuffer.clear();
    }

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      final lineStart = offset;
      final lineEnd = offset + line.length;
      offset = lineEnd + 1;

      var blockType = i < _lineBlocks.length
          ? _lineBlocks[i]
          : RichBlockType.paragraph;

      if (blockType == RichBlockType.paragraph && _bulletPrefixRegex.hasMatch(line)) {
        blockType = RichBlockType.bulletList;
      } else if (blockType == RichBlockType.paragraph && _orderedPrefixRegex.hasMatch(line)) {
        blockType = RichBlockType.orderedList;
      }

      if (blockType != RichBlockType.bulletList) flushBullets();
      if (blockType != RichBlockType.orderedList) flushOrdered();
      if (blockType != RichBlockType.blockquote) flushQuote();
      if (blockType != RichBlockType.codeBlock) flushCode();

      switch (blockType) {
        case RichBlockType.heading2:
          blocks.add(RichTextBlock.heading(2, _spansInRange(lineStart, lineEnd)));
        case RichBlockType.heading3:
          blocks.add(RichTextBlock.heading(3, _spansInRange(lineStart, lineEnd)));
        case RichBlockType.blockquote:
          if (quoteBuffer.isNotEmpty) {
            quoteBuffer.add(const RichTextSpan(text: '\n'));
          }
          quoteBuffer.addAll(_spansInRange(lineStart, lineEnd));
        case RichBlockType.bulletList:
          final prefixMatch = _bulletPrefixRegex.firstMatch(line);
          final contentStart = lineStart + (prefixMatch?.end ?? 0);
          final itemSpans = _spansInRange(contentStart, lineEnd);
          if (itemSpans.isNotEmpty) bulletBuffer.add(itemSpans);
        case RichBlockType.orderedList:
          final prefixMatch = _orderedPrefixRegex.firstMatch(line);
          final contentStart = lineStart + (prefixMatch?.end ?? 0);
          final itemSpans = _spansInRange(contentStart, lineEnd);
          if (itemSpans.isNotEmpty) orderedBuffer.add(itemSpans);
        case RichBlockType.codeBlock:
          codeBuffer.add(line);
        case RichBlockType.paragraph:
          final spans = _spansInRange(lineStart, lineEnd);
          blocks.add(RichTextBlock.paragraph(spans));
      }
    }

    flushBullets();
    flushOrdered();
    flushQuote();
    flushCode();

    return RichTextDocument(blocks: List<RichTextBlock>.unmodifiable(blocks));
  }

  String toHtml() {
    if (!hasFormatting) return text.trim();
    return toDocument().toHtml();
  }

  // ---------------------------------------------------------------------------
  // Value / Diff Engine (keeps _attrs & _lineBlocks in lockstep with IME & text)
  // ---------------------------------------------------------------------------

  @override
  set value(TextEditingValue newValue) {
    if (_isInternalMutation) {
      super.value = newValue;
      return;
    }

    final oldText = value.text;
    final newText = newValue.text;

    if (oldText != newText) {
      _reconcileTextChange(oldText, newText, newValue.selection);
    } else if (newValue.selection != value.selection) {
      _pendingMarks.clear();
    }

    _invalidateSpanCache();
    super.value = newValue;
    if (oldText != newText) {
      _recordSnapshot();
    }
  }

  void _resetAttrsFromPlainText(String t) {
    _attrs
      ..clear()
      ..addAll(List<_CharAttr>.filled(t.length, _CharAttr.empty));
    final linesCount = t.isEmpty ? 1 : t.split('\n').length;
    _lineBlocks
      ..clear()
      ..addAll(List<RichBlockType>.filled(linesCount, RichBlockType.paragraph));
  }

  void _reconcileTextChange(
    String oldText,
    String newText,
    TextSelection newSelection,
  ) {
    if (_attrs.length != oldText.length) {
      _resetAttrsFromPlainText(oldText);
    }

    final oldLen = oldText.length;
    final newLen = newText.length;
    final minLen = oldLen < newLen ? oldLen : newLen;

    int prefix = 0;
    while (prefix < minLen &&
        oldText.codeUnitAt(prefix) == newText.codeUnitAt(prefix)) {
      prefix++;
    }

    int suffix = 0;
    while (suffix < (oldLen - prefix) &&
        suffix < (newLen - prefix) &&
        oldText.codeUnitAt(oldLen - 1 - suffix) ==
            newText.codeUnitAt(newLen - 1 - suffix)) {
      suffix++;
    }

    final deletedCount = oldLen - prefix - suffix;
    final insertedCount = newLen - prefix - suffix;
    final insertedSlice = newText.substring(prefix, prefix + insertedCount);
    final deletedSlice = oldText.substring(prefix, prefix + deletedCount);

    // Determine inline attribute to apply to inserted characters
    final _CharAttr insertAttr;
    if (_pendingMarks.isNotEmpty) {
      insertAttr = _CharAttr(marks: Set<RichInlineMark>.from(_pendingMarks));
    } else if (prefix > 0 && prefix - 1 < _attrs.length) {
      final prev = _attrs[prefix - 1];
      // Exit hyperlink automatically on whitespace/newline so following text is plain
      final keepHref = prev.href != null &&
          insertedSlice.isNotEmpty &&
          !insertedSlice.startsWith(' ') &&
          !insertedSlice.startsWith('\n');
      insertAttr = _CharAttr(
        marks: Set<RichInlineMark>.from(prev.marks),
        href: keepHref ? prev.href : null,
      );
    } else {
      insertAttr = _CharAttr.empty;
    }

    final insertedAttrs = List<_CharAttr>.generate(insertedCount, (i) {
      return insertedSlice.codeUnitAt(i) == 10 ? _CharAttr.empty : insertAttr;
    });

    if (deletedCount > 0) {
      _attrs.removeRange(prefix, prefix + deletedCount);
    }
    if (insertedAttrs.isNotEmpty) {
      _attrs.insertAll(prefix, insertedAttrs);
    }

    // Reconcile per-line block types when newlines were added or removed
    if (deletedSlice.contains('\n') || insertedSlice.contains('\n')) {
      final editLineIdx = _countNewlines(oldText, 0, prefix);
      final removedLines = _countNewlines(deletedSlice, 0, deletedSlice.length);
      final addedLines = _countNewlines(insertedSlice, 0, insertedSlice.length);

      if (editLineIdx < _lineBlocks.length && removedLines > 0) {
        final removeStart = editLineIdx + 1;
        final removeEnd = (removeStart + removedLines).clamp(0, _lineBlocks.length);
        if (removeEnd > removeStart) {
          _lineBlocks.removeRange(removeStart, removeEnd);
        }
      }

      if (addedLines > 0) {
        final sourceBlock = editLineIdx < _lineBlocks.length
            ? _lineBlocks[editLineIdx]
            : RichBlockType.paragraph;
        final nextLineBlock = switch (sourceBlock) {
          RichBlockType.heading2 || RichBlockType.heading3 => RichBlockType.paragraph,
          RichBlockType.blockquote ||
          RichBlockType.bulletList ||
          RichBlockType.orderedList ||
          RichBlockType.codeBlock =>
            sourceBlock,
          RichBlockType.paragraph => RichBlockType.paragraph,
        };
        final insertAt = (editLineIdx + 1).clamp(0, _lineBlocks.length);
        _lineBlocks.insertAll(
          insertAt,
          List<RichBlockType>.filled(addedLines, nextLineBlock),
        );
      }

      final expectedLines = newText.split('\n').length;
      while (_lineBlocks.length < expectedLines) {
        _lineBlocks.add(RichBlockType.paragraph);
      }
      if (_lineBlocks.length > expectedLines) {
        _lineBlocks.removeRange(expectedLines, _lineBlocks.length);
      }
    }
  }

  int _countNewlines(String s, int start, int end) {
    int count = 0;
    for (int i = start; i < end; i++) {
      if (s.codeUnitAt(i) == 10) count++;
    }
    return count;
  }

  int _currentLineIndex() {
    final pos = selection.isValid
        ? selection.baseOffset.clamp(0, text.length)
        : text.length;
    return _countNewlines(text, 0, pos);
  }

  List<RichTextSpan> _spansInRange(int start, int end) {
    if (start >= end || start >= text.length) return const <RichTextSpan>[];
    final safeEnd = end.clamp(start, text.length);
    final raw = <RichTextSpan>[];
    for (int i = start; i < safeEnd; i++) {
      final attr = i < _attrs.length ? _attrs[i] : _CharAttr.empty;
      raw.add(
        RichTextSpan(
          text: text[i],
          marks: attr.marks,
          href: attr.href,
        ),
      );
    }
    return normalizeRichSpans(raw);
  }

  // ---------------------------------------------------------------------------
  // WYSIWYG Formatting Transactions (NO raw Markdown characters ever inserted)
  // ---------------------------------------------------------------------------

  void toggleMark(RichInlineMark mark) {
    final sel = selection;
    final len = text.length;

    if (!sel.isValid || sel.isCollapsed) {
      if (_pendingMarks.contains(mark)) {
        _pendingMarks.remove(mark);
      } else {
        _pendingMarks.add(mark);
      }
      _invalidateSpanCache();
      notifyListeners();
      return;
    }

    final start = sel.start.clamp(0, len);
    final end = sel.end.clamp(0, len);
    if (start >= end) return;

    bool allHave = true;
    for (int i = start; i < end && i < _attrs.length; i++) {
      if (text.codeUnitAt(i) == 10) continue;
      if (!_attrs[i].marks.contains(mark)) {
        allHave = false;
        break;
      }
    }

    final nextAttrs = List<_CharAttr>.from(_attrs);
    for (int i = start; i < end && i < nextAttrs.length; i++) {
      if (text.codeUnitAt(i) == 10) continue;
      final updatedMarks = Set<RichInlineMark>.from(nextAttrs[i].marks);
      if (allHave) {
        updatedMarks.remove(mark);
      } else {
        updatedMarks.add(mark);
      }
      nextAttrs[i] = nextAttrs[i].copyWith(
        marks: Set<RichInlineMark>.unmodifiable(updatedMarks),
      );
    }

    _applyProgrammaticState(
      newValue: value,
      newAttrs: nextAttrs,
      newLineBlocks: List<RichBlockType>.from(_lineBlocks),
      recordUndo: true,
    );
  }

  void toggleBlock(RichBlockType blockType) {
    final curText = text;
    final pos = selection.isValid ? selection.baseOffset.clamp(0, curText.length) : curText.length;
    final lines = curText.split('\n');
    final lineIdx = _countNewlines(curText, 0, pos).clamp(0, lines.length - 1);

    final nextBlocks = List<RichBlockType>.from(_lineBlocks);
    while (nextBlocks.length < lines.length) {
      nextBlocks.add(RichBlockType.paragraph);
    }

    final current = nextBlocks[lineIdx];
    final target = current == blockType ? RichBlockType.paragraph : blockType;
    nextBlocks[lineIdx] = target;

    // For bullet/ordered lists, manage clean Unicode prefix ('• ' / '1. ') safely
    if (blockType == RichBlockType.bulletList ||
        blockType == RichBlockType.orderedList ||
        current == RichBlockType.bulletList ||
        current == RichBlockType.orderedList) {
      int lineStart = 0;
      for (int i = 0; i < lineIdx; i++) {
        lineStart += lines[i].length + 1;
      }
      final line = lines[lineIdx];
      var existingPrefixLen = 0;
      final bulletMatch = _bulletPrefixRegex.firstMatch(line);
      final orderedMatch = _orderedPrefixRegex.firstMatch(line);
      if (bulletMatch != null) {
        existingPrefixLen = bulletMatch.end;
      } else if (orderedMatch != null) {
        existingPrefixLen = orderedMatch.end;
      }

      var newPrefix = '';
      if (target == RichBlockType.bulletList) {
        newPrefix = '• ';
      } else if (target == RichBlockType.orderedList) {
        int orderNum = 1;
        for (int i = lineIdx - 1; i >= 0; i--) {
          if (nextBlocks[i] == RichBlockType.orderedList) {
            orderNum++;
          } else {
            break;
          }
        }
        newPrefix = '$orderNum. ';
      }

      if (existingPrefixLen > 0 || newPrefix.isNotEmpty) {
        final nextText = curText.replaceRange(
          lineStart,
          lineStart + existingPrefixLen,
          newPrefix,
        );
        final nextAttrs = List<_CharAttr>.from(_attrs);
        if (existingPrefixLen > 0) {
          nextAttrs.removeRange(lineStart, lineStart + existingPrefixLen);
        }
        if (newPrefix.isNotEmpty) {
          nextAttrs.insertAll(
            lineStart,
            List<_CharAttr>.filled(newPrefix.length, _CharAttr.empty),
          );
        }
        final delta = newPrefix.length - existingPrefixLen;
        final newOffset = (pos <= lineStart + existingPrefixLen)
            ? lineStart + newPrefix.length
            : (pos + delta).clamp(0, nextText.length);
        _applyProgrammaticState(
          newValue: TextEditingValue(
            text: nextText,
            selection: TextSelection.collapsed(offset: newOffset),
          ),
          newAttrs: nextAttrs,
          newLineBlocks: nextBlocks,
          recordUndo: true,
        );
        return;
      }
    }

    _applyProgrammaticState(
      newValue: value,
      newAttrs: List<_CharAttr>.from(_attrs),
      newLineBlocks: nextBlocks,
      recordUndo: true,
    );
  }

  /// Backward-compatible alias mapping old Markdown toolbar calls cleanly to
  /// native attributed WYSIWYG marks without ever inserting `**`, `*`, or `` ` ``.
  void applyFormat(String prefix, String suffix) {
    if (prefix == '**') {
      toggleMark(RichInlineMark.bold);
    } else if (prefix == '*') {
      toggleMark(RichInlineMark.italic);
    } else if (prefix == '`') {
      toggleMark(RichInlineMark.code);
    } else if (prefix == '~~') {
      toggleMark(RichInlineMark.strike);
    }
  }

  /// Backward-compatible alias mapping old line-prefix calls cleanly to
  /// native block attributes without ever inserting `## `, `### `, or `> `.
  void applyLinePrefix(String prefix) {
    if (prefix == '## ') {
      toggleBlock(RichBlockType.heading2);
    } else if (prefix == '### ') {
      toggleBlock(RichBlockType.heading3);
    } else if (prefix == '> ') {
      toggleBlock(RichBlockType.blockquote);
    } else if (prefix == '• ' || prefix == '- ') {
      toggleBlock(RichBlockType.bulletList);
    } else if (prefix == '1. ') {
      toggleBlock(RichBlockType.orderedList);
    }
  }

  /// Inserts or updates a styled hyperlink WITHOUT exposing `[label](url)`
  /// raw Markdown syntax in the editor text.
  void insertLink({
    String defaultLabel = 'Havola',
    String defaultUrl = 'https://',
  }) {
    final safeHref = ContentUtils.normalizeSafeHref(defaultUrl);
    final label = defaultLabel.trim().isEmpty ? 'Havola' : defaultLabel.trim();
    final curText = text;
    final sel = selection;
    final nextAttrs = List<_CharAttr>.from(_attrs);

    final start = sel.isValid ? sel.start.clamp(0, curText.length) : curText.length;
    final end = sel.isValid ? sel.end.clamp(start, curText.length) : curText.length;

    final linkAttr = _CharAttr(
      marks: start < _attrs.length ? _attrs[start].marks : const <RichInlineMark>{},
      href: safeHref,
    );

    final nextText = curText.replaceRange(start, end, label);
    nextAttrs.removeRange(start, end);
    nextAttrs.insertAll(
      start,
      List<_CharAttr>.filled(label.length, linkAttr),
    );

    _pendingMarks.clear();
    _applyProgrammaticState(
      newValue: TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(offset: start + label.length),
      ),
      newAttrs: nextAttrs,
      newLineBlocks: _syncLineBlocksAfterPlainEdit(nextText),
      recordUndo: true,
    );
  }

  List<RichBlockType> _syncLineBlocksAfterPlainEdit(String nextText) {
    final expected = nextText.isEmpty ? 1 : nextText.split('\n').length;
    final next = List<RichBlockType>.from(_lineBlocks);
    while (next.length < expected) {
      next.add(RichBlockType.paragraph);
    }
    if (next.length > expected) {
      next.removeRange(expected, next.length);
    }
    return next;
  }

  void undo() {
    if (!canUndo) return;
    final current = _undoStack.removeLast();
    _redoStack.add(current);
    final target = _undoStack.last;
    _restoreSnapshot(target);
  }

  void redo() {
    if (!canRedo) return;
    final target = _redoStack.removeLast();
    _undoStack.add(target);
    _restoreSnapshot(target);
  }

  void _restoreSnapshot(_EditorSnapshot snap) {
    _pendingMarks.clear();
    _applyProgrammaticState(
      newValue: TextEditingValue(text: snap.text, selection: snap.selection),
      newAttrs: List<_CharAttr>.from(snap.attrs),
      newLineBlocks: List<RichBlockType>.from(snap.lineBlocks),
      recordUndo: false,
    );
  }

  void _applyProgrammaticState({
    required TextEditingValue newValue,
    required List<_CharAttr> newAttrs,
    required List<RichBlockType> newLineBlocks,
    required bool recordUndo,
  }) {
    _attrs
      ..clear()
      ..addAll(newAttrs);
    _lineBlocks
      ..clear()
      ..addAll(newLineBlocks);
    _invalidateSpanCache();

    _isInternalMutation = true;
    try {
      super.value = newValue;
    } finally {
      _isInternalMutation = false;
    }

    if (recordUndo) {
      _recordSnapshot(force: true);
    }
    notifyListeners();
  }

  void _recordSnapshot({bool force = false}) {
    final now = DateTime.now();
    final snap = _EditorSnapshot(
      text: text,
      selection: selection,
      attrs: List<_CharAttr>.from(_attrs),
      lineBlocks: List<RichBlockType>.from(_lineBlocks),
    );

    if (!force &&
        _undoStack.length > 1 &&
        _pendingMarks.isEmpty &&
        _lastTypingSnapshotAt != null &&
        now.difference(_lastTypingSnapshotAt!) < _typingCoalesceWindow) {
      _undoStack[_undoStack.length - 1] = snap;
      _redoStack.clear();
      _lastTypingSnapshotAt = now;
      return;
    }

    _undoStack.add(snap);
    if (_undoStack.length > _maxHistory) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
    _lastTypingSnapshotAt = now;
  }

  void _invalidateSpanCache() {
    _styleVersion++;
    _cachedSpan = null;
  }

  // ---------------------------------------------------------------------------
  // Native WYSIWYG Rendering (strict 1:1 plain-text character length)
  // ---------------------------------------------------------------------------

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final baseStyle = style ?? const TextStyle(fontSize: 16, height: 1.5);
    final curText = value.text;
    if (curText.isEmpty) {
      return TextSpan(text: '', style: baseStyle);
    }

    final effectiveComposing =
        (withComposing &&
                value.isComposingRangeValid &&
                !value.composing.isCollapsed)
            ? value.composing
            : TextRange.empty;

    if (_cachedSpan != null &&
        _cachedText == curText &&
        _cachedBaseStyle == baseStyle &&
        _cachedDark == dark &&
        _cachedComposing == effectiveComposing &&
        _cachedStyleVersion == _styleVersion) {
      return _cachedSpan!;
    }

    if (_attrs.length != curText.length) {
      _resetAttrsFromPlainText(curText);
    }

    final headingColor =
        dark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
    final accent = AppColors.accent(dark);
    final codeBg = AppColors.inputSurface(dark);
    final quoteColor = dark ? AppColors.primaryLight : AppColors.primaryDark;
    final quoteBg = AppColors.primary.withAlpha(dark ? 28 : 16);
    final highlightBg = dark
        ? const Color(0xFF665200)
        : const Color(0xFFFFE564);

    final children = <TextSpan>[];
    final lines = curText.split('\n');
    int offset = 0;

    for (int lineIdx = 0; lineIdx < lines.length; lineIdx++) {
      final line = lines[lineIdx];
      final lineStart = offset;
      final lineEnd = offset + line.length;
      offset = lineEnd + 1;

      final blockType = lineIdx < _lineBlocks.length
          ? _lineBlocks[lineIdx]
          : RichBlockType.paragraph;

      TextStyle lineStyle = baseStyle;
      switch (blockType) {
        case RichBlockType.heading2:
          lineStyle = baseStyle.copyWith(
            fontWeight: FontWeight.w800,
            fontSize: (baseStyle.fontSize ?? 16) + 4,
            color: headingColor,
          );
        case RichBlockType.heading3:
          lineStyle = baseStyle.copyWith(
            fontWeight: FontWeight.w700,
            fontSize: (baseStyle.fontSize ?? 16) + 2,
            color: headingColor,
          );
        case RichBlockType.blockquote:
          lineStyle = baseStyle.copyWith(
            fontStyle: FontStyle.italic,
            color: quoteColor,
            backgroundColor: quoteBg,
          );
        case RichBlockType.codeBlock:
          lineStyle = baseStyle.copyWith(
            fontFamily: 'monospace',
            fontSize: (baseStyle.fontSize ?? 16) - 1.5,
            backgroundColor: codeBg,
            color: dark ? AppColors.codeText : AppColors.textPrimaryLight,
          );
        case RichBlockType.bulletList:
        case RichBlockType.orderedList:
        case RichBlockType.paragraph:
          lineStyle = baseStyle;
      }

      if (line.isNotEmpty) {
        // Highlight leading list indicator cleanly without shifting character indices
        int contentStart = lineStart;
        if (blockType == RichBlockType.bulletList) {
          final m = _bulletPrefixRegex.firstMatch(line);
          if (m != null) {
            children.add(
              TextSpan(
                text: line.substring(0, m.end),
                style: lineStyle.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w900,
                ),
              ),
            );
            contentStart = lineStart + m.end;
          }
        } else if (blockType == RichBlockType.orderedList) {
          final m = _orderedPrefixRegex.firstMatch(line);
          if (m != null) {
            children.add(
              TextSpan(
                text: line.substring(0, m.end),
                style: lineStyle.copyWith(
                  color: accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            );
            contentStart = lineStart + m.end;
          }
        }

        // Emit run-length coalesced inline spans for O(runs) instead of O(chars)
        if (contentStart < lineEnd) {
          int runStart = contentStart;
          _CharAttr runAttr = _attrs[contentStart];

          for (int i = contentStart + 1; i <= lineEnd; i++) {
            final atEnd = i == lineEnd;
            if (atEnd || !_attrs[i].sameStyleAs(runAttr)) {
              children.add(
                TextSpan(
                  text: curText.substring(runStart, i),
                  style: _resolveInlineStyle(
                    lineStyle,
                    runAttr,
                    accent: accent,
                    codeBg: codeBg,
                    highlightBg: highlightBg,
                    headingColor: headingColor,
                  ),
                ),
              );
              if (!atEnd) {
                runStart = i;
                runAttr = _attrs[i];
              }
            }
          }
        }
      }

      if (lineIdx < lines.length - 1) {
        children.add(TextSpan(text: '\n', style: baseStyle));
      }
    }

    final finalChildren = effectiveComposing != TextRange.empty
        ? _applyComposingUnderline(children, effectiveComposing, baseStyle)
        : children;

    final result = TextSpan(children: finalChildren, style: baseStyle);
    _cachedText = curText;
    _cachedBaseStyle = baseStyle;
    _cachedDark = dark;
    _cachedComposing = effectiveComposing;
    _cachedStyleVersion = _styleVersion;
    _cachedSpan = result;
    return result;
  }

  TextStyle _resolveInlineStyle(
    TextStyle base,
    _CharAttr attr, {
    required Color accent,
    required Color codeBg,
    required Color highlightBg,
    required Color headingColor,
  }) {
    if (attr.marks.isEmpty && attr.href == null) return base;
    var s = base;
    if (attr.marks.contains(RichInlineMark.bold)) {
      s = s.copyWith(fontWeight: FontWeight.w800, color: headingColor);
    }
    if (attr.marks.contains(RichInlineMark.italic)) {
      s = s.copyWith(fontStyle: FontStyle.italic);
    }
    if (attr.marks.contains(RichInlineMark.code)) {
      s = s.copyWith(
        fontFamily: 'monospace',
        fontSize: (base.fontSize ?? 16) * 0.9,
        color: accent,
        backgroundColor: codeBg,
      );
    }
    if (attr.marks.contains(RichInlineMark.highlight)) {
      s = s.copyWith(
        backgroundColor: highlightBg,
        color: headingColor,
      );
    }
    if (attr.marks.contains(RichInlineMark.strike)) {
      s = s.copyWith(decoration: TextDecoration.lineThrough);
    }
    if (attr.href != null) {
      s = s.copyWith(
        color: accent,
        decoration: TextDecoration.underline,
        decorationColor: accent,
        fontWeight: FontWeight.w600,
      );
    }
    return s;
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
}
