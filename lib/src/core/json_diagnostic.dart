/// What kind of problem a [JsonDiagnostic] describes.
enum JsonDiagnosticKind {
  /// An opening bracket that is never closed.
  unclosedBracket,

  /// A closing bracket without a matching opener.
  unexpectedClosingBracket,

  /// A closing bracket of the wrong type, e.g. `{ ]`.
  mismatchedBracket,

  /// Any other syntax problem (missing comma, bad token, ...).
  syntax,
}

/// A problem found in a JSON text.
class JsonDiagnostic {
  const JsonDiagnostic({
    required this.kind,
    required this.message,
    required this.offset,
    required this.line,
    required this.column,
    this.length = 1,
  });

  final JsonDiagnosticKind kind;
  final String message;

  /// Zero-based character offset in the text.
  final int offset;

  /// Zero-based line.
  final int line;

  /// Zero-based column.
  final int column;

  /// Number of characters to highlight.
  final int length;

  bool get isBracketError =>
      kind == JsonDiagnosticKind.unclosedBracket ||
      kind == JsonDiagnosticKind.unexpectedClosingBracket ||
      kind == JsonDiagnosticKind.mismatchedBracket;

  /// Human readable `line:column` (one-based).
  String get location => '${line + 1}:${column + 1}';

  @override
  String toString() => '$message ($location)';
}

/// Maps character offsets to line/column pairs.
class JsonTextIndex {
  JsonTextIndex(String text) : _lineStarts = _computeLineStarts(text);

  final List<int> _lineStarts;

  static List<int> _computeLineStarts(String text) {
    final starts = <int>[0];
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x0A) starts.add(i + 1);
    }
    return starts;
  }

  int get lineCount => _lineStarts.length;

  int lineStart(int line) => _lineStarts[line];

  /// Returns `(line, column)` for [offset].
  (int, int) locate(int offset) {
    var low = 0;
    var high = _lineStarts.length - 1;
    while (low < high) {
      final mid = (low + high + 1) >> 1;
      if (_lineStarts[mid] <= offset) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return (low, offset - _lineStarts[low]);
  }
}
