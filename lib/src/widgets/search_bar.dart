import 'package:flutter/material.dart';

import 'json_studio_scope.dart';

/// Search field shared by the tree and the text view.
class JsonSearchBar extends StatefulWidget {
  const JsonSearchBar({super.key});

  @override
  State<JsonSearchBar> createState() => _JsonSearchBarState();
}

class _JsonSearchBarState extends State<JsonSearchBar> {
  late final TextEditingController _text;
  int _openTick = -1;

  @override
  void initState() {
    super.initState();
    _text = TextEditingController();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = JsonStudioScope.of(context);
    final c = scope.controller;
    final t = scope.theme;
    final l = scope.labels;

    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        if (_text.text != c.query) {
          _text.value = TextEditingValue(
            text: c.query,
            selection: TextSelection.collapsed(offset: c.query.length),
          );
        }
        if (c.searchOpenTick != _openTick) {
          _openTick = c.searchOpenTick;
          // Opening again selects the text, so typing replaces it.
          _text.selection = TextSelection(
            baseOffset: 0,
            extentOffset: _text.text.length,
          );
        }
        final hasQuery = c.query.isNotEmpty;
        final String status;
        Color? statusColor;
        if (!hasQuery) {
          status = '';
        } else if (c.regexInvalid) {
          status = l.invalidRegex;
          statusColor = t.errorColor;
        } else if (c.matchCount == 0) {
          status = l.noResults;
          statusColor = t.errorColor;
        } else {
          status = '${c.activeMatchNumber}/${c.matchCount}';
        }

        return Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          decoration: BoxDecoration(
            color: t.background,
            border: Border(bottom: BorderSide(color: t.border)),
          ),
          child: Row(
            children: [
              Icon(Icons.search_rounded, size: 18, color: t.mutedText),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _text,
                  focusNode: c.searchFocus,
                  style: TextStyle(color: t.text, fontSize: 13.5),
                  cursorColor: t.accent,
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    hintText: l.searchHint,
                    hintStyle: TextStyle(color: t.mutedText, fontSize: 13.5),
                  ),
                  onChanged: c.setQuery,
                  onSubmitted: (_) {
                    c.nextMatch();
                    c.searchFocus.requestFocus();
                  },
                ),
              ),
              if (status.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    status,
                    style: TextStyle(
                      fontSize: 12,
                      color: statusColor ?? t.mutedText,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              _ToggleChip(
                label: 'Aa',
                tooltip: l.caseSensitive,
                active: c.caseSensitive,
                color: t.accent,
                muted: t.mutedText,
                fontFamilyFallback: t.fontFamilyFallback,
                onTap: c.toggleCaseSensitive,
              ),
              _ToggleChip(
                label: '.*',
                tooltip: l.regex,
                active: c.useRegex,
                color: t.accent,
                muted: t.mutedText,
                fontFamilyFallback: t.fontFamilyFallback,
                onTap: c.toggleRegex,
              ),
              IconButton(
                tooltip: l.previousMatch,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                color: t.mutedText,
                onPressed: c.matchCount == 0 ? null : c.previousMatch,
                icon: const Icon(Icons.keyboard_arrow_up_rounded),
              ),
              IconButton(
                tooltip: l.nextMatch,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                color: t.mutedText,
                onPressed: c.matchCount == 0 ? null : c.nextMatch,
                icon: const Icon(Icons.keyboard_arrow_down_rounded),
              ),
              IconButton(
                tooltip: l.close,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                color: t.mutedText,
                onPressed: c.closeSearch,
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ToggleChip extends StatelessWidget {
  const _ToggleChip({
    required this.label,
    required this.tooltip,
    required this.active,
    required this.color,
    required this.muted,
    required this.fontFamilyFallback,
    required this.onTap,
  });

  final String label;
  final String tooltip;
  final bool active;
  final Color color;
  final Color muted;
  final List<String> fontFamilyFallback;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
          decoration: BoxDecoration(
            color: active ? color.withValues(alpha: 0.16) : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: active ? color.withValues(alpha: 0.5) : Colors.transparent,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: active ? color : muted,
              fontFamilyFallback: fontFamilyFallback,
            ),
          ),
        ),
      ),
    );
  }
}
