import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:json_studio/src/core/json_diagnostic.dart';
import 'package:json_studio/src/core/json_parser.dart';

void main() {
  group('valid documents', () {
    test('parses like jsonDecode', () {
      const text = '''
{
  "a": [1, 2.5, -3e2, true, false, null, "x\\n\\u0041"],
  "b": {"c": {}, "d": []},
  "e": 0
}''';
      final result = parseJson(text);
      expect(result.isValid, isTrue);
      expect(result.value, jsonDecode(text));
    });

    test('empty text is not an error', () {
      final result = parseJson('  \n ');
      expect(result.isEmpty, isTrue);
      expect(result.hasErrors, isFalse);
      expect(result.isValid, isFalse);
    });

    test('scalars are valid roots', () {
      expect(parseJson('42').value, 42);
      expect(parseJson('"hi"').value, 'hi');
      expect(parseJson('null').isValid, isTrue);
    });
  });

  group('bracket diagnostics', () {
    test('unclosed brace', () {
      final r = parseJson('{\n  "a": [1, 2\n}');
      final kinds = r.diagnostics.map((d) => d.kind).toList();
      expect(kinds, contains(JsonDiagnosticKind.unclosedBracket));
      final unclosed = r.diagnostics.firstWhere(
        (d) => d.kind == JsonDiagnosticKind.unclosedBracket,
      );
      expect(unclosed.line, 1);
      expect(unclosed.column, 7);
    });

    test('unexpected closing bracket', () {
      final r = parseJson('{"a": 1}}');
      expect(
        r.diagnostics.single.kind,
        JsonDiagnosticKind.unexpectedClosingBracket,
      );
      expect(r.diagnostics.single.offset, 8);
    });

    test('mismatched bracket', () {
      final r = parseJson('{"a": [1, 2}');
      expect(
        r.diagnostics.map((d) => d.kind),
        contains(JsonDiagnosticKind.unclosedBracket),
      );
    });

    test('brackets inside strings are ignored', () {
      expect(parseJson('{"a": "}{]["}').isValid, isTrue);
    });
  });

  group('syntax diagnostics', () {
    JsonDiagnostic first(String text) => parseJson(text).diagnostics.first;

    test('trailing comma', () {
      expect(first('{"a": 1,}').message, contains('Trailing comma'));
      expect(first('[1,]').message, contains('Trailing comma'));
    });

    test('missing comma', () {
      expect(first('{"a": 1 "b": 2}').message, contains("Missing ','"));
      expect(first('[1 2]').message, contains("Missing ','"));
    });

    test('single quotes and comments', () {
      expect(first("{'a': 1}").message, contains('double quotes'));
      expect(first('{"a": 1 // c\n}').message, contains('Comments'));
    });

    test('bad literals and numbers', () {
      expect(first('[undefined]').hasMessage('Unexpected'), isTrue);
      expect(first('[01]').message, contains('Leading zeros'));
      expect(first('[1.]').message, contains('decimal'));
      expect(first('[tru]').message, contains('true'));
    });

    test('unterminated string', () {
      expect(first('{"a": "abc\n}').message, contains('Unterminated'));
    });

    test('reports position', () {
      final d = first('{\n  "a": 1\n  "b": 2\n}');
      expect(d.line, 2);
      expect(d.column, 2);
    });

    test('depth limit does not crash', () {
      final deep = '[' * 2000 + ']' * 2000;
      expect(parseJson(deep).hasErrors, isTrue);
    });
  });
}

extension on JsonDiagnostic {
  bool hasMessage(String part) => message.contains(part);
}
