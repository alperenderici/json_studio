import 'json_diagnostic.dart';

/// The outcome of [parseJson].
class JsonParseResult {
  const JsonParseResult({
    required this.value,
    required this.isEmpty,
    required this.diagnostics,
  });

  /// The decoded document. Only meaningful when [isValid] is true.
  final Object? value;

  /// The text contained nothing but whitespace.
  final bool isEmpty;

  /// All problems found. Empty when the text is valid JSON (or empty).
  final List<JsonDiagnostic> diagnostics;

  /// The text parsed without any error and contains a value.
  bool get isValid => diagnostics.isEmpty && !isEmpty;

  bool get hasErrors => diagnostics.isNotEmpty;
}

class _SyntaxError implements Exception {
  _SyntaxError(this.offset, this.message, [this.length = 1]);
  final int offset;
  final String message;
  final int length;
}

const int _maxDepth = 512;

/// Parses [text] as strict JSON and reports *every* bracket problem plus the
/// first syntax error with an exact position.
///
/// Unlike `jsonDecode`, the error offsets are reliable on every platform
/// (dart2js does not expose them).
JsonParseResult parseJson(String text) {
  if (text.trim().isEmpty) {
    return const JsonParseResult(value: null, isEmpty: true, diagnostics: []);
  }
  final index = JsonTextIndex(text);
  final diagnostics = <JsonDiagnostic>[..._scanBrackets(text, index)];

  Object? value;
  try {
    value = _StrictParser(text).parse();
  } on _SyntaxError catch (e) {
    final alreadyReported = diagnostics.any((d) => d.offset == e.offset);
    if (!alreadyReported) {
      final (line, column) = index.locate(e.offset);
      diagnostics.add(
        JsonDiagnostic(
          kind: JsonDiagnosticKind.syntax,
          message: e.message,
          offset: e.offset,
          line: line,
          column: column,
          length: e.length,
        ),
      );
    }
  }
  diagnostics.sort((a, b) => a.offset.compareTo(b.offset));
  return JsonParseResult(
    value: diagnostics.isEmpty ? value : null,
    isEmpty: false,
    diagnostics: diagnostics,
  );
}

/// Lenient, string-aware bracket scan. Reports every unmatched bracket.
List<JsonDiagnostic> _scanBrackets(String text, JsonTextIndex index) {
  final result = <JsonDiagnostic>[];
  final stack = <int>[]; // offsets of open brackets

  void report(JsonDiagnosticKind kind, String message, int offset) {
    final (line, column) = index.locate(offset);
    result.add(
      JsonDiagnostic(
        kind: kind,
        message: message,
        offset: offset,
        line: line,
        column: column,
      ),
    );
  }

  String closerFor(int open) => open == 0x7B ? '}' : ']';

  var i = 0;
  final n = text.length;
  while (i < n) {
    final c = text.codeUnitAt(i);
    if (c == 0x22) {
      // string: skip to the closing quote; a raw newline ends a broken string
      i++;
      while (i < n) {
        final s = text.codeUnitAt(i);
        if (s == 0x5C) {
          i += 2;
          continue;
        }
        if (s == 0x22 || s == 0x0A) break;
        i++;
      }
      i++;
      continue;
    }
    if (c == 0x7B || c == 0x5B) {
      stack.add(i);
    } else if (c == 0x7D || c == 0x5D) {
      final closer = String.fromCharCode(c);
      if (stack.isEmpty) {
        report(
          JsonDiagnosticKind.unexpectedClosingBracket,
          "Unexpected '$closer' — there is nothing to close",
          i,
        );
      } else {
        final openOffset = stack.last;
        final open = text.codeUnitAt(openOffset);
        final expected = closerFor(open);
        if (expected == closer) {
          stack.removeLast();
        } else {
          // Does this closer match something deeper in the stack?
          final matchIndex = stack.lastIndexWhere(
            (o) => closerFor(text.codeUnitAt(o)) == closer,
          );
          if (matchIndex == -1) {
            report(
              JsonDiagnosticKind.mismatchedBracket,
              "Expected '$expected' but found '$closer'",
              i,
            );
          } else {
            // Everything above the match was never closed.
            while (stack.length - 1 > matchIndex) {
              final o = stack.removeLast();
              report(
                JsonDiagnosticKind.unclosedBracket,
                "'${text[o]}' is never closed "
                "(expected '${closerFor(text.codeUnitAt(o))}')",
                o,
              );
            }
            stack.removeLast();
          }
        }
      }
    }
    i++;
  }
  for (final o in stack) {
    report(
      JsonDiagnosticKind.unclosedBracket,
      "'${text[o]}' is never closed "
      "(expected '${closerFor(text.codeUnitAt(o))}')",
      o,
    );
  }
  return result;
}

class _StrictParser {
  _StrictParser(this.text) : _length = text.length;

  final String text;
  final int _length;
  int _pos = 0;
  int _depth = 0;

  Object? parse() {
    _skipWhitespace();
    final value = _parseValue();
    _skipWhitespace();
    if (_pos < _length) {
      throw _SyntaxError(
        _pos,
        'Unexpected content after the end of the JSON value',
      );
    }
    return value;
  }

  void _skipWhitespace() {
    while (_pos < _length) {
      final c = text.codeUnitAt(_pos);
      if (c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 || c == 0xFEFF) {
        _pos++;
      } else {
        break;
      }
    }
  }

  Never _unexpected(String expected) {
    if (_pos >= _length) {
      throw _SyntaxError(
        _length == 0 ? 0 : _length - 1,
        'Unexpected end of input, $expected',
      );
    }
    final c = text[_pos];
    if (c == '/' &&
        _pos + 1 < _length &&
        (text[_pos + 1] == '/' || text[_pos + 1] == '*')) {
      throw _SyntaxError(_pos, 'Comments are not allowed in JSON', 2);
    }
    if (c == "'") {
      throw _SyntaxError(_pos, 'Strings must use double quotes');
    }
    throw _SyntaxError(_pos, "Unexpected '$c', $expected");
  }

  Object? _parseValue() {
    if (_pos >= _length) _unexpected('expected a value');
    final c = text.codeUnitAt(_pos);
    switch (c) {
      case 0x7B:
        return _parseObject();
      case 0x5B:
        return _parseArray();
      case 0x22:
        return _parseString();
      case 0x74:
        return _parseLiteral('true', true);
      case 0x66:
        return _parseLiteral('false', false);
      case 0x6E:
        return _parseLiteral('null', null);
      default:
        if (c == 0x2D || (c >= 0x30 && c <= 0x39)) return _parseNumber();
        _unexpected('expected a value');
    }
  }

  Object? _parseLiteral(String word, Object? value) {
    if (text.startsWith(word, _pos)) {
      final end = _pos + word.length;
      if (end >= _length || !_isIdentChar(text.codeUnitAt(end))) {
        _pos = end;
        return value;
      }
    }
    throw _SyntaxError(
      _pos,
      "Unexpected token, did you mean '$word'?",
      _identLength(),
    );
  }

  int _identLength() {
    var e = _pos;
    while (e < _length && _isIdentChar(text.codeUnitAt(e))) {
      e++;
    }
    return (e - _pos).clamp(1, _length);
  }

  bool _isIdentChar(int c) =>
      (c >= 0x30 && c <= 0x39) ||
      (c >= 0x41 && c <= 0x5A) ||
      (c >= 0x61 && c <= 0x7A) ||
      c == 0x5F;

  Map<String, dynamic> _parseObject() {
    if (++_depth > _maxDepth) {
      throw _SyntaxError(_pos, 'Maximum nesting depth exceeded');
    }
    final map = <String, dynamic>{};
    _pos++; // {
    _skipWhitespace();
    if (_pos < _length && text.codeUnitAt(_pos) == 0x7D) {
      _pos++;
      _depth--;
      return map;
    }
    while (true) {
      _skipWhitespace();
      if (_pos >= _length || text.codeUnitAt(_pos) != 0x22) {
        if (_pos < _length && text.codeUnitAt(_pos) == 0x7D) {
          throw _SyntaxError(_pos, 'Trailing comma is not allowed');
        }
        _unexpected('expected a property name in double quotes');
      }
      final key = _parseString();
      _skipWhitespace();
      if (_pos >= _length || text.codeUnitAt(_pos) != 0x3A) {
        _unexpected("expected ':' after the property name");
      }
      _pos++;
      _skipWhitespace();
      map[key] = _parseValue();
      _skipWhitespace();
      if (_pos >= _length) _unexpected("expected ',' or '}'");
      final c = text.codeUnitAt(_pos);
      if (c == 0x2C) {
        _pos++;
        continue;
      }
      if (c == 0x7D) {
        _pos++;
        _depth--;
        return map;
      }
      if (c == 0x22) {
        throw _SyntaxError(_pos, "Missing ',' between properties");
      }
      _unexpected("expected ',' or '}'");
    }
  }

  List<dynamic> _parseArray() {
    if (++_depth > _maxDepth) {
      throw _SyntaxError(_pos, 'Maximum nesting depth exceeded');
    }
    final list = <dynamic>[];
    _pos++; // [
    _skipWhitespace();
    if (_pos < _length && text.codeUnitAt(_pos) == 0x5D) {
      _pos++;
      _depth--;
      return list;
    }
    while (true) {
      _skipWhitespace();
      if (_pos < _length && text.codeUnitAt(_pos) == 0x5D) {
        throw _SyntaxError(_pos, 'Trailing comma is not allowed');
      }
      list.add(_parseValue());
      _skipWhitespace();
      if (_pos >= _length) _unexpected("expected ',' or ']'");
      final c = text.codeUnitAt(_pos);
      if (c == 0x2C) {
        _pos++;
        continue;
      }
      if (c == 0x5D) {
        _pos++;
        _depth--;
        return list;
      }
      if (c == 0x22 ||
          c == 0x7B ||
          c == 0x5B ||
          c == 0x2D ||
          (c >= 0x30 && c <= 0x39) ||
          c == 0x74 ||
          c == 0x66 ||
          c == 0x6E) {
        throw _SyntaxError(_pos, "Missing ',' between items");
      }
      _unexpected("expected ',' or ']'");
    }
  }

  String _parseString() {
    final start = _pos;
    _pos++; // opening quote
    final buffer = StringBuffer();
    var chunkStart = _pos;
    while (true) {
      if (_pos >= _length) {
        throw _SyntaxError(start, 'Unterminated string');
      }
      final c = text.codeUnitAt(_pos);
      if (c == 0x22) {
        buffer.write(text.substring(chunkStart, _pos));
        _pos++;
        return buffer.toString();
      }
      if (c == 0x0A || c == 0x0D) {
        throw _SyntaxError(start, 'Unterminated string');
      }
      if (c < 0x20) {
        throw _SyntaxError(_pos, 'Unescaped control character in string');
      }
      if (c == 0x5C) {
        buffer.write(text.substring(chunkStart, _pos));
        _pos++;
        if (_pos >= _length) throw _SyntaxError(start, 'Unterminated string');
        final e = text.codeUnitAt(_pos);
        switch (e) {
          case 0x22:
            buffer.write('"');
          case 0x5C:
            buffer.write(r'\');
          case 0x2F:
            buffer.write('/');
          case 0x62:
            buffer.write('\b');
          case 0x66:
            buffer.write('\f');
          case 0x6E:
            buffer.write('\n');
          case 0x72:
            buffer.write('\r');
          case 0x74:
            buffer.write('\t');
          case 0x75:
            if (_pos + 4 >= _length) {
              throw _SyntaxError(_pos - 1, 'Invalid unicode escape', 2);
            }
            final hex = text.substring(_pos + 1, _pos + 5);
            final code = int.tryParse(hex, radix: 16);
            if (code == null || hex.contains(RegExp(r'[^0-9a-fA-F]'))) {
              throw _SyntaxError(_pos - 1, 'Invalid unicode escape', 6);
            }
            buffer.writeCharCode(code);
            _pos += 4;
          default:
            throw _SyntaxError(
              _pos - 1,
              "Invalid escape sequence '\\${text[_pos]}'",
              2,
            );
        }
        _pos++;
        chunkStart = _pos;
        continue;
      }
      _pos++;
    }
  }

  num _parseNumber() {
    final start = _pos;
    if (text.codeUnitAt(_pos) == 0x2D) _pos++;
    if (_pos >= _length) {
      throw _SyntaxError(start, 'Invalid number');
    }
    final first = text.codeUnitAt(_pos);
    if (first == 0x30) {
      _pos++;
      if (_pos < _length) {
        final next = text.codeUnitAt(_pos);
        if (next >= 0x30 && next <= 0x39) {
          throw _SyntaxError(start, 'Leading zeros are not allowed');
        }
      }
    } else if (first >= 0x31 && first <= 0x39) {
      while (_pos < _length && _isDigit(text.codeUnitAt(_pos))) {
        _pos++;
      }
    } else {
      throw _SyntaxError(start, 'Invalid number');
    }
    var isInt = true;
    if (_pos < _length && text.codeUnitAt(_pos) == 0x2E) {
      isInt = false;
      _pos++;
      if (_pos >= _length || !_isDigit(text.codeUnitAt(_pos))) {
        throw _SyntaxError(
          start,
          'Digits are required after the decimal point',
          _pos - start,
        );
      }
      while (_pos < _length && _isDigit(text.codeUnitAt(_pos))) {
        _pos++;
      }
    }
    if (_pos < _length &&
        (text.codeUnitAt(_pos) == 0x65 || text.codeUnitAt(_pos) == 0x45)) {
      isInt = false;
      _pos++;
      if (_pos < _length &&
          (text.codeUnitAt(_pos) == 0x2B || text.codeUnitAt(_pos) == 0x2D)) {
        _pos++;
      }
      if (_pos >= _length || !_isDigit(text.codeUnitAt(_pos))) {
        throw _SyntaxError(
          start,
          'Digits are required in the exponent',
          _pos - start,
        );
      }
      while (_pos < _length && _isDigit(text.codeUnitAt(_pos))) {
        _pos++;
      }
    }
    final literal = text.substring(start, _pos);
    if (isInt) {
      final parsed = int.tryParse(literal);
      if (parsed != null) return parsed;
    }
    return double.parse(literal);
  }

  bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
}
