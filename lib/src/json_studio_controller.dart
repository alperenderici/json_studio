import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/json_diagnostic.dart';
import 'core/json_edit.dart';
import 'core/json_parser.dart';
import 'core/json_path.dart';
import 'core/json_tree.dart';
import 'editor/json_code_controller.dart';

/// The two ways a document can be shown.
enum JsonStudioMode { tree, text }

/// Owns the document of a [JsonStudio] and exposes everything you may want to
/// drive from outside: switching views, formatting, searching, folding,
/// undo/redo and programmatic edits.
///
/// ```dart
/// final controller = JsonStudioController(json: '{"hello": "world"}');
/// ...
/// controller.format();
/// final value = controller.value; // decoded Map / List / ...
/// ```
///
/// Create it in `initState` and call [dispose] when you are done.
class JsonStudioController extends ChangeNotifier {
  /// [json] may be a JSON text (`String`) or any already decoded value
  /// (`Map`, `List`, ...). [text] is an alternative to [json] for clarity.
  JsonStudioController({
    Object? json,
    String? text,
    JsonStudioMode mode = JsonStudioMode.tree,
    this.indent = 2,
    int initialExpandDepth = 1,
    Duration parseDelay = const Duration(milliseconds: 180),
  }) : _mode = mode,
       _parseDelay = parseDelay {
    final initialText =
        text ??
        (json is String
            ? json
            : (json == null ? '' : encodeJson(json, indent: indent)));
    _text = initialText;
    code = JsonCodeController(text: initialText, indent: indent);
    _lastRevision = code.revision;
    _parse(initialText);
    if (_value != null) {
      _expanded = JsonTreeBuilder.containerIds(
        _value,
        maxDepth: initialExpandDepth,
      );
    }
    code.addListener(_onCodeChanged);
  }

  /// Spaces used when the document is (re)formatted.
  final int indent;

  /// Model of the text view. Exposed for advanced use only.
  late final JsonCodeController code;

  /// Focus node of the text editor.
  final FocusNode editorFocus = FocusNode(debugLabel: 'JsonStudio editor');

  /// Focus node of the search field.
  final FocusNode searchFocus = FocusNode(debugLabel: 'JsonStudio search');

  final Duration _parseDelay;
  Timer? _parseTimer;
  bool _disposed = false;
  bool _selfEdit = false;
  int _lastRevision = 0;
  (int, int) _lastSearch = (0, -1);
  String _text = '';

  JsonStudioMode _mode;
  Object? _value;
  bool _isEmpty = false;
  List<JsonDiagnostic> _diagnostics = const [];
  int _valueRevision = 0;
  int _textRevision = 0;

  // Tree state
  Set<String> _expanded = <String>{r'$'};
  List<JsonTreeRow>? _rows;
  JsonPath? _selected;
  int _focusTick = 0;
  JsonPath? _focusPath;

  String? _editRequestId;
  bool _editRequestKey = false;

  // Search state
  bool _searchVisible = false;
  String _query = '';
  bool _caseSensitive = false;
  bool _useRegex = false;
  bool _regexInvalid = false;
  List<JsonTreeMatch> _treeMatches = const [];
  int _treeActive = -1;
  Set<String> _treeMatchIds = const {};

  // ---------------------------------------------------------------- state

  JsonStudioMode get mode => _mode;

  /// Current JSON text exactly as typed.
  String get text => _text;

  /// Last successfully decoded value. While the text is invalid this still
  /// holds the previous valid value (the tree keeps showing it).
  Object? get value => _value;

  /// `true` when the text is valid JSON with a value.
  bool get isValid => _diagnostics.isEmpty && !_isEmpty;

  /// The text is blank.
  bool get isEmpty => _isEmpty;

  /// All current problems; empty when valid.
  List<JsonDiagnostic> get diagnostics => _diagnostics;

  bool get hasErrors => _diagnostics.isNotEmpty;

  /// Increments every time the *valid* decoded value changes.
  int get valueRevision => _valueRevision;

  /// Increments every time the text changes.
  int get textRevision => _textRevision;

  bool get canUndo => code.canUndo;
  bool get canRedo => code.canRedo;

  // ----------------------------------------------------------- tree state

  List<JsonTreeRow> get rows =>
      _rows ??= JsonTreeBuilder.flatten(_value, _expanded);

  /// A parse error exists but the tree still shows the last valid value.
  bool get isTreeStale => hasErrors && _value != null;

  JsonPath? get selectedPath => _selected;

  /// Changes whenever the tree should scroll to [focusPath].
  int get focusTick => _focusTick;
  JsonPath? get focusPath => _focusPath;

  bool isExpanded(JsonPath path) => _expanded.contains(path.id);

  void toggleExpanded(JsonPath path) {
    final id = path.id;
    if (!_expanded.remove(id)) _expanded.add(id);
    _invalidateRows();
    notifyListeners();
  }

  void setExpanded(JsonPath path, bool expanded) {
    final changed =
        expanded ? _expanded.add(path.id) : _expanded.remove(path.id);
    if (!changed) return;
    _invalidateRows();
    notifyListeners();
  }

  void select(JsonPath? path) {
    if (_selected == path) return;
    _selected = path;
    notifyListeners();
  }

  /// Expands every container (tree) or unfolds every block (text).
  void expandAll() {
    if (_mode == JsonStudioMode.tree) {
      _expanded = JsonTreeBuilder.containerIds(_value);
      _invalidateRows();
      notifyListeners();
    } else {
      unfoldAll();
    }
  }

  /// Collapses every container (tree) or folds every block (text), keeping
  /// the root open.
  void collapseAll() {
    if (_mode == JsonStudioMode.tree) {
      _expanded = <String>{r'$'};
      _invalidateRows();
      notifyListeners();
    } else {
      foldAll();
    }
  }

  /// Id of the node the tree should start editing, if any.
  String? get editRequestId => _editRequestId;

  /// Asks the tree to start inline editing of [path] (its key or its value).
  void requestEdit(JsonPath path, {bool key = false}) {
    _editRequestId = path.id;
    _editRequestKey = key;
    revealPath(path);
  }

  /// Returns (and clears) a pending edit request: `true` = key, `false` = value.
  bool? takeEditRequest(String id) {
    if (_editRequestId != id) return null;
    _editRequestId = null;
    return _editRequestKey;
  }

  /// Expands all ancestors of [path], selects it and asks the tree to scroll.
  void revealPath(JsonPath path) {
    for (final ancestor in path.ancestors) {
      _expanded.add(ancestor.id);
    }
    _selected = path;
    _focusPath = path;
    _focusTick++;
    _invalidateRows();
    notifyListeners();
  }

  // ---------------------------------------------------------------- mode

  void setMode(JsonStudioMode mode) {
    if (_mode == mode) return;
    _mode = mode;
    // The text view only searches while it is shown.
    if (mode == JsonStudioMode.tree) code.search(null);
    _applySearch(jump: true);
    notifyListeners();
  }

  void toggleMode() => setMode(
    _mode == JsonStudioMode.tree ? JsonStudioMode.text : JsonStudioMode.tree,
  );

  // ------------------------------------------------------------- content

  /// Replaces the whole document with [text].
  void setText(String text, {bool clearHistory = false}) {
    _replaceCode(text, caret: 0);
    if (clearHistory) code.clearHistory();
    _parseTimer?.cancel();
    _text = text;
    _textRevision++;
    _parse(text);
    _afterParse(resetTree: true);
  }

  /// Replaces the whole document with an already decoded value.
  void setJson(Object? json, {bool clearHistory = false}) {
    setText(
      json is String ? json : encodeJson(json, indent: indent),
      clearHistory: clearHistory,
    );
  }

  /// Pretty prints a valid document with [indent] spaces.
  bool format() {
    if (!_canTransform) return false;
    _commit(_value);
    return true;
  }

  /// Removes all whitespace from a valid document.
  bool minify() {
    if (!_canTransform) return false;
    _commit(_value, minified: true);
    return true;
  }

  /// Sorts all object keys alphabetically (recursively).
  bool sortKeys() {
    if (!_canTransform) return false;
    _commit(sortKeysDeep(_value));
    return true;
  }

  bool get _canTransform => _diagnostics.isEmpty && !_isEmpty && _value != null;

  void undo() {
    if (code.canUndo) code.undo();
  }

  void redo() {
    if (code.canRedo) code.redo();
  }

  Future<void> copyText() => Clipboard.setData(ClipboardData(text: _text));

  // ---------------------------------------------------------- tree edits

  /// Whether the tree can currently be edited (valid, non-empty document).
  bool get canEditTree => _diagnostics.isEmpty && !_isEmpty && _value != null;

  void updateValue(JsonPath path, Object? newValue) {
    if (!canEditTree) return;
    _commit(JsonEdit.setAt(_value, path, newValue));
  }

  void renameKey(JsonPath path, String newKey) {
    if (!canEditTree || path.last is! String || newKey.isEmpty) return;
    final oldKey = path.last as String;
    final parent = readAt(_value, path.parent);
    if (parent is Map && parent.containsKey(newKey) && newKey != oldKey) return;
    final newPath = path.replaceLast(newKey);
    final oldId = path.id;
    final newId = newPath.id;
    _expanded = {
      for (final id in _expanded)
        if (id == oldId || id.startsWith('$oldId.') || id.startsWith('$oldId['))
          newId + id.substring(oldId.length)
        else
          id,
    };
    if (_selected == path) _selected = newPath;
    _commit(JsonEdit.renameKey(_value, path, newKey));
  }

  /// Adds [value] to the container at [parent]. For objects, [key] names it.
  void addChild(JsonPath parent, Object? value, {String? key}) {
    if (!canEditTree) return;
    _expanded.add(parent.id);
    _commit(JsonEdit.addChild(_value, parent, value, key: key));
  }

  void removeAt(JsonPath path) {
    if (!canEditTree) return;
    if (path.isRoot) {
      _commit(null);
      return;
    }
    if (_selected == path) _selected = null;
    _commit(JsonEdit.removeAt(_value, path));
  }

  void duplicate(JsonPath path) {
    if (!canEditTree) return;
    _commit(JsonEdit.duplicate(_value, path));
  }

  void moveUp(JsonPath path) {
    if (!canEditTree) return;
    _commit(JsonEdit.move(_value, path, -1));
  }

  void moveDown(JsonPath path) {
    if (!canEditTree) return;
    _commit(JsonEdit.move(_value, path, 1));
  }

  void changeType(JsonPath path, JsonNodeType type) {
    if (!canEditTree) return;
    final current = readAt(_value, path);
    if (jsonTypeOf(current) == type) return;
    _commit(JsonEdit.setAt(_value, path, defaultValueFor(type)));
  }

  /// Starts a new document from an empty object / array (tree, empty doc).
  void startDocument(JsonNodeType type) {
    setJson(defaultValueFor(type));
    _expanded = <String>{r'$'};
    _invalidateRows();
    notifyListeners();
  }

  // -------------------------------------------------------------- search

  bool get searchVisible => _searchVisible;
  String get query => _query;
  bool get caseSensitive => _caseSensitive;
  bool get useRegex => _useRegex;
  bool get regexInvalid => _regexInvalid;

  /// Number of matches in the active view.
  int get matchCount =>
      _mode == JsonStudioMode.tree ? _treeMatches.length : code.matches.length;

  /// One-based index of the current match, or 0.
  int get activeMatchNumber =>
      (_mode == JsonStudioMode.tree ? _treeActive : code.activeMatch) + 1;

  /// Tree-search hit ids (`path|k` / `path|v`) for row highlighting.
  Set<String> get treeMatchIds => _treeMatchIds;

  String? get activeTreeMatchId =>
      _treeActive >= 0 && _treeActive < _treeMatches.length
          ? _treeMatches[_treeActive].id
          : null;

  /// Bumped on every [openSearch] so the field selects its text again.
  int get searchOpenTick => _searchOpenTick;
  int _searchOpenTick = 0;

  /// Where the focus was before the search field took it.
  FocusNode? _focusBeforeSearch;

  void openSearch() {
    final primary = FocusManager.instance.primaryFocus;
    if (primary != null && primary != searchFocus) _focusBeforeSearch = primary;

    // Like most editors: search for the selected word.
    if (_mode == JsonStudioMode.text && !code.selection.isCollapsed) {
      final selected = code.selectedText;
      if (selected.length <= 200 && !selected.contains('\n')) {
        _query = selected;
        _applySearch(jump: false);
      }
    }
    _searchOpenTick++;
    if (!_searchVisible) {
      _searchVisible = true;
      notifyListeners();
      // Focus after the field is built.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => searchFocus.requestFocus(),
      );
    } else {
      notifyListeners();
      searchFocus.requestFocus();
    }
  }

  void closeSearch() {
    if (!_searchVisible && _query.isEmpty) return;
    _searchVisible = false;
    _query = '';
    _treeMatches = const [];
    _treeMatchIds = const {};
    _treeActive = -1;
    _regexInvalid = false;
    code.search(null);
    notifyListeners();
    // Give the keyboard back, otherwise shortcuts stop working.
    final back = _focusBeforeSearch;
    _focusBeforeSearch = null;
    if (back != null && back.context != null && back.canRequestFocus) {
      back.requestFocus();
    }
  }

  void setQuery(String query) {
    _query = query;
    _applySearch(jump: true);
    notifyListeners();
  }

  void toggleCaseSensitive() {
    _caseSensitive = !_caseSensitive;
    _applySearch(jump: true);
    notifyListeners();
  }

  void toggleRegex() {
    _useRegex = !_useRegex;
    _applySearch(jump: true);
    notifyListeners();
  }

  void nextMatch() {
    if (_mode == JsonStudioMode.tree) {
      if (_treeMatches.isEmpty) return;
      _treeActive = (_treeActive + 1) % _treeMatches.length;
      revealPath(_treeMatches[_treeActive].path);
    } else {
      code.nextMatch();
    }
  }

  void previousMatch() {
    if (_mode == JsonStudioMode.tree) {
      if (_treeMatches.isEmpty) return;
      _treeActive =
          (_treeActive - 1 + _treeMatches.length) % _treeMatches.length;
      revealPath(_treeMatches[_treeActive].path);
    } else {
      code.previousMatch();
    }
  }

  RegExp? buildSearchPattern() {
    if (_query.isEmpty) return null;
    try {
      return RegExp(
        _useRegex ? _query : RegExp.escape(_query),
        caseSensitive: _caseSensitive,
      );
    } on FormatException {
      return null;
    }
  }

  void _applySearch({required bool jump}) {
    if (_query.isEmpty) {
      _treeMatches = const [];
      _treeMatchIds = const {};
      _treeActive = -1;
      _regexInvalid = false;
      code.search(null);
      return;
    }
    final pattern = buildSearchPattern();
    _regexInvalid = pattern == null;
    if (_mode == JsonStudioMode.tree) {
      if (pattern == null) {
        _treeMatches = const [];
        _treeMatchIds = const {};
        _treeActive = -1;
        return;
      }
      _treeMatches = JsonTreeBuilder.search(_value, pattern);
      _treeMatchIds = {for (final m in _treeMatches) m.id};
      _treeActive = _treeMatches.isEmpty ? -1 : 0;
      if (jump && _treeActive == 0) {
        for (final ancestor in _treeMatches[0].path.ancestors) {
          _expanded.add(ancestor.id);
        }
        _selected = _treeMatches[0].path;
        _focusPath = _treeMatches[0].path;
        _focusTick++;
        _invalidateRows();
      }
    } else {
      _treeMatches = const [];
      _treeMatchIds = const {};
      _treeActive = -1;
      code.search(pattern);
    }
  }

  // ------------------------------------------------- folding (text view)

  /// Folds every block of the text view except the outermost one.
  void foldAll() => code.foldAll();

  /// Unfolds every block of the text view.
  void unfoldAll() => code.unfoldAll();

  // ------------------------------------------------------- diagnostics

  /// Switches to the text view and moves the cursor to [diagnostic].
  void goToDiagnostic(JsonDiagnostic diagnostic) {
    setMode(JsonStudioMode.text);
    code.moveTo(diagnostic.line, diagnostic.column);
    // Focus after the editor is built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed) editorFocus.requestFocus();
    });
  }

  JsonDiagnostic? get firstError =>
      _diagnostics.isEmpty ? null : _diagnostics.first;

  // ----------------------------------------------------------- internals

  void _invalidateRows() => _rows = null;

  void _onCodeChanged() {
    if (_selfEdit || _disposed) return;
    final search = (code.matches.length, code.activeMatch);
    final searched = search != _lastSearch;
    _lastSearch = search;
    final edited = code.revision != _lastRevision;
    _lastRevision = code.revision;
    final text = code.text;
    if (!edited || text == _text) {
      // Selection or folding only: just the match counter may need an update.
      if (searched && _mode == JsonStudioMode.text) notifyListeners();
      return;
    }
    _text = text;
    _textRevision++;
    _parseTimer?.cancel();
    _parseTimer = Timer(_parseDelay, () {
      if (_disposed) return;
      _parse(_text);
      _afterParse();
    });
    notifyListeners();
  }

  void _parse(String text) {
    final result = parseJson(text);
    _isEmpty = result.isEmpty;
    _diagnostics = result.diagnostics;
    if (result.isValid) {
      _value = result.value;
      _valueRevision++;
    } else if (result.isEmpty) {
      _value = null;
      _valueRevision++;
    }
  }

  void _afterParse({bool resetTree = false}) {
    _invalidateRows();
    if (resetTree && _value != null) {
      _expanded = JsonTreeBuilder.containerIds(_value, maxDepth: 1);
      _selected = null;
    }
    if (_query.isNotEmpty && _mode == JsonStudioMode.tree) {
      _applySearch(jump: false);
    }
    if (!_disposed) notifyListeners();
  }

  /// Writes [newValue] back into the text and notifies everyone.
  void _commit(Object? newValue, {bool minified = false}) {
    final newText =
        newValue == null
            ? ''
            : encodeJson(newValue, indent: minified ? 0 : indent);
    _replaceCode(newText);
    _parseTimer?.cancel();
    _text = newText;
    _textRevision++;
    _parse(newText);
    if (newValue == null) {
      _value = null;
    }
    _afterParse();
  }

  /// Updates the text view without treating it as typing.
  void _replaceCode(String text, {int? caret}) {
    _selfEdit = true;
    code.text = text;
    if (caret != null) {
      code.selection = TextSelection.collapsed(offset: caret);
    }
    _selfEdit = false;
    _lastRevision = code.revision;
    _lastSearch = (code.matches.length, code.activeMatch);
  }

  @override
  void dispose() {
    _disposed = true;
    _parseTimer?.cancel();
    code.removeListener(_onCodeChanged);
    code.dispose();
    editorFocus.dispose();
    searchFocus.dispose();
    super.dispose();
  }
}
