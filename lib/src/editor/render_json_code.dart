import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../core/json_diagnostic.dart';
import '../theme/json_studio_theme.dart';
import 'json_code_controller.dart';

/// One visual row: a line, or a slice of a wrapped line.
class CodeRow {
  const CodeRow(this.line, this.start, this.end, {required this.wraps});

  final int line;
  final int start;
  final int end;

  /// The line continues on the next row.
  final bool wraps;
}

enum _Token { plain, key, string, number, boolean, nil, punctuation }

final RegExp _tokenPattern = RegExp(
  r'("(?:[^"\\]+|\\.)*"?)|(-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)'
  r'|(true|false)|(null)|([{}\[\]:,])',
);
final RegExp _colonAhead = RegExp(r'\s*:');

/// Highlighted runs of one line (JSON strings never span lines).
List<(int, int, _Token)> _tokenize(String line) => [
  for (final m in _tokenPattern.allMatches(line))
    (
      m.start,
      m.end,
      m[1] != null
          ? (_colonAhead.matchAsPrefix(line, m.end) != null
              ? _Token.key
              : _Token.string)
          : m[2] != null
          ? _Token.number
          : m[3] != null
          ? _Token.boolean
          : m[4] != null
          ? _Token.nil
          : _Token.punctuation,
    ),
];

/// Renders the visible rows of a [JsonCodeController]. Only what is on screen
/// is laid out, so the cost of a frame does not grow with the document.
class JsonCodeViewport extends LeafRenderObjectWidget {
  const JsonCodeViewport({
    super.key,
    required this.controller,
    required this.theme,
    required this.errors,
    required this.vertical,
    required this.horizontal,
    required this.cursorVisible,
    required this.textScaler,
    required this.wordWrap,
    required this.showLineNumbers,
    required this.readOnly,
    required this.focused,
  });

  final JsonCodeController controller;
  final JsonStudioTheme theme;
  final List<JsonDiagnostic> errors;
  final ViewportOffset vertical;
  final ViewportOffset horizontal;
  final ValueListenable<bool> cursorVisible;
  final TextScaler textScaler;
  final bool wordWrap;
  final bool showLineNumbers;
  final bool readOnly;
  final bool focused;

  @override
  RenderJsonCode createRenderObject(BuildContext context) =>
      RenderJsonCode(this);

  @override
  void updateRenderObject(BuildContext context, RenderJsonCode renderObject) {
    renderObject.config = this;
  }
}

class RenderJsonCode extends RenderBox {
  RenderJsonCode(this._config) {
    _groupErrors();
  }

  static const double _padLeft = 8;
  static const double _padRight = 24;
  static const double _padTop = 10;
  static const double _dotArea = 14;
  static const double _chevronArea = 22;

  /// Even without word wrap, huge (minified) lines are split into rows.
  static const int _maxColumns = 2000;

  JsonCodeViewport _config;

  List<CodeRow> _rows = const [];
  Object? _rowsKey;
  double _charWidth = 8;
  double _rowHeight = 20;
  double _gutterWidth = 0;
  double _contentWidth = 0;
  bool _measured = false;

  final Map<int, TextPainter> _painters = {};
  final Map<(int, bool), TextPainter> _numbers = {};
  final Map<int, List<(int, int, _Token)>> _tokens = {};
  Map<int, List<(int, int)>> _errorLines = {};

  JsonCodeController get _code => _config.controller;
  JsonStudioTheme get _theme => _config.theme;

  set config(JsonCodeViewport next) {
    final old = _config;
    if (identical(old, next)) return;
    if (attached) _listen(false);
    _config = next;
    if (attached) _listen(true);
    if (old.theme.monoStyle != next.theme.monoStyle ||
        old.textScaler != next.textScaler) {
      // The metrics changed: measure again and rebuild the rows.
      _measured = false;
      _rowsKey = null;
    } else if (old.theme != next.theme) {
      _clearPainters(); // Colors only.
    }
    if (old.controller != next.controller) _rowsKey = null;
    if (!identical(old.errors, next.errors)) {
      _groupErrors();
      _clearPainters();
    }
    markNeedsLayout();
    markNeedsSemanticsUpdate();
  }

  void _onCodeChanged() {
    markNeedsLayout();
    markNeedsSemanticsUpdate();
  }

  void _groupErrors() {
    _errorLines = {};
    for (final d in _config.errors) {
      (_errorLines[d.line] ??= []).add((d.column, d.length));
    }
  }

  void _listen(bool add) {
    for (final (listenable, callback) in [
      (_config.controller as Listenable, _onCodeChanged),
      (_config.vertical, markNeedsPaint),
      (_config.horizontal, markNeedsPaint),
      (_config.cursorVisible, markNeedsPaint),
    ]) {
      add
          ? listenable.addListener(callback)
          : listenable.removeListener(callback);
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _listen(true);
  }

  @override
  void detach() {
    _listen(false);
    super.detach();
  }

  @override
  void dispose() {
    _clearPainters();
    super.dispose();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..isTextField = true
      ..isMultiline = true
      ..isReadOnly = _config.readOnly
      ..isFocused = _config.focused
      ..textDirection = TextDirection.ltr
      ..value = _code.lineText(_code.lineOf(_code.selection.extentOffset));
  }

  // --------------------------------------------------------------- layout

  TextStyle get _baseStyle {
    final mono = _theme.monoStyle;
    // A fallback list alone never replaces the platform's proportional font.
    return mono.copyWith(
      fontFamily:
          _theme.fontFamily ??
          (_theme.fontFamilyFallback.isEmpty
              ? null
              : _theme.fontFamilyFallback.first),
    );
  }

  TextPainter _layoutText(InlineSpan span) => TextPainter(
    text: span,
    textDirection: TextDirection.ltr,
    textScaler: _config.textScaler,
  )..layout();

  void _measure() {
    final probe = _layoutText(TextSpan(text: '0' * 10, style: _baseStyle));
    _charWidth = probe.width / 10;
    probe.dispose();
    _rowHeight =
        (_config.textScaler.scale(_theme.fontSize) * 1.6).roundToDouble();
    _measured = true;
  }

  void _clearPainters() {
    for (final p in _painters.values) {
      p.dispose();
    }
    for (final p in _numbers.values) {
      p.dispose();
    }
    _painters.clear();
    _numbers.clear();
  }

  /// Rebuilds the row list if the text, the folds or the width changed. Also
  /// called by the geometry queries, which may run before the next frame.
  void _ensureRows() {
    if (!_measured) _measure();
    _gutterWidth =
        _config.showLineNumbers
            ? _dotArea +
                math.max(2, '${_code.lineCount}'.length) * _charWidth +
                _chevronArea
            : 0;
    final available = size.width - _gutterWidth - _padLeft - _padRight;
    final columns =
        _config.wordWrap
            ? math.max(8, (available / _charWidth).floor())
            : _maxColumns;
    final key = (_code.revision, _code.foldRevision, columns, _charWidth);
    if (key == _rowsKey) return;
    _rowsKey = key;
    _clearPainters();
    _tokens.clear();

    final text = _code.text;
    final rows = <CodeRow>[];
    var widest = 0;
    for (
      var line = 0;
      line < _code.lineCount;
      line = _code.nextVisibleLine(line)
    ) {
      var start = _code.lineStart(line);
      final end = _code.lineEnd(line);
      var width = 0;
      var breakAt = -1;
      var widthAtBreak = 0;
      for (var i = start; i < end; i++) {
        final c = text.codeUnitAt(i);
        final isLowSurrogate = c >= 0xDC00 && c <= 0xDFFF;
        final w =
            isLowSurrogate
                ? 0
                : c == 0x09
                ? _code.indent
                : (c >= 0x2E80 && c <= 0xFF60) || (c >= 0xD800 && c <= 0xDBFF)
                ? 2
                : 1;
        if (width + w > columns && i > start) {
          final cut = breakAt > start ? breakAt : i;
          final used = breakAt > start ? widthAtBreak : width;
          rows.add(CodeRow(line, start, cut, wraps: true));
          widest = math.max(widest, used);
          width -= used;
          start = cut;
          breakAt = -1;
        }
        width += w;
        if (c == 0x20 || c == 0x2C) {
          breakAt = i + 1;
          widthAtBreak = width;
        }
      }
      rows.add(CodeRow(line, start, end, wraps: false));
      widest = math.max(widest, width);
    }
    _rows = rows;
    _contentWidth = widest * _charWidth;
  }

  @override
  void performLayout() {
    size = constraints.biggest;
    _ensureRows();
    final height = _rows.length * _rowHeight + _padTop * 2;
    final width = _gutterWidth + _padLeft + _contentWidth + _padRight;
    _config.vertical
      ..applyViewportDimension(size.height)
      ..applyContentDimensions(0, math.max(0, height - size.height));
    _config.horizontal
      ..applyViewportDimension(size.width)
      ..applyContentDimensions(0, math.max(0, width - size.width));
  }

  TextStyle? _tokenStyle(_Token token) {
    const bold = FontWeight.w600;
    return switch (token) {
      _Token.plain => null,
      _Token.key => TextStyle(color: _theme.keyColor, fontWeight: bold),
      _Token.string => TextStyle(color: _theme.stringColor),
      _Token.number => TextStyle(color: _theme.numberColor),
      _Token.boolean => TextStyle(color: _theme.booleanColor, fontWeight: bold),
      _Token.nil => TextStyle(color: _theme.nullColor, fontWeight: bold),
      _Token.punctuation => TextStyle(color: _theme.bracketColor),
    };
  }

  TextSpan _span(CodeRow row) {
    final lineStart = _code.lineStart(row.line);
    final line = _code.lineText(row.line);
    final from = row.start - lineStart;
    final to = row.end - lineStart;
    final tokens = _tokens[row.line] ??= _tokenize(line);
    final errors = [
      if (line.isNotEmpty)
        for (final (column, length)
            in _errorLines[row.line] ?? const <(int, int)>[])
          (
            math.min(column, line.length - 1),
            math.min(column + length, line.length),
          ),
    ];
    final errorColor = _theme.errorColor;
    final errorStyle = TextStyle(
      color: errorColor,
      fontWeight: FontWeight.w700,
      backgroundColor: errorColor.withValues(alpha: 0.18),
      decoration: TextDecoration.underline,
      decorationStyle: TextDecorationStyle.wavy,
      decorationColor: errorColor,
    );

    // First token that reaches into this row.
    var low = 0;
    var high = tokens.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      tokens[mid].$2 <= from ? low = mid + 1 : high = mid;
    }
    final cuts = <int>{from, to};
    for (var i = low; i < tokens.length && tokens[i].$1 < to; i++) {
      cuts
        ..add(tokens[i].$1)
        ..add(tokens[i].$2);
    }
    for (final (s, e) in errors) {
      cuts
        ..add(s)
        ..add(e);
    }
    for (var i = line.indexOf('\t', from); i >= 0 && i < to;) {
      cuts
        ..add(i)
        ..add(i + 1);
      i = line.indexOf('\t', i + 1);
    }
    final edges = cuts.where((c) => c >= from && c <= to).toList()..sort();

    final children = <TextSpan>[];
    var token = low;
    for (var i = 0; i + 1 < edges.length; i++) {
      final s = edges[i];
      while (token < tokens.length && tokens[token].$2 <= s) {
        token++;
      }
      final inToken = token < tokens.length && tokens[token].$1 <= s;
      var style = _tokenStyle(inToken ? tokens[token].$3 : _Token.plain);
      if (errors.any((e) => e.$1 <= s && s < e.$2)) {
        style = (style ?? const TextStyle()).merge(errorStyle);
      }
      var piece = line.substring(s, edges[i + 1]);
      if (piece == '\t') {
        // One character wide in the text, an indent wide on screen.
        piece = ' ';
        style = (style ?? const TextStyle()).copyWith(
          letterSpacing: _charWidth * (_code.indent - 1),
        );
      }
      children.add(TextSpan(text: piece, style: style));
    }
    return TextSpan(style: _baseStyle, children: children);
  }

  TextPainter _painter(int index) =>
      _painters[index] ??= _layoutText(_span(_rows[index]));

  // ------------------------------------------------------------- geometry

  double get gutterWidth => _gutterWidth;
  double get rowHeight => _rowHeight;

  /// Local position of the top-left corner of the text.
  Offset get _origin => Offset(
    _gutterWidth + _padLeft - _config.horizontal.pixels,
    _padTop - _config.vertical.pixels,
  );

  int _rowIndexAt(double y) =>
      ((y - _origin.dy) / _rowHeight).floor().clamp(0, _rows.length - 1);

  int _rowIndexOf(int offset) {
    var low = 0;
    var high = _rows.length - 1;
    while (low < high) {
      final mid = (low + high + 1) >> 1;
      _rows[mid].start <= offset ? low = mid : high = mid - 1;
    }
    return low;
  }

  CodeRow rowOf(int offset) {
    _ensureRows();
    return _rows[_rowIndexOf(offset)];
  }

  CodeRow rowAt(Offset local) {
    _ensureRows();
    return _rows[_rowIndexAt(local.dy)];
  }

  /// The text offset closest to a local position.
  int offsetAt(Offset local) {
    _ensureRows();
    final index = _rowIndexAt(local.dy);
    final row = _rows[index];
    final painter = _painter(index);
    final position = painter.getPositionForOffset(
      Offset(local.dx - _origin.dx, painter.height / 2),
    );
    final offset = row.start + position.offset;
    // The end of a wrapped row belongs to the next one.
    return offset >= row.end && row.wraps ? lastOffsetOf(row) : offset;
  }

  /// The last caret position that still belongs to [row].
  int lastOffsetOf(CodeRow row) =>
      row.wraps ? _code.characterBoundary(row.end, forward: false) : row.end;

  /// Local rectangle of a caret placed at [offset].
  Rect caretRect(int offset) {
    _ensureRows();
    final index = _rowIndexOf(offset);
    final row = _rows[index];
    final dx =
        _painter(index)
            .getOffsetForCaret(
              TextPosition(offset: math.min(offset, row.end) - row.start),
              Rect.zero,
            )
            .dx;
    final origin = _origin;
    return Rect.fromLTWH(
      origin.dx + dx,
      origin.dy + index * _rowHeight,
      2,
      _rowHeight,
    );
  }

  /// Where the caret lands after moving [rows] rows, aiming at local [x].
  int verticalTarget(int offset, int rows, double x) {
    _ensureRows();
    final target = _rowIndexOf(offset) + rows;
    if (target < 0) return 0;
    if (target >= _rows.length) return _code.text.length;
    return offsetAt(Offset(x, _origin.dy + (target + 0.5) * _rowHeight));
  }

  Rect _foldMarker(int index) {
    final origin = _origin;
    return Rect.fromLTWH(
      origin.dx + _painter(index).width + 6,
      origin.dy + index * _rowHeight + 3,
      _charWidth * 3,
      _rowHeight - 6,
    );
  }

  /// The folded line whose "⋯" marker is at [local], if any.
  int? foldMarkerAt(Offset local) {
    _ensureRows();
    final index = _rowIndexAt(local.dy);
    final row = _rows[index];
    final hit =
        !row.wraps &&
        _code.isFolded(row.line) &&
        _foldMarker(index).inflate(3).contains(local);
    return hit ? row.line : null;
  }

  // ---------------------------------------------------------------- paint

  @override
  void paint(PaintingContext context, Offset offset) {
    _ensureRows();
    if (_painters.length > 600) _clearPainters();
    final canvas = context.canvas;
    canvas
      ..save()
      ..translate(offset.dx, offset.dy)
      ..clipRect(Offset.zero & size);

    final origin = _origin;
    final first = _rowIndexAt(0);
    final last = _rowIndexAt(size.height);
    final selection = _code.selection;
    final caretLine = _code.lineOf(selection.extentOffset);
    final editing = _config.focused && !_config.readOnly;
    final brackets = _config.focused ? _code.matchingBrackets : null;
    final matches = _code.matches;
    final fill = Paint();

    if (editing && selection.isCollapsed) {
      fill.color = _theme.accent.withValues(alpha: 0.06);
      for (var i = first; i <= last; i++) {
        if (_rows[i].line != caretLine) continue;
        canvas.drawRect(
          Rect.fromLTWH(0, origin.dy + i * _rowHeight, size.width, _rowHeight),
          fill,
        );
      }
    }

    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(_gutterWidth, 0, size.width, size.height));
    // First match that may be visible.
    var match = 0;
    var upper = matches.length;
    while (match < upper) {
      final mid = (match + upper) >> 1;
      matches[mid].end <= _rows[first].start ? match = mid + 1 : upper = mid;
    }

    var widened = false;
    for (var i = first; i <= last; i++) {
      final row = _rows[i];
      final painter = _painter(i);
      final top = origin.dy + i * _rowHeight;
      if (painter.width > _contentWidth + 1) {
        _contentWidth = painter.width;
        widened = true;
      }

      void highlight(int start, int end, Color color) {
        final s = math.max(start, row.start);
        final e = math.min(end, row.end);
        if (s >= e) return;
        fill.color = color;
        for (final box in painter.getBoxesForSelection(
          TextSelection(baseOffset: s - row.start, extentOffset: e - row.start),
        )) {
          canvas.drawRect(
            Rect.fromLTRB(
              origin.dx + box.left,
              top,
              origin.dx + box.right,
              top + _rowHeight,
            ),
            fill,
          );
        }
      }

      for (
        var m = match;
        m < matches.length && matches[m].start < row.end;
        m++
      ) {
        highlight(
          matches[m].start,
          matches[m].end,
          m == _code.activeMatch ? _theme.activeMatchColor : _theme.matchColor,
        );
      }
      while (match < matches.length && matches[match].end <= row.end) {
        match++;
      }
      if (brackets != null) {
        for (final b in [brackets.$1, brackets.$2]) {
          highlight(b, b + 1, _theme.accent.withValues(alpha: 0.22));
        }
      }
      if (!selection.isCollapsed) {
        final color = _theme.accent.withValues(alpha: 0.28);
        highlight(selection.start, selection.end, color);
        // Show that the line break is selected too.
        if (!row.wraps &&
            selection.start <= row.end &&
            selection.end > row.end) {
          fill.color = color;
          canvas.drawRect(
            Rect.fromLTWH(
              origin.dx + painter.width,
              top,
              _charWidth * 0.6,
              _rowHeight,
            ),
            fill,
          );
        }
      }

      painter.paint(
        canvas,
        Offset(origin.dx, top + (_rowHeight - painter.height) / 2),
      );

      final composing = _code.composing;
      if (composing.isValid) {
        final s = math.max(composing.start, row.start);
        final e = math.min(composing.end, row.end);
        if (s < e) {
          fill.color = _theme.text;
          for (final box in painter.getBoxesForSelection(
            TextSelection(
              baseOffset: s - row.start,
              extentOffset: e - row.start,
            ),
          )) {
            canvas.drawRect(
              Rect.fromLTWH(
                origin.dx + box.left,
                top + _rowHeight - 3,
                box.right - box.left,
                1,
              ),
              fill,
            );
          }
        }
      }

      if (!row.wraps && _code.isFolded(row.line)) {
        final marker = _foldMarker(i);
        fill.color = _theme.mutedText.withValues(alpha: 0.2);
        canvas.drawRRect(
          RRect.fromRectAndRadius(marker, const Radius.circular(4)),
          fill,
        );
        fill.color = _theme.mutedText;
        for (var dot = -1; dot <= 1; dot++) {
          canvas.drawCircle(
            marker.center + Offset(dot * _charWidth * 0.7, 0),
            1.4,
            fill,
          );
        }
      }
    }

    if (widened) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (attached) markNeedsLayout();
      });
    }

    if (editing && _config.cursorVisible.value) {
      fill.color = _theme.accent;
      canvas.drawRect(caretRect(selection.extentOffset), fill);
    }
    canvas.restore();

    if (_config.showLineNumbers) _paintGutter(canvas, first, last, caretLine);
    canvas.restore();
  }

  void _paintGutter(Canvas canvas, int first, int last, int caretLine) {
    final fill = Paint()..color = _theme.border.withValues(alpha: 0.6);
    canvas.drawRect(Rect.fromLTWH(_gutterWidth - 1, 0, 1, size.height), fill);
    final chevron =
        Paint()
          ..color = _theme.mutedText
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
    for (var i = first; i <= last; i++) {
      final row = _rows[i];
      if (i > 0 && _rows[i - 1].line == row.line) continue;
      final line = row.line;
      final center = _origin.dy + (i + 0.5) * _rowHeight;
      final focused = line == caretLine;
      final number =
          _numbers[(line, focused)] ??= _layoutText(
            TextSpan(
              text: '${line + 1}',
              style: _baseStyle.copyWith(
                color:
                    focused
                        ? _theme.text
                        : _theme.mutedText.withValues(alpha: 0.7),
              ),
            ),
          );
      number.paint(
        canvas,
        Offset(
          _gutterWidth - _chevronArea - number.width,
          center - number.height / 2,
        ),
      );
      // A folded block also reports the errors it hides.
      final next = _code.nextVisibleLine(line);
      if (_errorLines.keys.any((l) => l >= line && l < next)) {
        fill.color = _theme.errorColor;
        canvas.drawCircle(Offset(_dotArea / 2 + 1, center), 3.2, fill);
      }
      if (_code.canFold(line)) {
        final x = _gutterWidth - _chevronArea / 2;
        final path = Path();
        if (_code.isFolded(line)) {
          path
            ..moveTo(x - 1.6, center - 3.5)
            ..lineTo(x + 2, center)
            ..lineTo(x - 1.6, center + 3.5);
        } else {
          path
            ..moveTo(x - 3.5, center - 1.6)
            ..lineTo(x, center + 2)
            ..lineTo(x + 3.5, center - 1.6);
        }
        canvas.drawPath(path, chevron);
      }
    }
  }
}
