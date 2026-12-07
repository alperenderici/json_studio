import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:json_studio/json_studio.dart';

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(body: SizedBox(width: 900, height: 600, child: child)),
);

void main() {
  group('controller', () {
    test('parses initial text and exposes value', () {
      final c = JsonStudioController(json: '{"a": [1, 2]}');
      addTearDown(c.dispose);
      expect(c.isValid, isTrue);
      expect(c.value, {
        'a': [1, 2],
      });
      expect(c.rows.first.childCount, 1);
    });

    test('invalid text keeps last valid value and reports errors', () {
      final c = JsonStudioController(json: '{"a": 1}');
      addTearDown(c.dispose);
      c.setText('{"a": 1');
      expect(c.isValid, isFalse);
      expect(c.hasErrors, isTrue);
      expect(c.value, {'a': 1}); // tree keeps showing the last valid value
      expect(c.isTreeStale, isTrue);
      expect(c.canEditTree, isFalse);
    });

    test('tree edits write back to the text', () {
      final c = JsonStudioController(json: '{"a": 1, "b": [true]}');
      addTearDown(c.dispose);
      c.updateValue(JsonPath.root.child('a'), 42);
      expect(c.value, {
        'a': 42,
        'b': [true],
      });
      expect(c.text, contains('"a": 42'));
      c.renameKey(JsonPath.root.child('a'), 'answer');
      expect(c.value, {
        'answer': 42,
        'b': [true],
      });
      c.removeAt(JsonPath.root.child('b').child(0));
      expect(c.value, {'answer': 42, 'b': <dynamic>[]});
      c.addChild(JsonPath.root, 'x', key: 'k');
      expect((c.value as Map)['k'], 'x');
    });

    test('previous values are never mutated (copy on write)', () {
      final c = JsonStudioController(json: '{"a": {"b": 1}}');
      addTearDown(c.dispose);
      final before = c.value as Map;
      c.updateValue(JsonPath.root.child('a').child('b'), 2);
      expect((before['a'] as Map)['b'], 1);
    });

    test('format, minify and sortKeys', () {
      final c = JsonStudioController(json: '{"b":1,"a":{"d":1,"c":2}}');
      addTearDown(c.dispose);
      expect(c.sortKeys(), isTrue);
      expect((c.value as Map).keys.toList(), ['a', 'b']);
      expect(c.minify(), isTrue);
      expect(c.text, '{"a":{"c":2,"d":1},"b":1}');
      expect(c.format(), isTrue);
      expect(c.text, contains('\n  "a": {'));
    });

    test('tree search finds keys and values, ancestors get expanded', () {
      final c = JsonStudioController(
        json: '{"user": {"name": "Alperen", "tags": ["dart", "flutter"]}}',
        initialExpandDepth: 0,
      );
      addTearDown(c.dispose);
      c.openSearch();
      c.setQuery('flut');
      expect(c.matchCount, 1);
      expect(c.activeMatchNumber, 1);
      expect(c.isExpanded(JsonPath.root.child('user').child('tags')), isTrue);
      c.setQuery('name');
      expect(c.matchCount, 1); // key
      c.setQuery('ALPEREN');
      expect(c.matchCount, 1);
      c.toggleCaseSensitive();
      expect(c.matchCount, 0);
    });

    test('regex search and invalid regex', () {
      final c = JsonStudioController(json: '{"a1": "x", "a2": "y", "b": "z"}');
      addTearDown(c.dispose);
      c.toggleRegex();
      c.setQuery(r'^a\d$');
      expect(c.matchCount, 2);
      c.setQuery('(');
      expect(c.regexInvalid, isTrue);
      expect(c.matchCount, 0);
    });

    test('expandAll / collapseAll', () {
      final c = JsonStudioController(json: '{"a": {"b": {"c": [1]}}}');
      addTearDown(c.dispose);
      c.expandAll();
      expect(c.rows.length, 5);
      c.collapseAll();
      expect(c.rows.length, 2);
    });
  });

  group('widget', () {
    testWidgets('renders tree rows and toggles to text view', (tester) async {
      await tester.pumpWidget(
        _host(
          const JsonStudio(
            json: '{"name": "json_studio", "list": [1, 2]}',
            initialExpandDepth: 2,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('name'), findsOneWidget);
      expect(find.textContaining('json_studio'), findsWidgets);

      await tester.tap(find.text('Text'));
      await tester.pumpAndSettle();
      expect(find.text('Valid JSON'), findsOneWidget);
    });

    testWidgets('onChanged fires for valid edits only', (tester) async {
      final c = JsonStudioController(json: '{"a": 1}');
      addTearDown(c.dispose);
      final values = <dynamic>[];
      final errors = <int>[];
      await tester.pumpWidget(
        _host(
          JsonStudio(
            controller: c,
            onChanged: values.add,
            onErrorsChanged: (e) => errors.add(e.length),
          ),
        ),
      );
      c.updateValue(JsonPath.root.child('a'), 2);
      await tester.pump();
      expect(values.last, {'a': 2});

      c.setText('{"a": ');
      await tester.pump();
      expect(errors.last, greaterThan(0));
      expect(values.length, 1); // invalid text did not call onChanged

      c.setText('{"a": 3}');
      await tester.pump();
      expect(errors.last, 0);
      expect(values.last, {'a': 3});
    });

    testWidgets('shows the stale banner for invalid documents in tree mode', (
      tester,
    ) async {
      final c = JsonStudioController(json: '{"a": 1}');
      addTearDown(c.dispose);
      await tester.pumpWidget(_host(JsonStudio(controller: c)));
      c.setText('{"a": 1,}');
      await tester.pump();
      expect(find.textContaining('Trailing comma'), findsWidgets);
      expect(find.text('Show in text'), findsOneWidget);
    });

    testWidgets('empty document offers to start one', (tester) async {
      await tester.pumpWidget(_host(const JsonStudio(json: '')));
      await tester.pump();
      expect(find.text('Empty document'), findsWidgets);
      await tester.tap(find.text('Start with { }'));
      await tester.pump();
      expect(find.text('root'), findsOneWidget);
    });

    testWidgets('search bar shows counts', (tester) async {
      final c = JsonStudioController(json: '{"a": "foo", "b": "foo bar"}');
      addTearDown(c.dispose);
      await tester.pumpWidget(_host(JsonStudio(controller: c)));
      c.openSearch();
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, 'foo');
      await tester.pump();
      expect(find.text('1/2'), findsOneWidget);
    });

    testWidgets('turkish labels', (tester) async {
      await tester.pumpWidget(
        _host(
          const JsonStudio(
            json: '{"a": 1}',
            labels: JsonStudioLabels.turkish(),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Ağaç'), findsOneWidget);
      expect(find.text('Metin'), findsOneWidget);
    });
  });

  group('text view', () {
    testWidgets('foldAll / unfoldAll collapse blocks in the editor', (
      tester,
    ) async {
      final c = JsonStudioController(
        json: '{\n  "a": {\n    "x": 1\n  },\n  "b": [\n    1,\n    2\n  ]\n}',
        mode: JsonStudioMode.text,
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(_host(JsonStudio(controller: c)));
      c.foldAll();
      await tester.pump();
      List<int> folded() => [
        for (var i = 0; i < c.code.lineCount; i++)
          if (c.code.isFolded(i)) i,
      ];
      expect(folded(), [1, 4]); // "a" and "b", root stays open
      expect(c.text, contains('"x": 1')); // folding never changes the text

      c.unfoldAll();
      await tester.pump();
      expect(folded(), isEmpty);
    });

    testWidgets('goToDiagnostic switches to text and moves the cursor', (
      tester,
    ) async {
      final c = JsonStudioController(json: '{\n  "a": 1,\n  "b": [1, 2\n}');
      addTearDown(c.dispose);
      await tester.pumpWidget(_host(JsonStudio(controller: c)));
      final error = c.diagnostics.firstWhere(
        (d) => d.kind == JsonDiagnosticKind.unclosedBracket,
      );
      c.goToDiagnostic(error);
      await tester.pump();
      await tester.pump();
      expect(c.mode, JsonStudioMode.text);
      final caret = c.code.selection.extentOffset;
      expect(c.code.lineOf(caret), error.line);
      expect(caret - c.code.lineStart(error.line), error.column);
      expect(c.editorFocus.hasFocus, isTrue);
    });

    testWidgets('text search reports matches through the shared controller', (
      tester,
    ) async {
      final c = JsonStudioController(
        json: '{"a": "foo", "b": "foo", "c": "bar"}',
        mode: JsonStudioMode.text,
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(_host(JsonStudio(controller: c)));
      c.openSearch();
      c.setQuery('foo');
      await tester.pump();
      expect(c.matchCount, 2);
      expect(c.activeMatchNumber, 1);
      c.nextMatch();
      await tester.pump();
      expect(c.activeMatchNumber, 2);
      expect(c.code.selectedText, 'foo');
      c.setQuery('zzz');
      await tester.pump();
      expect(c.matchCount, 0);
    });
  });

  group('tree inline editor', () {
    testWidgets(
      'fills the row on touch and desktop, with centered text',
      (tester) async {
        final c = JsonStudioController(json: '{"name": "x"}');
        addTearDown(c.dispose);
        await tester.pumpWidget(_host(JsonStudio(controller: c)));
        await tester.pumpAndSettle();

        final value = find.text('"x"', findRichText: true);
        await tester.tap(value);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(value);
        await tester.pumpAndSettle();

        final field = tester.getRect(find.byType(TextField));
        final text = tester.getRect(find.byType(EditableText));
        expect(field.height, 32);
        expect(text.center.dy, moreOrLessEquals(field.center.dy, epsilon: 1));
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.macOS,
      }),
    );
  });

  group('shortcuts', () {
    testWidgets(
      'Ctrl+F opens search and Escape closes it, even in the editor',
      (tester) async {
        final c = JsonStudioController(
          json: '{"a": 1}',
          mode: JsonStudioMode.text,
        );
        addTearDown(c.dispose);
        await tester.pumpWidget(_host(JsonStudio(controller: c)));
        await tester.pump();
        c.editorFocus.requestFocus();
        await tester.pump();
        expect(c.editorFocus.hasFocus, isTrue);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(c.searchVisible, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(c.searchVisible, isFalse);
      },
    );
  });
}
