import 'package:flutter/material.dart';

import '../editor/json_code_editor.dart';
import 'json_studio_scope.dart';

/// Code editor view: line numbers, folding, syntax highlighting, error marks.
class JsonTextView extends StatelessWidget {
  const JsonTextView({
    super.key,
    this.wordWrap = false,
    this.showLineNumbers = true,
  });

  final bool wordWrap;
  final bool showLineNumbers;

  @override
  Widget build(BuildContext context) {
    final scope = JsonStudioScope.of(context);
    final c = scope.controller;
    return ListenableBuilder(
      listenable: c,
      builder:
          (context, _) => JsonCodeEditor(
            controller: c.code,
            focusNode: c.editorFocus,
            theme: scope.theme,
            errors: c.diagnostics,
            readOnly: scope.readOnly,
            wordWrap: wordWrap,
            showLineNumbers: showLineNumbers,
          ),
    );
  }
}
