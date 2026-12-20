import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:json_studio/json_studio.dart';
import 'package:json_studio/src/editor/render_json_code.dart';

TextSelection _caret(int offset) => TextSelection.collapsed(offset: offset);

/// A controller whose caret sits where `|` is in [source].
JsonCodeController _at(String source) {
  final c = JsonCodeController(text: source.replaceFirst('|', ''));
  c.selection = _caret(source.indexOf('|'));
  addTearDown(c.dispose);
  return c;
}

String _show(JsonCodeController c) => c.text.replaceRange(
  c.selection.extentOffset,
  c.selection.extentOffset,
  '|',
);

Future<JsonStudioController> _pump(
  WidgetTester tester,
  String text, {
  bool readOnly = false,
  bool wordWrap = false,
  bool focus = true,
}) async {
  final studio = JsonStudioController(text: text, mode: JsonStudioMode.text);
  addTearDown(studio.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 600,
          height: 400,
          child: JsonStudio(
            controller: studio,
            readOnly: readOnly,
            wordWrap: wordWrap,
          ),
        ),
      ),
    ),
  );
  if (focus) {
    studio.editorFocus.requestFocus();
    await tester.pump();
    await tester.pump();
  }
  return studio;
}

RenderJsonCode _render(WidgetTester tester) =>
    tester.renderObject<RenderJsonCode>(find.byType(JsonCodeViewport));

/// Global position in the middle of the character at [offset].
Offset _point(WidgetTester tester, int offset) {
  final render = _render(tester);
  return render.localToGlobal(
    render.caretRect(offset).center + const Offset(1, 0),
  );
}

/// What the platform would send after the user typed [text] at the caret.
Future<void> _imeType(WidgetTester tester, String text) async {
  final state = tester.testTextInput.editingState!;
  final value = TextEditingValue.fromJSON(state);
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: value.text.replaceRange(
        value.selection.start,
        value.selection.end,
        text,
      ),
      selection: _caret(value.selection.start + text.length),
    ),
  );
  await tester.pump();
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool control = false,
  bool shift = false,
}) async {
  if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

void main() {
  group('typing', () {
    test('auto-closes brackets and quotes and steps over closers', () {
      final c = _at('|');
      c.type('{');
      expect(_show(c), '{|}');
      c.type('"');
      expect(_show(c), '{"|"}');
      c.type('[');
      expect(_show(c), '{"[|"}', reason: 'no pairing inside a string');
      c.type('"');
      expect(_show(c), '{"["|}');
      c.type('}');
      expect(_show(c), '{"["}|');
    });

    test('wraps the selection', () {
      final c = _at('|abc');
      c.selection = const TextSelection(baseOffset: 0, extentOffset: 3);
      c.type('"');
      expect(c.text, '"abc"');
      expect(c.selectedText, 'abc');
    });

    test('new lines keep and deepen the indentation', () {
      final c = _at('{|}');
      c.newLine();
      expect(_show(c), '{\n  |\n}');
      c.type('"');
      c.selection = _caret(c.selection.extentOffset + 1);
      c.newLine();
      expect(_show(c), '{\n  ""\n  |\n}');
      c.type('}');
      expect(_show(c), '{\n  ""\n}|\n}');
    });

    test('backspace removes an empty pair', () {
      final c = _at('[|]');
      c.delete(0);
      expect(c.text, '');
    });

    test('indent and outdent a block', () {
      final c = _at('|a\nb');
      c.selection = const TextSelection(baseOffset: 0, extentOffset: 3);
      c.indentSelection();
      expect(c.text, '  a\n  b');
      c.indentSelection(outdent: true);
      expect(c.text, 'a\nb');
    });

    test('undo groups words, redo restores', () {
      final c = _at('|');
      for (final char in 'abc def'.split('')) {
        c.type(char);
      }
      c.undo();
      expect(c.text, 'abc');
      c.undo();
      expect(c.text, '');
      c.redo();
      c.redo();
      expect(_show(c), 'abc def|');
      c.delete(6);
      c.delete(5);
      c.undo();
      expect(c.text, 'abc def');
    });

    test('normalizes line breaks', () {
      final c = _at('|');
      c.text = 'a\r\nb\rc';
      expect(c.text, 'a\nb\nc');
      expect(c.lineCount, 3);
    });

    test('moves by grapheme and by word', () {
      final c = _at('|a👨‍👩‍👧b  foo_1, x');
      final after = c.characterBoundary(1, forward: true);
      expect(c.text.substring(after, after + 1), 'b');
      expect(c.characterBoundary(after, forward: false), 1);
      expect(c.wordBoundary(after + 1, forward: true), after + 8);
      expect(c.wordBoundary(after + 8, forward: false), after + 3);
    });
  });

  group('folding', () {
    const doc = '{\n  "a": {\n    "b": 1\n  },\n  "c": 2\n}';

    test('follows edits and opens when the caret enters', () {
      final c = _at('|$doc');
      c.fold(1);
      c.replace(0, 0, '\n\n');
      expect(c.isFolded(3), isTrue);
      c.undo();
      expect(c.isFolded(1), isTrue);
      c.selection = _caret(c.lineStart(2));
      expect(c.isFolded(1), isFalse);
    });

    test('copying a folded line copies the whole block', () {
      final c = _at('|$doc');
      c.fold(1);
      // Dragging over the folded row ends where the block closes.
      c.selection = TextSelection(
        baseOffset: c.lineStart(1),
        extentOffset: c.lineStart(3),
      );
      expect(c.copyableText, '  "a": {\n    "b": 1\n  },');
      // A partial selection of the folded line stays as it is.
      c.selection = TextSelection(
        baseOffset: c.lineStart(1),
        extentOffset: c.lineStart(1) + 5,
      );
      expect(c.copyableText, '  "a"');
    });

    test('moves a hidden caret out and skips hidden lines', () {
      final c = _at('{\n  "a": {\n    "b|": 1\n  },\n  "c": 2\n}');
      c.fold(1);
      expect(c.selection.extentOffset, c.lineEnd(1));
      expect(c.skipFolded(c.lineEnd(1) + 1, forward: true), c.lineStart(3));
      expect(c.isFolded(1), isTrue);
    });

    test('search unfolds the block holding the match', () {
      final c = _at('|$doc');
      c.fold(1);
      c.search(RegExp('"b"'));
      expect(c.isFolded(1), isFalse);
      expect(c.selectedText, '"b"');
    });

    test('pairs the brackets around the caret', () {
      final c = _at('{"a": "]", "b": [1]|}');
      expect(c.matchingBrackets, (c.text.length - 1, 0));
    });
  });

  group('input method', () {
    testWidgets('typing, auto-close and composing', (tester) async {
      final studio = await _pump(tester, '');
      final c = studio.code;
      await _imeType(tester, '{');
      expect(_show(c), '{|}');
      expect(tester.testTextInput.editingState!['text'], '{}');
      await _imeType(tester, '\n');
      expect(_show(c), '{\n  |\n}');

      // A composition replaces its own range until it is committed.
      final value = TextEditingValue.fromJSON(
        tester.testTextInput.editingState!,
      );
      final at = value.selection.start;
      for (final word in ['n', 'ni', '你']) {
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text: value.text.replaceRange(at, at, word),
            selection: _caret(at + word.length),
            composing: TextRange(start: at, end: at + word.length),
          ),
        );
        await tester.pump();
      }
      expect(c.text, '{\n  你\n}');
      expect(c.composing.isValid, isTrue);
      await tester.pump(const Duration(seconds: 1));
      expect(studio.text, c.text);
    });

    testWidgets('soft keyboard deletes across lines', (tester) async {
      final studio = await _pump(tester, '1\n2\n3\n4');
      studio.code.selection = _caret(4);
      await tester.pump();
      final value = TextEditingValue.fromJSON(
        tester.testTextInput.editingState!,
      );
      final at = value.selection.start;
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: value.text.replaceRange(at - 1, at, ''),
          selection: _caret(at - 1),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(studio.text, '1\n23\n4');
    });

    testWidgets('only a window of a large document is sent', (tester) async {
      final studio = await _pump(tester, List.filled(5000, '1,').join('\n'));
      studio.code.selection = _caret(studio.code.lineStart(2500));
      await tester.pump();
      expect(tester.testTextInput.editingState!['text'], '1,\n1,\n1,');
    });

    testWidgets('read only opens no input and ignores edits', (tester) async {
      final studio = await _pump(tester, '[1]', readOnly: true);
      expect(tester.testTextInput.hasAnyClients, isFalse);
      await _press(tester, LogicalKeyboardKey.delete);
      await _press(tester, LogicalKeyboardKey.enter);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(studio.text, '[1]');
      expect(studio.code.selection.extentOffset, 1);
    });
  });

  group('keyboard', () {
    testWidgets('moves, selects, deletes and undoes', (tester) async {
      final studio = await _pump(tester, '{\n  "a": 1\n}');
      final c = studio.code;
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.end);
      expect(c.selection.extentOffset, c.lineEnd(1));
      await _press(tester, LogicalKeyboardKey.home, shift: true);
      expect(c.selectedText, '"a": 1');
      await _press(tester, LogicalKeyboardKey.backspace);
      expect(c.text, '{\n  \n}');
      await _press(tester, LogicalKeyboardKey.keyZ, control: true);
      expect(c.text, '{\n  "a": 1\n}');
      await _press(tester, LogicalKeyboardKey.keyY, control: true);
      expect(c.text, '{\n  \n}');
      await _press(tester, LogicalKeyboardKey.keyA, control: true);
      expect(c.selectedText, c.text);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('copy, cut and paste', (tester) async {
      String? clipboard;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String;
          }
          if (call.method == 'Clipboard.getData') {
            return {'text': clipboard};
          }
          return null;
        },
      );
      final studio = await _pump(tester, '[1]');
      final c = studio.code;
      c.selection = const TextSelection(baseOffset: 1, extentOffset: 2);
      await _press(tester, LogicalKeyboardKey.keyX, control: true);
      expect(c.text, '[]');
      await _press(tester, LogicalKeyboardKey.keyV, control: true);
      await _press(tester, LogicalKeyboardKey.keyV, control: true);
      expect(c.text, '[11]');
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('page down scrolls the caret into view', (tester) async {
      final studio = await _pump(tester, List.filled(200, '1').join('\n'));
      await _press(tester, LogicalKeyboardKey.pageDown);
      await _press(tester, LogicalKeyboardKey.pageDown);
      await tester.pump();
      final render = _render(tester);
      final rect = render.caretRect(studio.code.selection.extentOffset);
      expect(studio.code.lineOf(studio.code.selection.extentOffset), isNot(0));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(render.size.height));
    });
  });

  group('pointer', () {
    const doc = '{\n  "name": "studio",\n  "list": [\n    1\n  ]\n}';

    testWidgets('click, drag, double and triple click', (tester) async {
      final studio = await _pump(tester, doc, focus: false);
      final c = studio.code;
      final start = doc.indexOf('studio');
      final gesture = await tester.startGesture(
        _point(tester, start),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveTo(_point(tester, start + 6));
      await gesture.up();
      await tester.pump(const Duration(seconds: 1));
      expect(c.selectedText, 'studio');
      expect(studio.editorFocus.hasFocus, isTrue);

      final word = _point(tester, doc.indexOf('name') + 1);
      for (final expected in ['', 'name', '  "name": "studio",\n']) {
        await tester.tapAt(word, kind: PointerDeviceKind.mouse);
        await tester.pump(const Duration(milliseconds: 20));
        expect(c.selectedText, expected);
      }
    });

    testWidgets('gutter chevron and marker fold and unfold', (tester) async {
      final studio = await _pump(tester, doc);
      final c = studio.code;
      final render = _render(tester);
      final row = render.caretRect(c.lineStart(2)).center.dy;
      await tester.tapAt(
        render.localToGlobal(Offset(render.gutterWidth - 11, row)),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(c.isFolded(2), isTrue);
      final end = render.caretRect(c.lineEnd(2));
      await tester.tapAt(
        render.localToGlobal(end.center + const Offset(14, 0)),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(c.isFolded(2), isFalse);
    });

    testWidgets('right click opens the context menu', (tester) async {
      await _pump(tester, doc);
      await tester.tapAt(
        _point(tester, 3),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pump();
      expect(find.text('Select all'), findsOneWidget);
      await tester.tap(find.text('Select all'));
      await tester.pump();
      expect(find.text('Select all'), findsNothing);
    });

    testWidgets('long press selects a word and offers handles', (tester) async {
      final studio = await _pump(tester, doc, focus: false);
      await tester.longPressAt(_point(tester, doc.indexOf('studio') + 2));
      await tester.pump(const Duration(milliseconds: 300));
      expect(studio.code.selectedText, 'studio');
      expect(find.text('Copy'), findsOneWidget);
      expect(
        find.byKey(const ValueKey(TextSelectionHandleType.right)),
        findsOneWidget,
      );
      // Dragging the end handle extends the selection.
      await tester.drag(
        find.byKey(const ValueKey(TextSelectionHandleType.right)),
        const Offset(40, 0),
        touchSlopX: 0,
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(studio.code.selectedText.length, greaterThan(6));
      expect(studio.code.selectedText, startsWith('studio'));
    });

    testWidgets('a touch drag scrolls instead of selecting', (tester) async {
      final studio = await _pump(tester, List.filled(200, '1').join('\n'));
      final before = _render(tester).caretRect(0).top;
      await tester.drag(find.byType(JsonCodeViewport), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(_render(tester).caretRect(0).top, lessThan(before - 100));
      expect(studio.code.selection.isCollapsed, isTrue);
    });
  });

  group('layout', () {
    testWidgets('wraps long lines', (tester) async {
      final text = '["${'word ' * 100}"]';
      final studio = await _pump(tester, text, wordWrap: true);
      final render = _render(tester);
      final last = render.caretRect(text.length);
      expect(last.top, greaterThan(render.rowHeight * 3));
      expect(last.right, lessThanOrEqualTo(render.size.width));
      expect(render.rowOf(0).wraps, isTrue);
      await _press(tester, LogicalKeyboardKey.end);
      final end = studio.code.selection.extentOffset;
      expect(render.rowOf(end), same(render.rowOf(0)));
    });

    testWidgets('large and minified documents stay cheap', (tester) async {
      final minified = '[${List.filled(100000, '"abc"').join(',')}]';
      final studio = await _pump(tester, minified);
      expect(_render(tester).rowOf(0).end, lessThanOrEqualTo(2000));
      final lines = List.filled(20000, '  {"id": 1, "ok": true},').join('\n');
      final watch = Stopwatch()..start();
      studio.setText('[\n$lines\n  0\n]');
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        studio.code.type('1');
        await tester.pump();
      }
      debugPrint('20k lines, load + 10 keystrokes: ${watch.elapsed}');
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('paints errors, tabs, emoji, folds and search', (tester) async {
      final studio = await _pump(
        tester,
        '{\n\t"a": "😀",\n  "b": [\n    1,,\n  ]\n',
      );
      studio.code.fold(2);
      studio.openSearch();
      studio.setQuery('a');
      await tester.pump();
      studio.setText('');
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('goToDiagnostic scrolls a distant error into view', (
      tester,
    ) async {
      final studio = JsonStudioController(
        text: '[\n${'1,\n' * 300}2,,\n${'3,\n' * 100}4]',
      );
      addTearDown(studio.dispose);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: JsonStudio(controller: studio))),
      );
      studio.goToDiagnostic(studio.diagnostics.first);
      await tester.pumpAndSettle();
      final render = _render(tester);
      final rect = render.caretRect(studio.code.selection.extentOffset);
      expect(rect.top, greaterThan(0));
      expect(rect.bottom, lessThan(render.size.height));
    });

    testWidgets('dragging a handle downwards selects, not scrolls', (
      tester,
    ) async {
      final studio = await _pump(
        tester,
        List.filled(200, 'word').join('\n'),
        focus: false,
      );
      await tester.longPressAt(_point(tester, 1));
      await tester.pump(const Duration(milliseconds: 300));
      final top = _render(tester).caretRect(0).top;
      await tester.drag(
        find.byKey(const ValueKey(TextSelectionHandleType.right)),
        const Offset(0, 90),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(_render(tester).caretRect(0).top, top);
      expect(studio.code.lineOf(studio.code.selection.end), greaterThan(2));
    });

    testWidgets('leaving the text view releases the editor', (tester) async {
      final studio = await _pump(tester, '[1]');
      studio.setMode(JsonStudioMode.tree);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.hasAnyClients, isFalse);
    });
  });
}
