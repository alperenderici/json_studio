import 'package:flutter/material.dart';

import '../json_studio_controller.dart';
import '../theme/json_studio_theme.dart';
import 'json_studio_scope.dart';

/// Top bar: view switch, search, folding, undo/redo and format actions.
class JsonToolbar extends StatelessWidget {
  const JsonToolbar({
    super.key,
    this.enableMoreOptions = true,
    this.actions = const [],
  });

  final bool enableMoreOptions;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final scope = JsonStudioScope.of(context);
    final c = scope.controller;
    final t = scope.theme;
    final l = scope.labels;

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 560;
        return ListenableBuilder(
          listenable: c,
          builder: (context, _) {
            final canTransform = c.isValid && !scope.readOnly;
            final canHistory = !scope.readOnly;

            Widget icon(
              IconData data,
              String tooltip,
              VoidCallback? onTap, {
              bool active = false,
            }) {
              return IconButton(
                tooltip: tooltip,
                onPressed: onTap,
                iconSize: 19,
                visualDensity: VisualDensity.compact,
                color: active ? t.accent : t.mutedText,
                disabledColor: t.mutedText.withValues(alpha: 0.35),
                style: IconButton.styleFrom(
                  backgroundColor:
                      active ? t.accent.withValues(alpha: 0.12) : null,
                ),
                icon: Icon(data),
              );
            }

            final menuEntries = <_MenuEntry>[
              if (compact) ...[
                _MenuEntry(
                  'expand',
                  l.expandAll,
                  Icons.unfold_more_rounded,
                  true,
                ),
                _MenuEntry(
                  'collapse',
                  l.collapseAll,
                  Icons.unfold_less_rounded,
                  true,
                ),
                _MenuEntry(
                  'undo',
                  l.undo,
                  Icons.undo_rounded,
                  canHistory && c.canUndo,
                ),
                _MenuEntry(
                  'redo',
                  l.redo,
                  Icons.redo_rounded,
                  canHistory && c.canRedo,
                ),
              ],
              if (enableMoreOptions) ...[
                _MenuEntry(
                  'format',
                  l.format,
                  Icons.format_align_left_rounded,
                  canTransform,
                ),
                _MenuEntry(
                  'minify',
                  l.minify,
                  Icons.compress_rounded,
                  canTransform,
                ),
                _MenuEntry(
                  'sort',
                  l.sortKeys,
                  Icons.sort_by_alpha_rounded,
                  canTransform,
                ),
              ],
              _MenuEntry('copy', l.copy, Icons.content_copy_rounded, true),
            ];

            return Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: t.surface,
                border: Border(bottom: BorderSide(color: t.border)),
              ),
              child: Row(
                children: [
                  _ModeSwitch(compact: compact),
                  const SizedBox(width: 6),
                  icon(
                    Icons.search_rounded,
                    '${l.search} (Ctrl/⌘ F)',
                    c.searchVisible ? c.closeSearch : c.openSearch,
                    active: c.searchVisible,
                  ),
                  if (!compact) ...[
                    _divider(t),
                    icon(Icons.unfold_more_rounded, l.expandAll, c.expandAll),
                    icon(
                      Icons.unfold_less_rounded,
                      l.collapseAll,
                      c.collapseAll,
                    ),
                    _divider(t),
                    icon(
                      Icons.undo_rounded,
                      l.undo,
                      canHistory && c.canUndo ? c.undo : null,
                    ),
                    icon(
                      Icons.redo_rounded,
                      l.redo,
                      canHistory && c.canRedo ? c.redo : null,
                    ),
                  ],
                  const Spacer(),
                  ...actions,
                  PopupMenuButton<String>(
                    tooltip: l.more,
                    color: t.surface,
                    icon: Icon(
                      Icons.more_vert_rounded,
                      size: 20,
                      color: t.mutedText,
                    ),
                    padding: EdgeInsets.zero,
                    onSelected: (v) => _onMenu(v, c, context, l.copied),
                    itemBuilder:
                        (_) => [
                          for (final e in menuEntries)
                            PopupMenuItem<String>(
                              value: e.id,
                              enabled: e.enabled,
                              height: 38,
                              child: Row(
                                children: [
                                  Icon(
                                    e.icon,
                                    size: 18,
                                    color:
                                        e.enabled
                                            ? t.mutedText
                                            : t.mutedText.withValues(
                                              alpha: 0.4,
                                            ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    e.label,
                                    style: TextStyle(
                                      color:
                                          e.enabled
                                              ? t.text
                                              : t.mutedText.withValues(
                                                alpha: 0.5,
                                              ),
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _divider(JsonStudioTheme t) => Container(
    width: 1,
    height: 20,
    margin: const EdgeInsets.symmetric(horizontal: 6),
    color: t.border,
  );

  void _onMenu(
    String id,
    JsonStudioController c,
    BuildContext context,
    String copied,
  ) {
    switch (id) {
      case 'expand':
        c.expandAll();
      case 'collapse':
        c.collapseAll();
      case 'undo':
        c.undo();
      case 'redo':
        c.redo();
      case 'format':
        c.format();
      case 'minify':
        c.minify();
      case 'sort':
        c.sortKeys();
      case 'copy':
        c.copyText();
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(copied),
              duration: const Duration(milliseconds: 1200),
            ),
          );
    }
  }
}

class _MenuEntry {
  const _MenuEntry(this.id, this.label, this.icon, this.enabled);
  final String id;
  final String label;
  final IconData icon;
  final bool enabled;
}

/// Pill-shaped Tree | Text switch.
class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.compact});
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scope = JsonStudioScope.of(context);
    final c = scope.controller;
    final t = scope.theme;
    final l = scope.labels;

    Widget segment(JsonStudioMode mode, IconData icon, String label) {
      final selected = c.mode == mode;
      return Semantics(
        button: true,
        selected: selected,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => c.setMode(mode),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 10 : 12,
              vertical: 6,
            ),
            decoration: BoxDecoration(
              color: selected ? t.background : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              boxShadow:
                  selected
                      ? [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.08),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ]
                      : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17, color: selected ? t.accent : t.mutedText),
                if (!compact) ...[
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: selected ? t.text : t.mutedText,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: t.border.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          segment(JsonStudioMode.tree, Icons.account_tree_outlined, l.tree),
          segment(JsonStudioMode.text, Icons.data_object_rounded, l.text),
        ],
      ),
    );
  }
}
