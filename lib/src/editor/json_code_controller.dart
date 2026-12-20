import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../core/json_diagnostic.dart';

/// The smallest replacement `(start, end, insert)` that turns [from] into [to].
///
/// [prefixLimit] pins ambiguous edits (typing `a` next to another `a`) to the
/// caret.
(int, int, String) textDiff(String from, String to, {int? prefixLimit}) {
  final shortest = math.min(from.length, to.length);
  final limit = math.min(prefixLimit ?? shortest, shortest);
  var prefix = 0;
  while (prefix < limit && from.codeUnitAt(prefix) == to.codeUnitAt(prefix)) {
    prefix++;
  }
  var suffix = 0;
  while (suffix < shortest - prefix &&
      from.codeUnitAt(from.length - 1 - suffix) ==
          to.codeUnitAt(to.length - 1 - suffix)) {
    suffix++;
  }
  return (
    prefix,
    from.length - suffix,
    to.substring(prefix, to.length - suffix),
  );
}

class _Edit {
  const _Edit(this.start, this.removed, this.inserted, this.before, this.after);

  final int start;
  final String removed;
  final String inserted;
  final TextSelection before;
  final TextSelection after;

  /// Joins consecutive typing or deleting into one undo step.
  _Edit? merge(_Edit next) {
    final end = start + inserted.length;
    final typing =
        inserted.isNotEmpty &&
        next.inserted.isNotEmpty &&
        next.inserted != ' ' &&
        next.start >= start &&
        next.start + next.removed.length <= end;
    if (typing) {
      final text = inserted.replaceRange(
        next.start - start,
        next.start - start + next.removed.length,
        next.inserted,
      );
      return _Edit(start, removed, text, before, next.after);
    }
    final deleting =
        inserted.isEmpty &&
        next.inserted.isEmpty &&
        next.start + next.removed.length == start;
    if (deleting) {
      return _Edit(next.start, next.removed + removed, '', before, next.after);
    }
    return null;
  }
}

/// Model of the text view: document, selection, history, folding and search.
///
/// Offsets are UTF-16 positions in [text]; lines are zero-based. Line breaks
/// are normalized to `\n`.
class JsonCodeController extends ChangeNotifier {
  JsonCodeController({String text = '', this.indent = 2})
    : _text = _normalize(text);

  static const int _historyLimit = 500;
  static const Map<String, String> _pairs = {'{': '}', '[': ']', '"': '"'};

  /// Spaces added per indentation level.
  final int indent;

  String _text;
  TextSelection _selection = const TextSelection.collapsed(offset: 0);
  TextRange _composing = TextRange.empty;
  int _revision = 0;
  int _foldRevision = 0;
  int _revealRevision = 0;

  JsonTextIndex? _index;
  Map<int, int>? _partners;
  Map<int, int>? _blocks;

  final List<_Edit> _undo = [];
  final List<_Edit> _redo = [];
  bool _canMerge = false;

  /// Opening lines of the folded blocks.
  final Set<int> _folded = {};

  RegExp? _pattern;
  List<TextRange> _matches = const [];
  int _activeMatch = -1;

  static String _normalize(String text) =>
      text.contains('\r') ? text.replaceAll(RegExp(r'\r\n?'), '\n') : text;

  // ------------------------------------------------------------- document

  String get text => _text;

  /// Replaces the whole document as a single undo step.
  set text(String value) {
    final next = _normalize(value);
    if (next == _text) return;
    final (start, end, insert) = textDiff(_text, next);
    replace(
      start,
      end,
      insert,
      selection: TextSelection.collapsed(
        offset: _selection.extentOffset.clamp(0, next.length),
      ),
    );
  }

  /// Changes every time [text] changes.
  int get revision => _revision;

  JsonTextIndex get _lines => _index ??= JsonTextIndex(_text);

  int get lineCount => _lines.lineCount;

  int lineOf(int offset) => _lines.locate(offset).$1;

  int lineStart(int line) => _lines.lineStart(line);

  /// Offset just before the line break of [line].
  int lineEnd(int line) =>
      line + 1 < lineCount ? lineStart(line + 1) - 1 : _text.length;

  String lineText(int line) => _text.substring(lineStart(line), lineEnd(line));

  // ------------------------------------------------------------ selection

  TextSelection get selection => _selection;

  set selection(TextSelection value) => setEditing(value, TextRange.empty);

  /// Range the input method is still composing.
  TextRange get composing => _composing;

  String get selectedText => _selection.textInside(_text);

  /// Changes whenever the view should scroll to the selection, even if the
  /// selection itself stayed the same.
  int get revealRevision => _revealRevision;

  /// Sets selection and composing range together (used by the input method).
  void setEditing(TextSelection selection, TextRange composing) {
    final next = _clamp(selection);
    if (next == _selection && composing == _composing) return;
    if (next != _selection) _canMerge = false;
    _selection = next;
    _composing = composing;
    _unfoldAround(next);
    notifyListeners();
  }

  /// Moves the caret to [line] / [column] and brings it into view.
  void moveTo(int line, [int column = 0]) {
    final safeLine = line.clamp(0, lineCount - 1);
    final offset = math.min(lineStart(safeLine) + column, lineEnd(safeLine));
    _revealRevision++;
    _selection = TextSelection.collapsed(offset: offset);
    _composing = TextRange.empty;
    _canMerge = false;
    _unfoldAround(_selection);
    notifyListeners();
  }

  void selectAll() =>
      selection = TextSelection(baseOffset: 0, extentOffset: _text.length);

  TextSelection _clamp(TextSelection s) => TextSelection(
    baseOffset: s.baseOffset.clamp(0, _text.length),
    extentOffset: s.extentOffset.clamp(0, _text.length),
  );

  /// The next (or previous) grapheme boundary.
  int characterBoundary(int offset, {required bool forward}) {
    if (forward ? offset >= _text.length : offset <= 0) return offset;
    final from = math.max(0, offset - 32);
    final window = _text.substring(from, math.min(_text.length, offset + 32));
    final range = CharacterRange.at(window, offset - from);
    if (forward) {
      if (range.isEmpty) range.moveNext();
      return from + range.stringBeforeLength + range.current.length;
    }
    if (range.isEmpty) range.moveBack();
    return from + range.stringBeforeLength;
  }

  /// 0 = whitespace, 1 = word character, 2 = punctuation.
  int _kindAt(int offset) {
    final c = _text.codeUnitAt(offset);
    if (c == 0x20 || c == 0x09 || c == 0x0A) return 0;
    final word =
        (c >= 0x30 && c <= 0x39) ||
        (c >= 0x41 && c <= 0x5A) ||
        (c >= 0x61 && c <= 0x7A) ||
        c == 0x5F ||
        c >= 0x80;
    return word ? 1 : 2;
  }

  /// Where a word-wise caret movement from [offset] ends.
  int wordBoundary(int offset, {required bool forward}) {
    final step = forward ? 1 : -1;
    final ahead = forward ? 0 : -1;
    bool inside(int i) => i + ahead >= 0 && i + ahead < _text.length;
    var i = offset;
    while (inside(i) && _kindAt(i + ahead) == 0) {
      i += step;
    }
    if (!inside(i)) return i;
    final kind = _kindAt(i + ahead);
    while (inside(i) && _kindAt(i + ahead) == kind) {
      i += step;
    }
    return i;
  }

  /// The word (or run of punctuation / spaces) around [offset].
  TextSelection wordAt(int offset) {
    final line = lineOf(offset);
    final start = lineStart(line);
    final end = lineEnd(line);
    if (start == end) return TextSelection.collapsed(offset: start);
    var probe = math.min(offset, end - 1);
    if (probe > start && _kindAt(probe) != 1 && _kindAt(probe - 1) == 1) {
      probe--;
    }
    final kind = _kindAt(probe);
    var from = probe;
    var to = probe + 1;
    while (from > start && _kindAt(from - 1) == kind) {
      from--;
    }
    while (to < end && _kindAt(to) == kind) {
      to++;
    }
    return TextSelection(baseOffset: from, extentOffset: to);
  }

  // -------------------------------------------------------------- editing

  /// Replaces `start..end` with [insert]. Every change goes through here.
  /// With [merge] the edit may join the previous undo step.
  void replace(
    int start,
    int end,
    String insert, {
    TextSelection? selection,
    TextRange composing = TextRange.empty,
    bool merge = false,
  }) {
    final text = _normalize(insert);
    final after =
        selection ?? TextSelection.collapsed(offset: start + text.length);
    final removed = _text.substring(start, end);
    if (removed == text) {
      setEditing(after, composing);
      return;
    }
    final edit = _Edit(start, removed, text, _selection, after);
    final merged =
        merge && _canMerge && _undo.isNotEmpty ? _undo.last.merge(edit) : null;
    if (merged != null) {
      _undo.last = merged;
    } else {
      _undo.add(edit);
      if (_undo.length > _historyLimit) _undo.removeAt(0);
    }
    _redo.clear();
    _canMerge = merge && !text.contains('\n');
    _apply(start, end, text, after, composing);
  }

  void _apply(
    int start,
    int end,
    String insert,
    TextSelection selection, [
    TextRange composing = TextRange.empty,
  ]) {
    if (_folded.isNotEmpty) {
      final line = lineOf(start);
      final removed = '\n'.allMatches(_text.substring(start, end)).length;
      final added = '\n'.allMatches(insert).length;
      final shifted = {
        for (final f in _folded)
          if (f < line || (f == line && removed == 0 && added == 0))
            f
          else if (f > line + removed)
            f + added - removed,
      };
      _folded
        ..clear()
        ..addAll(shifted);
      _foldRevision++;
    }
    _text = _text.replaceRange(start, end, insert);
    _index = null;
    _partners = null;
    _blocks = null;
    _revision++;
    _selection = _clamp(selection);
    _composing = composing;
    _unfoldAround(_selection);
    _findMatches();
    notifyListeners();
  }

  bool _insideString(int offset) {
    var inside = false;
    for (var i = lineStart(lineOf(offset)); i < offset; i++) {
      final c = _text.codeUnitAt(i);
      if (c == 0x5C) {
        i++;
      } else if (c == 0x22) {
        inside = !inside;
      }
    }
    return inside;
  }

  /// Handles a character typed by the user: auto-closes brackets and quotes,
  /// steps over an existing closer, wraps a selection and dedents closers.
  void type(String char) {
    if (char == '\n') return newLine();
    final start = _selection.start;
    final end = _selection.end;
    final collapsed = start == end;
    final next = end < _text.length ? _text[end] : '';
    final inString = _insideString(start);
    final isCloser = char == '}' || char == ']';
    if (collapsed && next == char) {
      final stepOver =
          char == '"'
              ? inString && (start == 0 || _text[start - 1] != r'\')
              : isCloser && !inString;
      if (stepOver) {
        selection = TextSelection.collapsed(offset: start + 1);
        return;
      }
    }
    final closer = _pairs[char];
    if (closer != null) {
      if (!collapsed) {
        replace(
          start,
          end,
          '$char$selectedText$closer',
          selection: TextSelection(
            baseOffset: start + 1,
            extentOffset: end + 1,
          ),
        );
        return;
      }
      if (!inString && (next.isEmpty || ' \n\t,:}]'.contains(next))) {
        replace(
          start,
          end,
          '$char$closer',
          selection: TextSelection.collapsed(offset: start + 1),
        );
        return;
      }
    }
    if (isCloser && collapsed) {
      final from = lineStart(lineOf(start));
      final before = _text.substring(from, start);
      if (before.length >= _indentUnit.length && before.trim().isEmpty) {
        replace(start - _indentUnit.length, start, char);
        return;
      }
    }
    replace(start, end, char, merge: true);
  }

  String get _indentUnit => ' ' * (indent > 0 ? indent : 2);

  /// Inserts a line break, keeping (and after a bracket deepening) the indent.
  void newLine() {
    final start = _selection.start;
    final end = _selection.end;
    final before = _text.substring(lineStart(lineOf(start)), start);
    final base = RegExp(r'^[ \t]*').stringMatch(before)!;
    final trimmed = before.trimRight();
    final opens = trimmed.endsWith('{') || trimmed.endsWith('[');
    final inner = opens ? '$base$_indentUnit' : base;
    final closes =
        opens && RegExp(r'[ \t]*[}\]]').matchAsPrefix(_text, end) != null;
    replace(
      start,
      end,
      closes ? '\n$inner\n$base' : '\n$inner',
      selection: TextSelection.collapsed(offset: start + 1 + inner.length),
    );
  }

  /// Deletes the selection, or everything between the caret and [target].
  void delete(int target) {
    var start = _selection.start;
    var end = _selection.end;
    if (start == end) {
      final backwards = target < end;
      start = math.min(target, end);
      end = math.max(target, end);
      // Backspace inside an empty pair removes both characters.
      if (backwards &&
          end - start == 1 &&
          end < _text.length &&
          _pairs[_text[start]] == _text[end]) {
        end++;
      }
    }
    if (start != end) replace(start, end, '', merge: true);
  }

  /// Tab / Shift+Tab.
  void indentSelection({bool outdent = false}) {
    final start = _selection.start;
    final end = _selection.end;
    final unit = _indentUnit;
    final first = lineOf(start);
    var last = lineOf(end);
    if (last > first && end == lineStart(last)) last--;
    if (!outdent && first == last) {
      final column = start - lineStart(first);
      replace(start, end, ' ' * (unit.length - column % unit.length));
      return;
    }
    final from = lineStart(first);
    final to = lineEnd(last);
    final leading = RegExp('^(\t| {1,${unit.length}})');
    final changed = [
      for (final line in _text.substring(from, to).split('\n'))
        outdent ? line.replaceFirst(leading, '') : '$unit$line',
    ].join('\n');
    final delta = changed.length - (to - from);
    replace(
      from,
      to,
      changed,
      selection:
          first == last
              ? TextSelection.collapsed(offset: math.max(from, start + delta))
              : TextSelection(
                baseOffset: from,
                extentOffset: from + changed.length,
              ),
    );
  }

  // -------------------------------------------------------------- history

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  void undo() {
    if (!canUndo) return;
    final e = _undo.removeLast();
    _redo.add(e);
    _canMerge = false;
    _apply(e.start, e.start + e.inserted.length, e.removed, e.before);
  }

  void redo() {
    if (!canRedo) return;
    final e = _redo.removeLast();
    _undo.add(e);
    _canMerge = false;
    _apply(e.start, e.start + e.removed.length, e.inserted, e.after);
  }

  void clearHistory() {
    _undo.clear();
    _redo.clear();
    _canMerge = false;
    notifyListeners();
  }

  // ----------------------------------------------------- brackets, folding

  /// One string-aware pass that pairs brackets and finds foldable blocks.
  void _scanBrackets() {
    final partners = <int, int>{};
    final blocks = <int, int>{};
    final stack = <(int, int)>[]; // (offset, line)
    var line = 0;
    var inString = false;
    for (var i = 0; i < _text.length; i++) {
      final c = _text.codeUnitAt(i);
      if (c == 0x0A) {
        line++;
        inString = false;
      } else if (inString) {
        if (c == 0x5C && i + 1 < _text.length && _text[i + 1] != '\n') {
          i++;
        } else if (c == 0x22) {
          inString = false;
        }
      } else if (c == 0x22) {
        inString = true;
      } else if (c == 0x7B || c == 0x5B) {
        stack.add((i, line));
      } else if (c == 0x7D || c == 0x5D) {
        final opener = c == 0x7D ? 0x7B : 0x5B;
        final at = stack.lastIndexWhere(
          (e) => _text.codeUnitAt(e.$1) == opener,
        );
        if (at < 0) continue;
        final (open, openLine) = stack[at];
        stack.length = at;
        partners[open] = i;
        partners[i] = open;
        // Outer blocks close last, so they win for a shared opening line.
        if (line - openLine > 1) blocks[openLine] = line;
      }
    }
    _partners = partners;
    _blocks = blocks;
  }

  Map<int, int> get _foldable {
    if (_blocks == null) _scanBrackets();
    return _blocks!;
  }

  /// The two brackets next to the caret that belong together, if any.
  (int, int)? get matchingBrackets {
    if (!_selection.isCollapsed) return null;
    if (_partners == null) _scanBrackets();
    final caret = _selection.extentOffset;
    for (final offset in [caret, caret - 1]) {
      final partner = _partners![offset];
      if (partner != null) return (offset, partner);
    }
    return null;
  }

  /// Changes every time a block is folded or unfolded.
  int get foldRevision => _foldRevision;

  bool canFold(int line) => _foldable.containsKey(line);

  bool isFolded(int line) => _folded.contains(line) && canFold(line);

  /// The first line shown after [line], skipping a folded block.
  int nextVisibleLine(int line) => isFolded(line) ? _foldable[line]! : line + 1;

  bool _hides(int opening, int line) {
    final closing = _foldable[opening];
    return closing != null && line > opening && line < closing;
  }

  /// Moves an [offset] that is inside a folded block just past it.
  int skipFolded(int offset, {required bool forward}) {
    var result = offset;
    for (final f in _folded.toList()..sort()) {
      if (_hides(f, lineOf(result))) {
        result = forward ? lineStart(_foldable[f]!) : lineEnd(f);
      }
    }
    return result;
  }

  void _unfoldAround(TextSelection s) {
    if (_folded.isEmpty) return;
    final lines = [lineOf(s.baseOffset), lineOf(s.extentOffset)];
    final before = _folded.length;
    _folded.removeWhere((f) => lines.any((line) => _hides(f, line)));
    if (_folded.length != before) _foldRevision++;
  }

  /// The selection with its end moved past any folded block it reaches into,
  /// so that copying a folded line copies the whole block.
  TextSelection selectionWithFolds(TextSelection s) {
    if (_folded.isEmpty || s.isCollapsed) return s;
    var end = s.end;
    for (final f in _folded.toList()..sort()) {
      final closing = _foldable[f];
      if (closing == null) continue;
      final opening = lineEnd(f);
      if (s.start > opening || end <= opening || end > lineStart(closing)) {
        continue;
      }
      final newline = end == opening + 1 && lineEnd(closing) < _text.length;
      end = lineEnd(closing) + (newline ? 1 : 0);
    }
    return TextSelection(baseOffset: s.start, extentOffset: end);
  }

  /// Text to copy for the current selection, folded blocks included.
  String get copyableText => selectionWithFolds(_selection).textInside(_text);

  void toggleFold(int line) => isFolded(line) ? unfold(line) : fold(line);

  void fold(int line) {
    if (!canFold(line) || !_folded.add(line)) return;
    _afterFold();
  }

  void unfold(int line) {
    if (_folded.remove(line)) _afterFold();
  }

  /// Folds every block except the outermost one.
  void foldAll() {
    _folded.addAll(_foldable.keys.where((line) => line > 0));
    _afterFold();
  }

  void unfoldAll() {
    _folded.clear();
    _afterFold();
  }

  /// Keeps the selection out of hidden lines and notifies.
  void _afterFold() {
    final base = skipFolded(_selection.baseOffset, forward: false);
    final extent = skipFolded(_selection.extentOffset, forward: false);
    _selection = TextSelection(baseOffset: base, extentOffset: extent);
    _foldRevision++;
    notifyListeners();
  }

  // --------------------------------------------------------------- search

  /// Non-empty matches of the current search, in document order.
  List<TextRange> get matches => _matches;

  /// Index into [matches] of the current one, or -1.
  int get activeMatch => _activeMatch;

  /// Highlights [pattern] and selects its first match at or after the caret.
  /// `null` ends the search.
  void search(RegExp? pattern) {
    _pattern = pattern;
    _activeMatch = -1;
    _findMatches();
    if (_matches.isEmpty) {
      notifyListeners();
    } else {
      final at = _matches.indexWhere((m) => m.start >= _selection.start);
      _activate(at < 0 ? 0 : at);
    }
  }

  void nextMatch() {
    if (_matches.isEmpty) return;
    final at = _matches.indexWhere((m) => m.start >= _selection.end);
    _activate(at < 0 ? 0 : at);
  }

  void previousMatch() {
    if (_matches.isEmpty) return;
    final at = _matches.lastIndexWhere((m) => m.end <= _selection.start);
    _activate(at < 0 ? _matches.length - 1 : at);
  }

  void _activate(int index) {
    _activeMatch = index;
    final m = _matches[index];
    _revealRevision++;
    _selection = TextSelection(baseOffset: m.start, extentOffset: m.end);
    _composing = TextRange.empty;
    _canMerge = false;
    _unfoldAround(_selection);
    notifyListeners();
  }

  void _findMatches() {
    final pattern = _pattern;
    _matches =
        pattern == null
            ? const []
            : [
              for (final m in pattern.allMatches(_text))
                if (m.end > m.start) TextRange(start: m.start, end: m.end),
            ];
    _activeMatch =
        _matches.isEmpty ? -1 : _activeMatch.clamp(0, _matches.length - 1);
  }
}
