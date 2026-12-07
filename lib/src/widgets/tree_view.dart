import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/json_edit.dart';
import '../core/json_path.dart';
import '../core/json_tree.dart';
import '../json_studio_controller.dart';
import '../json_studio_labels.dart';
import '../theme/json_studio_theme.dart';
import 'json_studio_scope.dart';

/// Interactive, virtualized tree of the document.
class JsonTreeView extends StatefulWidget {
  const JsonTreeView({super.key});

  @override
  State<JsonTreeView> createState() => _JsonTreeViewState();
}

class _JsonTreeViewState extends State<JsonTreeView> {
  final ScrollController _scroll = ScrollController();
  int _handledFocusTick = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToFocus(JsonStudioController c, double rowHeight) {
    if (c.focusTick == _handledFocusTick) return;
    _handledFocusTick = c.focusTick;
    final path = c.focusPath;
    if (path == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final index = c.rows.indexWhere((r) => r.path == path);
      if (index < 0) return;
      final top = index * rowHeight;
      final position = _scroll.position;
      final viewport = position.viewportDimension;
      if (top < position.pixels ||
          top + rowHeight > position.pixels + viewport) {
        final target = (top - viewport / 2 + rowHeight / 2).clamp(
          0.0,
          position.maxScrollExtent,
        );
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scope = JsonStudioScope.of(context);
    final c = scope.controller;
    final theme = scope.theme;
    final labels = scope.labels;

    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        if (c.value == null) {
          return _EmptyState(scope: scope);
        }
        final rows = c.rows;
        final pattern = c.buildSearchPattern();
        final editable = !scope.readOnly && c.canEditTree;
        _scrollToFocus(c, theme.rowHeight);

        return Column(
          children: [
            if (c.isTreeStale)
              _StaleBanner(
                message: c.firstError!.message,
                location: c.firstError!.location,
                labels: labels,
                theme: theme,
                onShow: () => c.goToDiagnostic(c.firstError!),
              ),
            Expanded(
              child: Opacity(
                opacity: c.isTreeStale ? 0.55 : 1,
                child: Scrollbar(
                  controller: _scroll,
                  child: ListView.builder(
                    controller: _scroll,
                    itemExtent: theme.rowHeight,
                    itemCount: rows.length,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    itemBuilder: (context, i) {
                      final row = rows[i];
                      return _TreeRow(
                        key: ValueKey(row.id),
                        row: row,
                        scope: scope,
                        editable: editable,
                        pattern: pattern,
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.scope});
  final JsonStudioScope scope;

  @override
  Widget build(BuildContext context) {
    final theme = scope.theme;
    final labels = scope.labels;
    final c = scope.controller;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.data_object_rounded, size: 40, color: theme.mutedText),
          const SizedBox(height: 12),
          Text(
            labels.emptyDocument,
            style: TextStyle(color: theme.mutedText, fontSize: 14),
          ),
          if (!scope.readOnly) ...[
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => c.startDocument(JsonNodeType.object),
                  child: Text(labels.startObject),
                ),
                OutlinedButton(
                  onPressed: () => c.startDocument(JsonNodeType.array),
                  child: Text(labels.startArray),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _StaleBanner extends StatelessWidget {
  const _StaleBanner({
    required this.message,
    required this.location,
    required this.labels,
    required this.theme,
    required this.onShow,
  });

  final String message;
  final String location;
  final JsonStudioLabels labels;
  final JsonStudioTheme theme;
  final VoidCallback onShow;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: theme.errorColor.withValues(alpha: 0.10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: theme.errorColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${labels.fixErrorsToEdit} — $message ($location)',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: theme.errorColor, fontSize: 12.5),
            ),
          ),
          TextButton(
            onPressed: onShow,
            style: TextButton.styleFrom(
              foregroundColor: theme.errorColor,
              visualDensity: VisualDensity.compact,
            ),
            child: Text(labels.showInText),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------- row

class _TreeRow extends StatefulWidget {
  const _TreeRow({
    super.key,
    required this.row,
    required this.scope,
    required this.editable,
    required this.pattern,
  });

  final JsonTreeRow row;
  final JsonStudioScope scope;
  final bool editable;
  final RegExp? pattern;

  @override
  State<_TreeRow> createState() => _TreeRowState();
}

class _TreeRowState extends State<_TreeRow> {
  bool _hover = false;
  bool _editingKey = false;
  bool _editingValue = false;

  JsonStudioController get _c => widget.scope.controller;
  JsonStudioTheme get _theme => widget.scope.theme;
  JsonStudioLabels get _labels => widget.scope.labels;
  JsonTreeRow get _row => widget.row;

  @override
  void initState() {
    super.initState();
    _checkEditRequest();
  }

  @override
  void didUpdateWidget(covariant _TreeRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    _checkEditRequest();
  }

  void _checkEditRequest() {
    if (_c.editRequestId != _row.id) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final key = _c.takeEditRequest(_row.id);
      if (key == null || !widget.editable) return;
      setState(() {
        if (key && _row.key is String) {
          _editingKey = true;
        } else if (!_row.isContainer) {
          _editingValue = true;
        }
      });
    });
  }

  Color _typeColor(JsonNodeType type) => switch (type) {
    JsonNodeType.object || JsonNodeType.array => _theme.bracketColor,
    JsonNodeType.string => _theme.stringColor,
    JsonNodeType.number => _theme.numberColor,
    JsonNodeType.boolean => _theme.booleanColor,
    JsonNodeType.nullValue => _theme.nullColor,
  };

  String _glyph(JsonNodeType type) => switch (type) {
    JsonNodeType.object => '{}',
    JsonNodeType.array => '[]',
    JsonNodeType.string => 'abc',
    JsonNodeType.number => '#',
    JsonNodeType.boolean => 'T/F',
    JsonNodeType.nullValue => 'nil',
  };

  bool _isMatch(bool inKey) =>
      _c.treeMatchIds.contains('${_row.id}|${inKey ? 'k' : 'v'}');
  bool _isActive(bool inKey) =>
      _c.activeTreeMatchId == '${_row.id}|${inKey ? 'k' : 'v'}';

  List<InlineSpan> _highlight(
    String text,
    TextStyle style, {
    required bool inKey,
  }) {
    final pattern = widget.pattern;
    if (pattern == null || !_isMatch(inKey)) {
      return [TextSpan(text: text, style: style)];
    }
    final bg = _isActive(inKey) ? _theme.activeMatchColor : _theme.matchColor;
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in pattern.allMatches(text)) {
      if (m.end == m.start) continue;
      if (m.start > cursor) {
        spans.add(
          TextSpan(text: text.substring(cursor, m.start), style: style),
        );
      }
      spans.add(
        TextSpan(
          text: text.substring(m.start, m.end),
          style: style.copyWith(backgroundColor: bg),
        ),
      );
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: style));
    }
    return spans.isEmpty ? [TextSpan(text: text, style: style)] : spans;
  }

  // ----------------------------------------------------------- display

  String _displayValue() {
    final v = _row.value;
    if (v is String) {
      final flat = v.replaceAll('\n', '↵').replaceAll('\r', '');
      return '"$flat"';
    }
    return JsonTreeBuilder.scalarText(v);
  }

  String _preview(Object? value, {int budget = 70}) {
    String item(Object? v) {
      if (v is Map) return v.isEmpty ? '{}' : '{…}';
      if (v is List) return v.isEmpty ? '[]' : '[…]';
      if (v is String) {
        return '"${v.length > 18 ? '${v.substring(0, 18)}…' : v}"';
      }
      return JsonTreeBuilder.scalarText(v);
    }

    final buffer = StringBuffer();
    var count = 0;
    if (value is Map) {
      buffer.write('{ ');
      for (final e in value.entries) {
        final piece = '"${e.key}": ${item(e.value)}';
        if (buffer.length + piece.length > budget) {
          buffer.write('…');
          count = -1;
          break;
        }
        if (count > 0) buffer.write(', ');
        buffer.write(piece);
        count++;
      }
      buffer.write(' }');
    } else if (value is List) {
      buffer.write('[ ');
      for (final v in value) {
        final piece = item(v);
        if (buffer.length + piece.length > budget) {
          buffer.write('…');
          count = -1;
          break;
        }
        if (count > 0) buffer.write(', ');
        buffer.write(piece);
        count++;
      }
      buffer.write(' ]');
    }
    return buffer.toString();
  }

  // ------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final theme = _theme;
    final row = _row;
    final selected = _c.selectedPath == row.path;
    final mono = theme.monoStyle;
    final showActions =
        widget.editable &&
        (_hover || selected) &&
        !_editingKey &&
        !_editingValue;

    final keyWidget = _buildKey(mono);
    final valueWidget = _buildValue(mono);

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          _c.select(row.path);
          if (row.isExpandable) _c.toggleExpanded(row.path);
        },
        onSecondaryTapDown:
            widget.editable
                ? (d) => _showMenu(context, d.globalPosition)
                : null,
        onLongPressStart:
            widget.editable
                ? (d) => _showMenu(context, d.globalPosition)
                : null,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color:
                selected
                    ? theme.selectedColor
                    : (_hover ? theme.hoverColor : Colors.transparent),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              SizedBox(
                width: row.depth * theme.indentWidth + 4,
                child: CustomPaint(
                  painter: _GuidePainter(
                    depth: row.depth,
                    indentWidth: theme.indentWidth,
                    color: theme.border,
                  ),
                ),
              ),
              _Chevron(
                row: row,
                theme: theme,
                onTap: () => _c.toggleExpanded(row.path),
              ),
              const SizedBox(width: 2),
              Container(
                width: 22,
                alignment: Alignment.center,
                child: Text(
                  _glyph(row.type),
                  style: TextStyle(
                    fontSize: switch (row.type) {
                      JsonNodeType.string ||
                      JsonNodeType.boolean ||
                      JsonNodeType.nullValue => 9.0,
                      _ => 10.5,
                    },
                    fontWeight: FontWeight.w700,
                    color: _typeColor(row.type).withValues(alpha: 0.9),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Flexible(flex: 0, child: keyWidget),
              if (row.key != null)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    ':',
                    style: mono.copyWith(color: theme.mutedText),
                  ),
                ),
              Expanded(child: valueWidget),
              if (showActions) _buildActions(context),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildKey(TextStyle mono) {
    final row = _row;
    final key = row.key;
    if (key == null) {
      return Text(
        'root',
        style: mono.copyWith(
          color: _theme.mutedText,
          fontStyle: FontStyle.italic,
        ),
      );
    }
    if (key is int) {
      return Text('$key', style: mono.copyWith(color: _theme.mutedText));
    }
    final keyText = key as String;
    if (_editingKey) {
      return SizedBox(
        width: (keyText.length * 8.0 + 40).clamp(80, 260),
        child: _InlineEditor(
          initial: keyText,
          style: mono.copyWith(
            color: _theme.keyColor,
            fontWeight: FontWeight.w600,
          ),
          theme: _theme,
          validate: (v) {
            if (v.isEmpty) return '';
            final parent = readAt(_c.value, row.path.parent);
            if (v != keyText && parent is Map && parent.containsKey(v)) {
              return _labels.keyExists;
            }
            return null;
          },
          onCommit: (v) {
            setState(() => _editingKey = false);
            _c.renameKey(row.path, v);
          },
          onCancel: () => setState(() => _editingKey = false),
        ),
      );
    }
    final style = mono.copyWith(
      color: _theme.keyColor,
      fontWeight: FontWeight.w600,
    );
    return GestureDetector(
      onDoubleTap:
          widget.editable ? () => setState(() => _editingKey = true) : null,
      child: Text.rich(
        TextSpan(children: _highlight(keyText, style, inKey: true)),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _buildValue(TextStyle mono) {
    final row = _row;
    final theme = _theme;
    if (row.isContainer) {
      final isObject = row.type == JsonNodeType.object;
      final badge = isObject ? '{${row.childCount}}' : '[${row.childCount}]';
      return Row(
        children: [
          _Badge(text: badge, theme: theme),
          if (!row.expanded && row.childCount > 0) ...[
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _preview(row.value),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: mono.copyWith(
                  color: theme.mutedText.withValues(alpha: 0.8),
                ),
              ),
            ),
          ] else
            const Spacer(),
        ],
      );
    }

    final color = _typeColor(row.type);
    if (_editingValue) {
      return _buildValueEditor(mono, color);
    }
    final style = mono.copyWith(color: color);
    final text = _displayValue();
    final content = GestureDetector(
      onDoubleTap: widget.editable ? _startValueEdit : null,
      onTap:
          row.type == JsonNodeType.boolean && widget.editable
              ? () {
                _c.select(row.path);
                _c.updateValue(row.path, !(row.value as bool));
              }
              : null,
      child: MouseRegion(
        cursor:
            row.type == JsonNodeType.boolean && widget.editable
                ? SystemMouseCursors.click
                : MouseCursor.defer,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(children: _highlight(text, style, inKey: false)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
    return text.length > 90
        ? Tooltip(
          message: text,
          waitDuration: const Duration(milliseconds: 600),
          child: content,
        )
        : content;
  }

  void _startValueEdit() {
    if (_row.type == JsonNodeType.boolean ||
        _row.type == JsonNodeType.nullValue) {
      return;
    }
    setState(() => _editingValue = true);
  }

  Widget _buildValueEditor(TextStyle mono, Color color) {
    final row = _row;
    final value = row.value;
    final initial =
        value is String
            ? () {
              final encoded = jsonEncode(value);
              return encoded.substring(1, encoded.length - 1);
            }()
            : JsonTreeBuilder.scalarText(value);
    return _InlineEditor(
      initial: initial,
      style: mono.copyWith(color: color),
      theme: _theme,
      validate: (text) {
        if (row.type == JsonNodeType.number &&
            num.tryParse(text.trim()) == null) {
          return _labels.invalidNumber;
        }
        if (row.type == JsonNodeType.string) {
          try {
            jsonDecode('"$text"');
          } on FormatException {
            return 'Invalid escape';
          }
        }
        return null;
      },
      onCommit: (text) {
        setState(() => _editingValue = false);
        if (row.type == JsonNodeType.number) {
          _c.updateValue(row.path, num.parse(text.trim()));
        } else {
          _c.updateValue(row.path, jsonDecode('"$text"'));
        }
      },
      onCancel: () => setState(() => _editingValue = false),
    );
  }

  // ----------------------------------------------------------- actions

  Widget _buildActions(BuildContext context) {
    final row = _row;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (row.isContainer)
          _MiniAction(
            icon: Icons.add_rounded,
            tooltip:
                row.type == JsonNodeType.object
                    ? _labels.addProperty
                    : _labels.addItem,
            color: _theme.mutedText,
            onPressed: (offset) => _showAddMenu(context, offset),
          ),
        _MiniAction(
          icon: Icons.more_horiz_rounded,
          tooltip: _labels.more,
          color: _theme.mutedText,
          onPressed: (offset) => _showMenu(context, offset),
        ),
      ],
    );
  }

  String _typeLabel(JsonNodeType t) => switch (t) {
    JsonNodeType.object => _labels.typeObject,
    JsonNodeType.array => _labels.typeArray,
    JsonNodeType.string => _labels.typeString,
    JsonNodeType.number => _labels.typeNumber,
    JsonNodeType.boolean => _labels.typeBoolean,
    JsonNodeType.nullValue => _labels.typeNull,
  };

  Future<void> _showAddMenu(BuildContext context, Offset position) async {
    final picked = await showMenu<JsonNodeType>(
      context: context,
      position: _menuPosition(context, position),
      color: _theme.surface,
      items: [
        for (final t in JsonNodeType.values)
          PopupMenuItem<JsonNodeType>(
            value: t,
            height: 36,
            child: Text(
              _typeLabel(t),
              style: TextStyle(color: _theme.text, fontSize: 13),
            ),
          ),
      ],
    );
    if (picked == null) return;
    final isObject = _row.type == JsonNodeType.object;
    final value = defaultValueFor(picked);
    final before = readAt(_c.value, _row.path);
    _c.addChild(_row.path, value, key: isObject ? 'key' : null);
    // Find the new child and start editing it.
    final after = readAt(_c.value, _row.path);
    JsonPath? newPath;
    if (after is List) {
      newPath = _row.path.child(after.length - 1);
    } else if (after is Map && before is Map) {
      final newKey = after.keys.cast<String>().firstWhere(
        (k) => !before.containsKey(k),
        orElse: () => '',
      );
      if (newKey.isNotEmpty) newPath = _row.path.child(newKey);
    }
    if (newPath != null) _c.requestEdit(newPath, key: isObject);
  }

  RelativeRect _menuPosition(BuildContext context, Offset position) {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    return RelativeRect.fromRect(
      Rect.fromLTWH(position.dx, position.dy, 0, 0),
      Offset.zero & overlay.size,
    );
  }

  Future<void> _showMenu(BuildContext context, Offset position) async {
    final row = _row;
    final t = _theme;
    PopupMenuItem<String> item(
      String value,
      String label,
      IconData icon, {
      Color? color,
    }) => PopupMenuItem<String>(
      value: value,
      height: 36,
      child: Row(
        children: [
          Icon(icon, size: 17, color: color ?? t.mutedText),
          const SizedBox(width: 10),
          Text(label, style: TextStyle(color: color ?? t.text, fontSize: 13)),
        ],
      ),
    );

    final isRoot = row.path.isRoot;
    final result = await showMenu<String>(
      context: context,
      position: _menuPosition(context, position),
      color: t.surface,
      items: [
        if (!row.isContainer &&
            row.type != JsonNodeType.boolean &&
            row.type != JsonNodeType.nullValue)
          item('edit', _labels.editValue, Icons.edit_outlined),
        if (row.key is String)
          item('rename', _labels.renameKey, Icons.drive_file_rename_outline),
        const PopupMenuDivider(height: 8),
        for (final type in JsonNodeType.values)
          if (type != row.type)
            item(
              'type:${type.name}',
              '${_labels.changeType}: ${_typeLabel(type)}',
              Icons.swap_horiz_rounded,
            ),
        const PopupMenuDivider(height: 8),
        if (!isRoot)
          item('duplicate', _labels.duplicate, Icons.copy_all_outlined),
        if (!isRoot) item('up', _labels.moveUp, Icons.arrow_upward_rounded),
        if (!isRoot)
          item('down', _labels.moveDown, Icons.arrow_downward_rounded),
        const PopupMenuDivider(height: 8),
        item('copyPath', _labels.copyPath, Icons.link_rounded),
        item('copyValue', _labels.copyValue, Icons.content_copy_rounded),
        if (!isRoot) const PopupMenuDivider(height: 8),
        if (!isRoot)
          item(
            'delete',
            _labels.delete,
            Icons.delete_outline_rounded,
            color: t.errorColor,
          ),
      ],
    );
    if (result == null || !mounted) return;
    switch (result) {
      case 'edit':
        _c.select(row.path);
        setState(() => _editingValue = true);
      case 'rename':
        setState(() => _editingKey = true);
      case 'duplicate':
        _c.duplicate(row.path);
      case 'up':
        _c.moveUp(row.path);
      case 'down':
        _c.moveDown(row.path);
      case 'delete':
        _c.removeAt(row.path);
      case 'copyPath':
        await Clipboard.setData(ClipboardData(text: row.path.id));
      case 'copyValue':
        final v = row.value;
        await Clipboard.setData(
          ClipboardData(
            text: v is String ? v : encodeJson(v, indent: _c.indent),
          ),
        );
      default:
        if (result.startsWith('type:')) {
          final type = JsonNodeType.values.byName(result.substring(5));
          _c.changeType(row.path, type);
        }
    }
  }
}

// --------------------------------------------------------------- pieces

class _Chevron extends StatelessWidget {
  const _Chevron({required this.row, required this.theme, required this.onTap});
  final JsonTreeRow row;
  final JsonStudioTheme theme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (!row.isExpandable) return const SizedBox(width: 20);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 20,
        child: AnimatedRotation(
          turns: row.expanded ? 0.25 : 0,
          duration: const Duration(milliseconds: 120),
          child: Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: theme.mutedText,
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.theme});
  final String text;
  final JsonStudioTheme theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: theme.accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          height: 1.2,
          fontWeight: FontWeight.w600,
          color: theme.accent,
          fontFamilyFallback: theme.fontFamilyFallback,
        ),
      ),
    );
  }
}

class _MiniAction extends StatelessWidget {
  const _MiniAction({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final void Function(Offset globalPosition) onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Builder(
        builder: (context) {
          return InkResponse(
            radius: 14,
            onTap: () {
              final box = context.findRenderObject() as RenderBox;
              final origin = box.localToGlobal(Offset(0, box.size.height));
              onPressed(origin);
            },
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(icon, size: 17, color: color),
            ),
          );
        },
      ),
    );
  }
}

class _GuidePainter extends CustomPainter {
  _GuidePainter({
    required this.depth,
    required this.indentWidth,
    required this.color,
  });
  final int depth;
  final double indentWidth;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint =
        Paint()
          ..color = color
          ..strokeWidth = 1;
    for (var i = 1; i <= depth; i++) {
      final x = i * indentWidth - indentWidth / 2 + 4;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_GuidePainter old) =>
      old.depth != depth ||
      old.indentWidth != indentWidth ||
      old.color != color;
}

/// Compact single-line editor used for keys and values.
class _InlineEditor extends StatefulWidget {
  const _InlineEditor({
    required this.initial,
    required this.style,
    required this.theme,
    required this.validate,
    required this.onCommit,
    required this.onCancel,
  });

  final String initial;
  final TextStyle style;
  final JsonStudioTheme theme;

  /// Returns an error message (`''` = silent) or `null` when valid.
  final String? Function(String text) validate;
  final ValueChanged<String> onCommit;
  final VoidCallback onCancel;

  @override
  State<_InlineEditor> createState() => _InlineEditorState();
}

class _InlineEditorState extends State<_InlineEditor> {
  late final TextEditingController _controller;
  late final FocusNode _focus;
  final GlobalKey<TooltipState> _tooltip = GlobalKey<TooltipState>();
  String? _error;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial)
      ..selection = TextSelection(
        baseOffset: 0,
        extentOffset: widget.initial.length,
      );
    _focus = FocusNode()..addListener(_onFocus);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_onFocus)
      ..dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (!_focus.hasFocus && !_done) _submit(fromBlur: true);
  }

  void _submit({bool fromBlur = false}) {
    if (_done) return;
    final text = _controller.text;
    if (text == widget.initial) {
      _done = true;
      widget.onCancel();
      return;
    }
    final error = widget.validate(text);
    if (error != null) {
      if (fromBlur) {
        _done = true;
        widget.onCancel();
      } else {
        setState(() => _error = error);
        if (error.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _tooltip.currentState?.ensureTooltipVisible(),
          );
        }
      }
      return;
    }
    _done = true;
    widget.onCommit(text);
  }

  void _cancel() {
    if (_done) return;
    _done = true;
    widget.onCancel();
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final borderColor =
        _error != null && _error!.isNotEmpty ? theme.errorColor : theme.accent;
    // Fill the row (minus 1px above and below) with the field.
    final textHeight = MediaQuery.textScalerOf(
      context,
    ).scale(widget.style.fontSize ?? theme.fontSize);
    final verticalPadding = math.max(
      0.0,
      (theme.rowHeight - 2 - textHeight) / 2,
    );
    final field = Focus(
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          _cancel();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: TextField(
        controller: _controller,
        focusNode: _focus,
        style: widget.style,
        cursorColor: theme.accent,
        cursorHeight:
            widget.style.fontSize == null ? null : widget.style.fontSize! + 2,
        onSubmitted: (_) => _submit(),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        decoration: InputDecoration(
          isDense: true,
          contentPadding: EdgeInsets.symmetric(
            horizontal: 8,
            vertical: verticalPadding,
          ),
          filled: true,
          fillColor: theme.background,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: BorderSide(color: borderColor),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: BorderSide(color: borderColor),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: BorderSide(color: borderColor, width: 1.5),
          ),
        ),
      ),
    );
    final message = _error;
    return Tooltip(
      key: _tooltip,
      message: message ?? '',
      triggerMode: TooltipTriggerMode.manual,
      child: Center(
        // The compact density of desktop and web would eat the padding and
        // leave the field only as tall as its text.
        child: Theme(
          data: Theme.of(
            context,
          ).copyWith(visualDensity: VisualDensity.standard),
          child: field,
        ),
      ),
    );
  }
}
