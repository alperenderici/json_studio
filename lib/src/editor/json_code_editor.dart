import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart'
    show cupertinoTextSelectionHandleControls;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ViewportOffset;
import 'package:flutter/services.dart';

import '../core/json_diagnostic.dart';
import '../theme/json_studio_theme.dart';
import 'json_code_controller.dart';
import 'render_json_code.dart';

/// The text editor: connects keyboard, input method, mouse and touch to a
/// [JsonCodeController] and shows it in a [JsonCodeViewport].
class JsonCodeEditor extends StatefulWidget {
  const JsonCodeEditor({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.theme,
    this.errors = const [],
    this.readOnly = false,
    this.wordWrap = false,
    this.showLineNumbers = true,
  });

  final JsonCodeController controller;
  final FocusNode focusNode;
  final JsonStudioTheme theme;
  final List<JsonDiagnostic> errors;
  final bool readOnly;
  final bool wordWrap;
  final bool showLineNumbers;

  @override
  State<JsonCodeEditor> createState() => _JsonCodeEditorState();
}

class _JsonCodeEditorState extends State<JsonCodeEditor> with TextInputClient {
  /// Most characters sent to the input method on each side of the selection.
  static const int _inputReach = 4000;
  static const Duration _blinkInterval = Duration(milliseconds: 500);

  final GlobalKey _viewport = GlobalKey();
  final ScrollController _vertical = ScrollController();
  final ScrollController _horizontal = ScrollController();
  final ValueNotifier<bool> _cursorVisible = ValueNotifier(true);
  final ContextMenuController _menu = ContextMenuController();
  Timer? _blink;

  // Input method: it only sees a window of text starting at [_inputStart].
  TextInputConnection? _input;
  TextEditingValue? _sent;
  int _inputStart = 0;
  bool _applyingInput = false;
  Offset _floatingStart = Offset.zero;

  // What the view last reacted to.
  late TextSelection _selection;
  late int _revision;
  late int _revealRevision;

  /// Column kept while moving up and down.
  double? _goalX;

  // Pointer state.
  int _clicks = 0;
  Duration _lastClick = Duration.zero;
  Offset _lastClickAt = Offset.zero;
  TextSelection? _dragAnchor;
  Offset _dragAt = Offset.zero;
  Timer? _dragScroll;
  Offset _handleGrab = Offset.zero;
  bool _handles = false;
  bool _overGutter = false;
  bool _tookBrowserMenu = false;

  JsonCodeController get _code => widget.controller;
  FocusNode get _focus => widget.focusNode;
  RenderJsonCode? get _render =>
      _viewport.currentContext?.findRenderObject() as RenderJsonCode?;

  @override
  void initState() {
    super.initState();
    _remember();
    _code.addListener(_onCode);
    _focus.addListener(_onFocus);
    _vertical.addListener(_hideMenu);
    _horizontal.addListener(_hideMenu);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _reveal(center: true);
      if (_focus.hasFocus) _onFocus();
    });
  }

  @override
  void didUpdateWidget(covariant JsonCodeEditor old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onCode);
      _code.addListener(_onCode);
      _remember();
      _sent = null;
      _syncInput();
    }
    if (old.focusNode != widget.focusNode) {
      old.focusNode.removeListener(_onFocus);
      _focus.addListener(_onFocus);
    }
    if (old.readOnly != widget.readOnly && _focus.hasFocus) {
      widget.readOnly ? _closeInput() : _openInput();
    }
  }

  @override
  void dispose() {
    _code.removeListener(_onCode);
    _focus.removeListener(_onFocus);
    _blink?.cancel();
    _dragScroll?.cancel();
    _closeInput();
    _menu.remove();
    _restoreBrowserMenu();
    _vertical.dispose();
    _horizontal.dispose();
    _cursorVisible.dispose();
    super.dispose();
  }

  void _remember() {
    _selection = _code.selection;
    _revision = _code.revision;
    _revealRevision = _code.revealRevision;
  }

  // ------------------------------------------------------------ reactions

  void _onCode() {
    final edited = _revision != _code.revision;
    final moved = _selection != _code.selection;
    final jumped = _revealRevision != _code.revealRevision;
    _remember();
    if (edited || moved) {
      _goalX = null;
      _hideMenu();
      _restartBlink();
    }
    if (edited && _handles) setState(() => _handles = false);
    if (!_applyingInput) _syncInput();
    final selectedAll =
        !_selection.isCollapsed &&
        _selection.start == 0 &&
        _selection.end == _code.text.length;
    if ((edited || moved || jumped) && !selectedAll) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _reveal(center: jumped);
        _sendGeometry();
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  /// Scrolls so that the caret is visible.
  void _reveal({bool center = false}) {
    final render = _render;
    if (render == null || !_vertical.hasClients || !_horizontal.hasClients) {
      return;
    }
    final caret = render.caretRect(_code.selection.extentOffset);
    final size = render.size;

    void scroll(ScrollController c, double delta) {
      if (delta == 0) return;
      final p = c.position;
      c.jumpTo((p.pixels + delta).clamp(0, p.maxScrollExtent));
    }

    var dy = 0.0;
    if (caret.top < 0 || caret.bottom > size.height) {
      dy =
          center
              ? caret.center.dy - size.height / 2
              : caret.top < 0
              ? caret.top - 10
              : caret.bottom - size.height + 10;
    }
    final left = render.gutterWidth + 8;
    var dx = 0.0;
    if (caret.left < left) {
      dx = caret.left - left - 24;
    } else if (caret.right > size.width - 8) {
      dx = caret.right - size.width + 48;
    }
    scroll(_vertical, dy);
    scroll(_horizontal, dx);
  }

  void _onFocus() {
    if (_focus.hasFocus) {
      _openInput();
    } else {
      _closeInput();
      _hideMenu();
      _handles = false;
      // An abandoned composition must not keep swallowing key events.
      _code.setEditing(_code.selection, TextRange.empty);
    }
    _restartBlink();
    setState(() {});
  }

  void _restartBlink() {
    _blink?.cancel();
    _blink = null;
    _cursorVisible.value = true;
    if (_focus.hasFocus && !widget.readOnly) {
      _blink = Timer.periodic(
        _blinkInterval,
        (_) => _cursorVisible.value = !_cursorVisible.value,
      );
    }
  }

  // --------------------------------------------------------- input method

  void _openInput() {
    if (widget.readOnly) return;
    if (!(_input?.attached ?? false)) {
      _input = TextInput.attach(
        this,
        TextInputConfiguration(
          viewId: View.of(context).viewId,
          inputType: TextInputType.multiline,
          inputAction: TextInputAction.newline,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          smartDashesType: SmartDashesType.disabled,
          smartQuotesType: SmartQuotesType.disabled,
          keyboardAppearance: ThemeData.estimateBrightnessForColor(
            widget.theme.background,
          ),
        ),
      );
      _sent = null;
      _syncInput();
      WidgetsBinding.instance.addPostFrameCallback((_) => _sendGeometry());
    }
    _input!.show();
  }

  void _closeInput() {
    _input?.close();
    _input = null;
  }

  bool _isLowSurrogate(String text, int index) =>
      (text.codeUnitAt(index) & 0xFC00) == 0xDC00;

  /// Pushes the text around the selection to the platform.
  void _syncInput() {
    final input = _input;
    if (input == null || !input.attached) return;
    final s = _code.selection;
    final first = math.max(0, _code.lineOf(s.start) - 1);
    final last = math.min(_code.lineCount - 1, _code.lineOf(s.end) + 1);
    var start = math.max(_code.lineStart(first), s.start - _inputReach);
    var end = math.min(_code.lineEnd(last), s.end + _inputReach);
    // Never cut a surrogate pair in half: the platform would mangle it.
    final text = _code.text;
    if (start > 0 && start < text.length && _isLowSurrogate(text, start)) {
      start--;
    }
    if (end > 0 && end < text.length && _isLowSurrogate(text, end)) end++;
    final composing = _code.composing;
    final value = TextEditingValue(
      text: text.substring(start, end),
      selection: TextSelection(
        baseOffset: s.baseOffset - start,
        extentOffset: s.extentOffset - start,
      ),
      composing:
          composing.isValid && composing.start >= start && composing.end <= end
              ? TextRange(
                start: composing.start - start,
                end: composing.end - start,
              )
              : TextRange.empty,
    );
    _inputStart = start;
    if (value != _sent) {
      _sent = value;
      input.setEditingState(value);
    }
  }

  /// Tells the platform where to put candidate windows.
  void _sendGeometry() {
    final input = _input;
    final render = _render;
    if (!mounted || input == null || !input.attached || render == null) return;
    final caret = render.caretRect(_code.selection.extentOffset);
    input
      ..setEditableSizeAndTransform(render.size, render.getTransformTo(null))
      ..setCaretRect(caret)
      ..setComposingRect(caret);
  }

  @override
  TextEditingValue? get currentTextEditingValue => _sent;

  @override
  AutofillScope? get currentAutofillScope => null;

  @override
  void updateEditingValue(TextEditingValue value) {
    final old = _sent;
    if (old == null || widget.readOnly || value == old) return;
    _sent = value;
    final base = _inputStart;
    final selection =
        value.selection.isValid
            ? TextSelection(
              baseOffset: base + value.selection.baseOffset,
              extentOffset: base + value.selection.extentOffset,
            )
            : _code.selection;
    final isComposing = value.composing.isValid && !value.composing.isCollapsed;
    final composing =
        isComposing
            ? TextRange(
              start: base + value.composing.start,
              end: base + value.composing.end,
            )
            : TextRange.empty;
    _applyingInput = true;
    if (value.text == old.text) {
      _code.setEditing(selection, composing);
    } else {
      final (start, end, insert) = textDiff(
        old.text,
        value.text,
        prefixLimit: math.max(
          0,
          math.min(
            old.selection.start,
            value.selection.isValid ? value.selection.end : old.selection.start,
          ),
        ),
      );
      final typed =
          insert.length == 1 &&
          !isComposing &&
          base + start == _code.selection.start &&
          base + end == _code.selection.end;
      if (typed) {
        _code.type(insert);
      } else {
        _code.replace(
          base + start,
          base + end,
          insert,
          selection: selection,
          composing: composing,
          merge: true,
        );
      }
    }
    _applyingInput = false;
    // Moving the window would interrupt an ongoing composition.
    if (!isComposing) _syncInput();
  }

  @override
  void performAction(TextInputAction action) {}

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  /// The iOS "hold space to move the cursor" gesture.
  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {
    final render = _render;
    if (render == null) return;
    if (point.state == FloatingCursorDragState.Start) {
      _floatingStart = render.caretRect(_code.selection.extentOffset).center;
    } else if (point.state == FloatingCursorDragState.Update) {
      _code.selection = TextSelection.collapsed(
        offset: render.offsetAt(_floatingStart + point.offset!),
      );
    }
  }

  @override
  void connectionClosed() {
    _input?.connectionClosedReceived();
    _input = null;
    _focus.unfocus();
  }

  // ------------------------------------------------------------- keyboard

  void _moveTo(int offset, {required bool extend}) {
    _code.selection =
        extend
            ? _code.selection.copyWith(extentOffset: offset)
            : TextSelection.collapsed(offset: offset);
  }

  void _moveVertically(int rows, {required bool extend}) {
    final render = _render!;
    final caret = _code.selection.extentOffset;
    final scrolled = _horizontal.offset;
    final goal = _goalX ?? render.caretRect(caret).left + scrolled;
    _moveTo(
      render.verticalTarget(caret, rows, goal - scrolled),
      extend: extend,
    );
    _goalX = goal;
  }

  /// Start of the row, toggling with its first non-blank character.
  int _homeTarget() {
    final caret = _code.selection.extentOffset;
    final row = _render!.rowOf(caret);
    var text = row.start;
    while (text < row.end && ' \t'.contains(_code.text[text])) {
      text++;
    }
    return caret == text ? row.start : text;
  }

  int _endTarget() {
    final render = _render!;
    return render.lastOffsetOf(render.rowOf(_code.selection.extentOffset));
  }

  Future<void> _copy() async {
    if (_code.selection.isCollapsed) return;
    await Clipboard.setData(ClipboardData(text: _code.copyableText));
  }

  void _cut() {
    if (widget.readOnly || _code.selection.isCollapsed) return;
    _copy();
    // Remove the folded blocks that were copied too.
    _code.selection = _code.selectionWithFolds(_code.selection);
    _code.delete(_code.selection.extentOffset);
  }

  Future<void> _paste() async {
    if (widget.readOnly) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (!mounted || text == null || text.isEmpty) return;
    _code.replace(_code.selection.start, _code.selection.end, text);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || _render == null) return KeyEventResult.ignored;
    // The input method owns the keyboard while composing.
    if (_code.composing.isValid) return KeyEventResult.skipRemainingHandlers;

    final keys = HardwareKeyboard.instance;
    final shift = keys.isShiftPressed;
    final alt = keys.isAltPressed;
    final ctrl = keys.isControlPressed;
    final meta = keys.isMetaPressed;
    final apple =
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.iOS;
    final command = apple ? meta : ctrl && !alt;
    final byWord = apple ? alt : ctrl;
    final editable = !widget.readOnly;
    final key = event.logicalKey;

    KeyEventResult run(VoidCallback action) {
      action();
      if (_handles) setState(() => _handles = false);
      return KeyEventResult.handled;
    }

    if (command) {
      if (key == LogicalKeyboardKey.keyA) return run(_code.selectAll);
      if (editable && key == LogicalKeyboardKey.keyZ) {
        return run(shift ? _code.redo : _code.undo);
      }
      if (editable && key == LogicalKeyboardKey.keyY) return run(_code.redo);
      if (key == LogicalKeyboardKey.keyC ||
          key == LogicalKeyboardKey.keyX ||
          key == LogicalKeyboardKey.keyV) {
        // Browsers only grant clipboard access to their own shortcuts.
        if (kIsWeb) return KeyEventResult.skipRemainingHandlers;
        if (key == LogicalKeyboardKey.keyC) return run(_copy);
        if (key == LogicalKeyboardKey.keyX) return run(_cut);
        return run(_paste);
      }
    }

    final forward =
        key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.pageDown;

    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      return run(() {
        final s = _code.selection;
        if (apple && meta) {
          _moveTo(forward ? _endTarget() : _homeTarget(), extend: shift);
        } else if (!shift && !byWord && !s.isCollapsed) {
          _moveTo(forward ? s.end : s.start, extend: false);
        } else {
          final target =
              byWord
                  ? _code.wordBoundary(s.extentOffset, forward: forward)
                  : _code.characterBoundary(s.extentOffset, forward: forward);
          _moveTo(_code.skipFolded(target, forward: forward), extend: shift);
        }
      });
    }
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown) {
      return run(() {
        if (apple && meta) {
          _moveTo(forward ? _code.text.length : 0, extend: shift);
        } else {
          _moveVertically(forward ? 1 : -1, extend: shift);
        }
      });
    }
    if (key == LogicalKeyboardKey.pageUp ||
        key == LogicalKeyboardKey.pageDown) {
      final page = math.max(1, _render!.size.height ~/ _render!.rowHeight - 1);
      return run(() => _moveVertically(forward ? page : -page, extend: shift));
    }
    if (key == LogicalKeyboardKey.home || key == LogicalKeyboardKey.end) {
      final toEnd = key == LogicalKeyboardKey.end;
      return run(
        () => _moveTo(
          command
              ? (toEnd ? _code.text.length : 0)
              : (toEnd ? _endTarget() : _homeTarget()),
          extend: shift,
        ),
      );
    }
    if (editable) {
      if (key == LogicalKeyboardKey.backspace ||
          key == LogicalKeyboardKey.delete) {
        return run(() {
          final caret = _code.selection.extentOffset;
          _code.delete(
            apple && meta
                ? (forward ? _endTarget() : _render!.rowOf(caret).start)
                : byWord
                ? _code.wordBoundary(caret, forward: forward)
                : _code.characterBoundary(caret, forward: forward),
          );
        });
      }
      if (key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter) {
        return run(_code.newLine);
      }
      if (key == LogicalKeyboardKey.tab && !ctrl && !meta && !alt) {
        return run(() => _code.indentSelection(outdent: shift));
      }
    }
    // Plain characters (including AltGr ones) go to the input method and must
    // not trigger shortcuts higher up in the app.
    final character = event.character;
    final isText =
        character != null &&
        character.isNotEmpty &&
        character.codeUnitAt(0) >= 0x20 &&
        !meta &&
        (!ctrl || alt);
    return isText
        ? KeyEventResult.skipRemainingHandlers
        : KeyEventResult.ignored;
  }

  // -------------------------------------------------------------- pointer

  void _countClick(Duration time, Offset position) {
    final repeated =
        (time - _lastClick).abs() < kDoubleTapTimeout &&
        (position - _lastClickAt).distance < kDoubleTapSlop / 4;
    _clicks = repeated ? _clicks % 3 + 1 : 1;
    _lastClick = time;
    _lastClickAt = position;
  }

  TextSelection _lineSelection(int line) {
    // A folded line stands for its whole block.
    final last = _code.isFolded(line) ? _code.nextVisibleLine(line) : line;
    return TextSelection(
      baseOffset: _code.lineStart(line),
      extentOffset: math.min(_code.lineEnd(last) + 1, _code.text.length),
    );
  }

  /// Fold chevrons, line numbers and fold markers. Returns `true` if hit.
  bool _tapDecoration(Offset local) {
    final render = _render!;
    final marker = render.foldMarkerAt(local);
    if (marker != null) {
      _code.unfold(marker);
      return true;
    }
    if (local.dx >= render.gutterWidth) return false;
    final line = render.rowAt(local).line;
    if (_code.canFold(line) && local.dx >= render.gutterWidth - 26) {
      _code.toggleFold(line);
    } else {
      _code.selection = _lineSelection(line);
    }
    return true;
  }

  TextSelection _unitAt(int offset) => switch (_clicks) {
    2 => _code.wordAt(offset),
    3 => _lineSelection(_code.lineOf(offset)),
    _ => TextSelection.collapsed(offset: offset),
  };

  /// Selects from the drag anchor to [local], by character, word or line.
  void _extendTo(Offset local) {
    final anchor = _dragAnchor;
    if (anchor == null) return;
    final unit = _unitAt(_render!.offsetAt(local));
    _code.selection =
        unit.start < anchor.start
            ? TextSelection(baseOffset: anchor.end, extentOffset: unit.start)
            : TextSelection(baseOffset: anchor.start, extentOffset: unit.end);
  }

  void _onMouseDown(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.mouse) return;
    _focus.requestFocus();
    _hideMenu();
    if (_handles) setState(() => _handles = false);
    final local = event.localPosition;
    final render = _render!;
    if (event.buttons & kSecondaryMouseButton != 0) {
      final offset = render.offsetAt(local);
      final s = _code.selection;
      if (offset < s.start || offset > s.end) {
        _code.selection = TextSelection.collapsed(offset: offset);
      }
      _showMenu(event.position);
      return;
    }
    if (event.buttons & kPrimaryMouseButton == 0 || _tapDecoration(local)) {
      return;
    }
    _openInput();
    _countClick(event.timeStamp, local);
    final offset = render.offsetAt(local);
    if (HardwareKeyboard.instance.isShiftPressed) {
      _dragAnchor = TextSelection.collapsed(offset: _code.selection.baseOffset);
      _extendTo(local);
    } else {
      _dragAnchor = _unitAt(offset);
      _code.selection = _dragAnchor!;
    }
  }

  void _onMouseMove(PointerMoveEvent event) {
    if (_dragAnchor == null || event.kind != PointerDeviceKind.mouse) return;
    _dragAt = event.localPosition;
    _extendTo(_dragAt);
    // Keep scrolling while the pointer rests outside the editor.
    final inside = (Offset.zero & _render!.size).contains(_dragAt);
    if (inside) {
      _stopDragScroll();
    } else {
      _dragScroll ??= Timer.periodic(
        const Duration(milliseconds: 60),
        (_) => _extendTo(_dragAt),
      );
    }
  }

  void _stopDragScroll() {
    _dragScroll?.cancel();
    _dragScroll = null;
  }

  void _endDrag(PointerEvent event) {
    _dragAnchor = null;
    _stopDragScroll();
  }

  void _onTouchTap(TapUpDetails details) {
    final local = details.localPosition;
    if (_tapDecoration(local)) return;
    final wasFocused = _focus.hasFocus;
    _focus.requestFocus();
    _openInput();
    _countClick(
      Duration(microseconds: DateTime.now().microsecondsSinceEpoch),
      local,
    );
    final offset = _render!.offsetAt(local);
    final previous = _code.selection;
    final sameSpot =
        wasFocused && previous.isCollapsed && previous.baseOffset == offset;
    _code.selection = _unitAt(offset);
    setState(() => _handles = true);
    if (_clicks > 1 || sameSpot) _showSelectionMenu();
  }

  void _onLongPressStart(LongPressStartDetails details) {
    _focus.requestFocus();
    _openInput();
    _hideMenu();
    HapticFeedback.selectionClick();
    _clicks = 2;
    _dragAnchor = _unitAt(_render!.offsetAt(details.localPosition));
    _code.selection = _dragAnchor!;
  }

  void _onLongPressEnd(LongPressEndDetails details) {
    _dragAnchor = null;
    setState(() => _handles = true);
    _showSelectionMenu();
  }

  // -------------------------------------------------- menu, touch handles

  void _hideMenu() => _menu.remove();

  void _showSelectionMenu() {
    final render = _render!;
    final s = _code.selection;
    final top = render.caretRect(s.start);
    final bottom = render.caretRect(s.end);
    _showMenu(
      render.localToGlobal(top.topCenter),
      render.localToGlobal(bottom.bottomCenter + const Offset(0, 20)),
    );
  }

  void _showMenu(Offset anchor, [Offset? below]) {
    final selected = !_code.selection.isCollapsed;
    ContextMenuButtonItem item(
      ContextMenuButtonType type,
      VoidCallback action,
    ) => ContextMenuButtonItem(
      type: type,
      onPressed: () {
        _hideMenu();
        action();
      },
    );
    final items = [
      if (selected && !widget.readOnly) item(ContextMenuButtonType.cut, _cut),
      if (selected) item(ContextMenuButtonType.copy, _copy),
      if (!widget.readOnly) item(ContextMenuButtonType.paste, _paste),
      item(ContextMenuButtonType.selectAll, _code.selectAll),
    ];
    _menu.show(
      context: context,
      contextMenuBuilder:
          (_) => TapRegion(
            groupId: this,
            child: AdaptiveTextSelectionToolbar.buttonItems(
              anchors: TextSelectionToolbarAnchors(
                primaryAnchor: anchor,
                secondaryAnchor: below,
              ),
              buttonItems: items,
            ),
          ),
    );
  }

  Widget _handle(TextSelectionHandleType type) {
    final render = _render;
    if (render == null) return const SizedBox.shrink();
    final s = _code.selection;
    final isStart = type == TextSelectionHandleType.left;
    final caret = render.caretRect(isStart ? s.start : s.end);
    final visible = (Offset.zero & render.size).inflate(2);
    if (!visible.contains(caret.center)) return const SizedBox.shrink();
    final controls =
        defaultTargetPlatform == TargetPlatform.iOS
            ? cupertinoTextSelectionHandleControls
            : materialTextSelectionHandleControls;
    final height = render.rowHeight;
    final position = caret.bottomLeft - controls.getHandleAnchor(type, height);
    return Positioned(
      key: ValueKey(type),
      left: position.dx,
      top: position.dy,
      child: GestureDetector(
        // Opaque, so that dragging a handle never scrolls the text.
        behavior: HitTestBehavior.opaque,
        onPanStart: (d) {
          _hideMenu();
          final end = isStart ? _code.selection.start : _code.selection.end;
          _handleGrab =
              render.caretRect(end).center -
              render.globalToLocal(d.globalPosition);
        },
        onPanUpdate: (d) {
          final offset = render.offsetAt(
            render.globalToLocal(d.globalPosition) + _handleGrab,
          );
          final now = _code.selection;
          if (type == TextSelectionHandleType.collapsed) {
            _code.selection = TextSelection.collapsed(offset: offset);
          } else if (isStart && offset < now.end) {
            _code.selection = TextSelection(
              baseOffset: now.end,
              extentOffset: offset,
            );
          } else if (!isStart && offset > now.start) {
            _code.selection = TextSelection(
              baseOffset: now.start,
              extentOffset: offset,
            );
          }
        },
        onPanEnd: (_) => _showSelectionMenu(),
        child: controls.buildHandle(context, type, height),
      ),
    );
  }

  /// Our context menu replaces the browser's one while hovering the editor.
  void _takeBrowserMenu() {
    if (kIsWeb && BrowserContextMenu.enabled) {
      _tookBrowserMenu = true;
      BrowserContextMenu.disableContextMenu();
    }
  }

  void _restoreBrowserMenu() {
    if (!_tookBrowserMenu) return;
    _tookBrowserMenu = false;
    BrowserContextMenu.enableContextMenu();
  }

  // ---------------------------------------------------------------- build

  Widget _buildViewport(ViewportOffset vertical, ViewportOffset horizontal) {
    return MouseRegion(
      cursor: _overGutter ? SystemMouseCursors.click : SystemMouseCursors.text,
      onEnter: (_) => _takeBrowserMenu(),
      onExit: (_) => _restoreBrowserMenu(),
      onHover: (event) {
        final over = event.localPosition.dx < (_render?.gutterWidth ?? 0);
        if (over != _overGutter) setState(() => _overGutter = over);
      },
      child: GestureDetector(
        supportedDevices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
          PointerDeviceKind.invertedStylus,
          PointerDeviceKind.unknown,
        },
        onTapUp: _onTouchTap,
        onLongPressStart: _onLongPressStart,
        onLongPressMoveUpdate: (d) => _extendTo(d.localPosition),
        onLongPressEnd: _onLongPressEnd,
        child: Listener(
          onPointerDown: _onMouseDown,
          onPointerMove: _onMouseMove,
          onPointerUp: _endDrag,
          onPointerCancel: _endDrag,
          child: JsonCodeViewport(
            key: _viewport,
            controller: _code,
            theme: widget.theme,
            errors: widget.errors,
            vertical: vertical,
            horizontal: horizontal,
            cursorVisible: _cursorVisible,
            textScaler: MediaQuery.textScalerOf(context),
            wordWrap: widget.wordWrap,
            showLineNumbers: widget.showLineNumbers,
            readOnly: widget.readOnly,
            focused: _focus.hasFocus,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return TapRegion(
      groupId: this,
      onTapOutside: (_) => _hideMenu(),
      child: Focus(
        focusNode: _focus,
        onKeyEvent: _onKey,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Scrollable(
              controller: _vertical,
              viewportBuilder:
                  (_, vertical) => Scrollbar(
                    controller: _horizontal,
                    child: Scrollable(
                      controller: _horizontal,
                      axisDirection: AxisDirection.right,
                      viewportBuilder:
                          (_, horizontal) =>
                              _buildViewport(vertical, horizontal),
                    ),
                  ),
            ),
            if (_handles && _focus.hasFocus)
              ListenableBuilder(
                listenable: Listenable.merge([_code, _vertical, _horizontal]),
                builder:
                    (_, _) => Stack(
                      children: [
                        if (_code.selection.isCollapsed) ...[
                          if (!widget.readOnly)
                            _handle(TextSelectionHandleType.collapsed),
                        ] else ...[
                          _handle(TextSelectionHandleType.left),
                          _handle(TextSelectionHandleType.right),
                        ],
                      ],
                    ),
              ),
          ],
        ),
      ),
    );
  }
}
