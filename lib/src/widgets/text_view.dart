import 'package:flutter/material.dart';
import 'package:re_editor/re_editor.dart';
import 'package:re_highlight/languages/json.dart';

import '../json_studio_controller.dart';
import '../theme/json_studio_theme.dart';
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

  CodeHighlightTheme _highlightTheme(JsonStudioTheme t) {
    return CodeHighlightTheme(
      languages: {'json': CodeHighlightThemeMode(mode: langJson)},
      theme: {
        'attr': TextStyle(color: t.keyColor, fontWeight: FontWeight.w600),
        'string': TextStyle(color: t.stringColor),
        'number': TextStyle(color: t.numberColor),
        'literal': TextStyle(
          color: t.booleanColor,
          fontWeight: FontWeight.w600,
        ),
        'punctuation': TextStyle(color: t.bracketColor),
        'comment': TextStyle(color: t.mutedText, fontStyle: FontStyle.italic),
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = JsonStudioScope.of(context);
    final c = scope.controller;
    final t = scope.theme;
    final numberStyle = t.monoStyle.copyWith(
      color: t.mutedText.withValues(alpha: 0.7),
    );

    return CodeEditor(
      controller: c.code,
      findController: c.find,
      focusNode: c.editorFocus,
      readOnly: scope.readOnly,
      wordWrap: wordWrap,
      autofocus: false,
      autocompleteSymbols: true,
      padding: const EdgeInsets.fromLTRB(8, 10, 12, 10),
      style: CodeEditorStyle(
        fontSize: t.fontSize,
        fontFamily: t.fontFamily,
        fontFamilyFallback: t.fontFamilyFallback,
        fontHeight: 1.6,
        textColor: t.text,
        backgroundColor: Colors.transparent,
        selectionColor: t.accent.withValues(alpha: 0.28),
        highlightColor: t.matchColor,
        cursorColor: t.accent,
        cursorLineColor: t.accent.withValues(alpha: 0.06),
        chunkIndicatorColor: t.mutedText,
        codeTheme: _highlightTheme(t),
      ),
      leadingDivider:
          showLineNumbers
              ? Container(width: 1, color: t.border.withValues(alpha: 0.6))
              : null,
      indicatorBuilder:
          showLineNumbers
              ? (context, editing, chunks, notifier) {
                c.attachChunkController(chunks);
                return Row(
                  children: [
                    _ErrorGutter(
                      studio: c,
                      editing: editing,
                      notifier: notifier,
                      color: t.errorColor,
                    ),
                    DefaultCodeLineNumber(
                      controller: editing,
                      notifier: notifier,
                      minNumberCount: 2,
                      textStyle: numberStyle,
                      focusedTextStyle: numberStyle.copyWith(color: t.text),
                    ),
                    DefaultCodeChunkIndicator(
                      width: 22,
                      controller: chunks,
                      notifier: notifier,
                      painter: _ChevronChunkPainter(color: t.mutedText),
                    ),
                  ],
                );
              }
              : (context, editing, chunks, notifier) {
                c.attachChunkController(chunks);
                return const SizedBox.shrink();
              },
    );
  }
}

/// Small red dot next to every line that contains a problem.
class _ErrorGutter extends StatelessWidget {
  const _ErrorGutter({
    required this.studio,
    required this.editing,
    required this.notifier,
    required this.color,
  });

  final JsonStudioController studio;
  final CodeLineEditingController editing;
  final CodeIndicatorValueNotifier notifier;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 14,
      height: double.infinity,
      child: CustomPaint(
        painter: _ErrorDotsPainter(
          studio: studio,
          editing: editing,
          notifier: notifier,
          color: color,
        ),
      ),
    );
  }
}

/// Repaints (not rebuilds) whenever the editor scrolls or the errors change,
/// because the editor updates [notifier] during layout.
class _ErrorDotsPainter extends CustomPainter {
  _ErrorDotsPainter({
    required this.studio,
    required this.editing,
    required this.notifier,
    required this.color,
  }) : super(repaint: Listenable.merge([notifier, studio]));

  final JsonStudioController studio;
  final CodeLineEditingController editing;
  final CodeIndicatorValueNotifier notifier;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final v = notifier.value;
    if (v == null || !studio.hasErrors) return;
    final paint = Paint()..color = color;
    for (final paragraph in v.paragraphs) {
      final first = editing.index2lineIndex(paragraph.index);
      final count = editing.codeLines[paragraph.index].lineCount;
      var hasError = false;
      for (var line = first; line < first + count; line++) {
        if (studio.lineHasError(line)) {
          hasError = true;
          break;
        }
      }
      if (!hasError) continue;
      canvas.drawCircle(
        Offset(
          size.width / 2 + 1,
          paragraph.offset.dy + paragraph.preferredLineHeight / 2,
        ),
        3.2,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_ErrorDotsPainter old) => true;
}

/// Fold markers drawn as chevrons: ▾ expanded, ▸ folded.
class _ChevronChunkPainter implements CodeChunkIndicatorPainter {
  _ChevronChunkPainter({required this.color});
  final Color color;

  Paint get _paint =>
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

  @override
  void paintCollapseIndicator(Canvas canvas, Size container) {
    final c = Offset(container.width / 2, container.height / 2);
    final path =
        Path()
          ..moveTo(c.dx - 3.5, c.dy - 1.6)
          ..lineTo(c.dx, c.dy + 2)
          ..lineTo(c.dx + 3.5, c.dy - 1.6);
    canvas.drawPath(path, _paint);
  }

  @override
  void paintExpandIndicator(Canvas canvas, Size container) {
    final c = Offset(container.width / 2, container.height / 2);
    final path =
        Path()
          ..moveTo(c.dx - 1.6, c.dy - 3.5)
          ..lineTo(c.dx + 2, c.dy)
          ..lineTo(c.dx - 1.6, c.dy + 3.5);
    canvas.drawPath(path, _paint);
  }
}
