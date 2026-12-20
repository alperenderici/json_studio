## 0.2.3

- Cmd+F (macOS, iOS) or Ctrl+F (elsewhere) now also works in the tree view,
  and keeps working after the search bar is closed.
- Opening the search searches for the selected text; pressing the shortcut
  again selects the query.
- Text view: copying or cutting a folded block includes its hidden lines.
- Text view: clicking the line number of a folded block no longer unfolds it.

## 0.2.2

- Tree view: the inline key and value editors are much taller. On desktop and
  web they were only as tall as their text.
- The default `JsonStudioTheme.rowHeight` is now 34 (was 30).

## 0.2.1

- Documentation: removed references to other packages, added a funding link.

## 0.2.0

- The text view now uses its own JSON editor, so the package depends on
  nothing but Flutter.
- Only the visible rows are laid out; minified documents are split into rows so
  that they stay responsive.
- Folding, search and match counts are computed synchronously.
- New: the brackets around the caret are highlighted.
- **Breaking** (advanced use only): `JsonStudioController.code` is now a
  `JsonCodeController`, and `JsonStudioController.find` was removed. Use
  `openSearch`, `setQuery`, `nextMatch` and `previousMatch`.

## 0.1.0

Initial release.

- Tree view: expand/collapse, inline editing of keys and values, add, delete,
  duplicate, reorder, change type, copy path/value, type badges, child counts
  and collapsed previews.
- Text view: JSON syntax highlighting, line numbers,
  code folding, bracket auto-close, undo/redo.
- Error marks: every unclosed, unexpected or mismatched bracket is underlined
  in the text, flagged in the gutter and listed in the status bar; syntax errors
  (trailing/missing commas, single quotes, comments, bad numbers, ...) are
  reported with an exact line and column on every platform, including web.
- Search in both views: plain text, case sensitive, regular expressions,
  next/previous match, match counter.
- `JsonStudioController` for format, minify, sort keys, fold/expand all, undo,
  redo, search and programmatic edits.
- Light/dark theming derived from `ThemeData`, fully customizable via
  `JsonStudioTheme`.
- Localizable UI (`JsonStudioLabels`, Turkish preset included).
