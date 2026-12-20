import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/json_diagnostic.dart';
import 'json_studio_controller.dart';
import 'json_studio_labels.dart';
import 'theme/json_studio_theme.dart';
import 'widgets/json_studio_scope.dart';
import 'widgets/search_bar.dart';
import 'widgets/status_bar.dart';
import 'widgets/text_view.dart';
import 'widgets/toolbar.dart';
import 'widgets/tree_view.dart';

/// A modern JSON editor with a **tree** view and a **text** (code) view.
///
/// * Tree: collapse/expand, inline edit, add/remove/duplicate/reorder, search.
/// * Text: syntax highlighting, line numbers, code folding, search and
///   precise error marks (unclosed / mismatched brackets, syntax errors).
///
/// ```dart
/// JsonStudio(
///   json: '{"name": "Alperen", "tags": ["flutter", "dart"]}',
///   onChanged: (value) => debugPrint('$value'),
/// )
/// ```
///
/// The widget fills the space it is given, so wrap it in a `SizedBox` /
/// `Expanded`.
class JsonStudio extends StatefulWidget {
  const JsonStudio({
    super.key,
    this.json,
    this.controller,
    this.onChanged,
    this.onTextChanged,
    this.onErrorsChanged,
    this.mode = JsonStudioMode.tree,
    this.readOnly = false,
    this.theme,
    this.themeColor,
    this.labels = const JsonStudioLabels(),
    this.showToolbar = true,
    this.showStatusBar = true,
    this.enableMoreOptions = true,
    this.showLineNumbers = true,
    this.wordWrap = false,
    this.indent = 2,
    this.initialExpandDepth = 1,
    this.toolbarActions = const [],
    this.borderRadius,
  }) : assert(
         controller == null || json == null,
         'Provide either controller or json, not both.',
       );

  /// Initial document. A `String` is treated as JSON **text**; any other
  /// value (`Map`, `List`, ...) is encoded. Ignored when [controller] is set.
  final Object? json;

  /// Optional controller to drive the editor from outside.
  final JsonStudioController? controller;

  /// Called with the decoded value (`Map`, `List`, ...) whenever the document
  /// changes **and is valid**.
  final ValueChanged<dynamic>? onChanged;

  /// Called with the raw text on every change, valid or not.
  final ValueChanged<String>? onTextChanged;

  /// Called when the set of errors changes (empty list = document is valid).
  final ValueChanged<List<JsonDiagnostic>>? onErrorsChanged;

  /// View shown first. Ignored when [controller] is set.
  final JsonStudioMode mode;

  /// Disables every kind of editing.
  final bool readOnly;

  /// Full visual control. Defaults to a light/dark theme derived from the
  /// ambient [ThemeData].
  final JsonStudioTheme? theme;

  /// Shortcut to change only the accent color of the derived theme.
  final Color? themeColor;

  /// Texts of the UI, e.g. `JsonStudioLabels.turkish()`.
  final JsonStudioLabels labels;

  final bool showToolbar;
  final bool showStatusBar;

  /// Shows *Format*, *Minify* and *Sort keys* in the overflow menu.
  final bool enableMoreOptions;

  /// Line numbers, error dots and fold markers in the text view.
  final bool showLineNumbers;

  /// Wrap long lines in the text view.
  final bool wordWrap;

  /// Indentation used when formatting. Ignored when [controller] is set.
  final int indent;

  /// Levels opened initially in the tree. Ignored when [controller] is set.
  final int initialExpandDepth;

  /// Extra widgets appended to the toolbar.
  final List<Widget> toolbarActions;

  /// Corner radius; defaults to [JsonStudioTheme.radius].
  final BorderRadius? borderRadius;

  @override
  State<JsonStudio> createState() => _JsonStudioState();
}

class _JsonStudioState extends State<JsonStudio> {
  late JsonStudioController _controller;
  late bool _ownsController;
  int _valueRevision = 0;
  int _textRevision = 0;
  List<JsonDiagnostic> _errors = const [];
  final FocusNode _focus = FocusNode(debugLabel: 'JsonStudio');

  static final bool _apple =
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  void _bind() {
    final external = widget.controller;
    _ownsController = external == null;
    _controller =
        external ??
        JsonStudioController(
          json: widget.json,
          mode: widget.mode,
          indent: widget.indent,
          initialExpandDepth: widget.initialExpandDepth,
        );
    _valueRevision = _controller.valueRevision;
    _textRevision = _controller.textRevision;
    _errors = _controller.diagnostics;
    _controller.addListener(_onController);
  }

  void _unbind() {
    _controller.removeListener(_onController);
    if (_ownsController) _controller.dispose();
  }

  @override
  void didUpdateWidget(covariant JsonStudio oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _unbind();
      _bind();
    }
  }

  @override
  void dispose() {
    _unbind();
    _focus.dispose();
    super.dispose();
  }

  void _onController() {
    final c = _controller;
    if (c.textRevision != _textRevision) {
      _textRevision = c.textRevision;
      widget.onTextChanged?.call(c.text);
    }
    if (c.valueRevision != _valueRevision) {
      _valueRevision = c.valueRevision;
      if (c.isValid) widget.onChanged?.call(c.value);
    }
    if (!identical(c.diagnostics, _errors)) {
      final changed =
          c.diagnostics.length != _errors.length ||
          (c.diagnostics.isNotEmpty &&
              (c.diagnostics.first.offset != _errors.first.offset ||
                  c.diagnostics.first.message != _errors.first.message));
      _errors = c.diagnostics;
      if (changed) widget.onErrorsChanged?.call(_errors);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme =
        widget.theme ?? JsonStudioTheme.of(context, accent: widget.themeColor);
    final c = _controller;
    final radius = widget.borderRadius ?? BorderRadius.circular(theme.radius);

    return JsonStudioScope(
      controller: c,
      theme: theme,
      labels: widget.labels,
      readOnly: widget.readOnly,
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          SingleActivator(
                LogicalKeyboardKey.keyF,
                meta: _apple,
                control: !_apple,
              ):
              c.openSearch,
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (c.searchVisible) c.closeSearch();
          },
          const SingleActivator(LogicalKeyboardKey.f3): c.nextMatch,
          const SingleActivator(LogicalKeyboardKey.f3, shift: true):
              c.previousMatch,
        },
        child: Focus(
          focusNode: _focus,
          skipTraversal: true,
          child: Listener(
            // The tree has no focus of its own: take it on click so that the
            // shortcuts above also work there.
            onPointerDown: (_) {
              if (c.mode == JsonStudioMode.tree && !_focus.hasFocus) {
                _focus.requestFocus();
              }
            },
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: theme.background,
                borderRadius: radius,
                border: Border.all(color: theme.border),
              ),
              child: ClipRRect(
                borderRadius: radius,
                child: ListenableBuilder(
                  listenable: c,
                  builder: (context, _) {
                    return Column(
                      children: [
                        if (widget.showToolbar)
                          JsonToolbar(
                            enableMoreOptions: widget.enableMoreOptions,
                            actions: widget.toolbarActions,
                          ),
                        AnimatedSize(
                          duration: const Duration(milliseconds: 140),
                          curve: Curves.easeOut,
                          alignment: Alignment.topCenter,
                          child:
                              c.searchVisible
                                  ? const JsonSearchBar()
                                  : const SizedBox(width: double.infinity),
                        ),
                        Expanded(
                          child:
                              c.mode == JsonStudioMode.tree
                                  ? const JsonTreeView()
                                  : JsonTextView(
                                    wordWrap: widget.wordWrap,
                                    showLineNumbers: widget.showLineNumbers,
                                  ),
                        ),
                        if (widget.showStatusBar) const JsonStatusBar(),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
