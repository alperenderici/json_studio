<h1 align="center">json_studio</h1>

<p align="center">
  A modern, fast JSON editor for Flutter.<br/>
  <b>Tree view</b> and <b>text view</b>, search, code folding and precise bracket error marks.<br/>
  Works on <b>Web</b>, Android, iOS, macOS, Windows and Linux.
</p>

<p align="center">
  <a href="https://github.com/alperenderici/json_studio/actions/workflows/ci.yml"><img src="https://github.com/alperenderici/json_studio/actions/workflows/ci.yml/badge.svg" alt="CI"/></a>
  <a href="https://github.com/alperenderici/json_studio/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="License: MIT"/></a>
  <img src="https://img.shields.io/badge/platforms-web%20%7C%20android%20%7C%20ios%20%7C%20macos%20%7C%20windows%20%7C%20linux-4F46E5" alt="Platforms"/>
  <a href="https://alialperenderici.dev"><img src="https://img.shields.io/badge/by-alialperenderici.dev-111827" alt="alialperenderici.dev"/></a>
</p>

<p align="center">
  <b><a href="https://alperenderici.github.io/json_studio/">▶ Try the live demo</a></b>
  &nbsp;·&nbsp;
  <a href="https://alperenderici.github.io/json_studio/?mode=text&sample=broken">see the error marks</a>
  &nbsp;·&nbsp;
  <a href="https://alperenderici.github.io/json_studio/?theme=dark&q=flutter">dark + search</a>
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/alperenderici/json_studio/main/screenshots/tree_light_search.png" alt="Tree view" width="49%"/>
  <img src="https://raw.githubusercontent.com/alperenderici/json_studio/main/screenshots/text_broken.png" alt="Text view with error marks" width="49%"/>
</p>
<p align="center">
  <img src="https://raw.githubusercontent.com/alperenderici/json_studio/main/screenshots/tree_dark.png" alt="Dark tree view" width="49%"/>
  <img src="https://raw.githubusercontent.com/alperenderici/json_studio/main/screenshots/text_dark_search.png" alt="Dark text view with search" width="49%"/>
</p>

## Live demo

The [live demo](https://alperenderici.github.io/json_studio/) is the
[`example/`](example) app compiled for the web. Try this: switch to **Text**,
press **Broken sample** to see the unclosed and mismatched brackets underlined,
click an error in the status bar to jump to it, then press `Ctrl/⌘ + F`.
It is deployed automatically from `main`.

Run it locally:

```bash
cd example
flutter run -d chrome
```

## Why json_studio?

Editing configuration JSON in a back-office or admin panel usually means a plain
text box or a tree widget with no way to find things. `json_studio` gives you
both in one widget, with the features you actually miss:

| | |
|---|---|
| 🌳 **Tree view** | Collapse/expand any block, edit keys and values inline, add / delete / duplicate / reorder, change a node's type, copy its path or value. Virtualized, so large documents stay smooth. |
| 📝 **Text view** | A real code editor (built on [`re_editor`](https://pub.dev/packages/re_editor)): syntax highlighting, line numbers, **code folding**, auto-closing brackets, undo/redo. |
| 🔎 **Search in both views** | Keys and values, case sensitive, **regular expressions**, next/previous match, match counter. `Ctrl/⌘ + F`, `F3`. |
| 🚨 **Precise error marks** | Every unclosed, unexpected or mismatched bracket is underlined in the text, flagged in the gutter and listed in the status bar. Click an error to jump to it. |
| ⚡ **Reliable on Web** | Error positions come from the package's own parser, not from `jsonDecode` (whose `FormatException.offset` is not available when compiled with dart2js). |
| 🎨 **Modern UI** | Light and dark themes derived from your `ThemeData`, fully customizable. Responsive toolbar. |
| 🌍 **Localizable** | All texts live in `JsonStudioLabels` (Turkish preset included). |

## Getting started

```yaml
dependencies:
  json_studio: ^0.1.0
```

```dart
import 'package:json_studio/json_studio.dart';

SizedBox(
  height: 480,
  child: JsonStudio(
    json: '{"name": "Alperen", "tags": ["flutter", "dart"]}',
    onChanged: (value) => debugPrint('valid JSON: $value'),
  ),
)
```

`JsonStudio` fills the space it is given, so put it in a `SizedBox`, `Expanded`
or a dialog with a bounded height.

`json` accepts either a JSON **text** (`String`) or an already decoded value
(`Map`, `List`, ...). `onChanged` receives the decoded value and is only called
when the document is **valid**.

## Using a controller

Create a `JsonStudioController` when you want to drive the editor from outside:

```dart
class _MyState extends State<MyWidget> {
  late final controller = JsonStudioController(json: initialJson);

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(children: [
          TextButton(onPressed: controller.format, child: const Text('Format')),
          TextButton(onPressed: controller.minify, child: const Text('Minify')),
          TextButton(
            onPressed: () => controller.setMode(JsonStudioMode.text),
            child: const Text('Text'),
          ),
          TextButton(
            // Only save when the document is valid.
            onPressed: controller.isValid ? () => save(controller.value) : null,
            child: const Text('Save'),
          ),
        ]),
        Expanded(child: JsonStudio(controller: controller)),
      ],
    );
  }
}
```

| Member | Description |
|---|---|
| `value` | Last valid decoded value (`Map`, `List`, ...). |
| `text` | Current text exactly as typed. |
| `isValid` / `isEmpty` / `diagnostics` | Validity and the list of `JsonDiagnostic` (message, line, column). |
| `setText(String)` / `setJson(Object?)` | Replace the whole document, e.g. after loading from a server. |
| `format()` / `minify()` / `sortKeys()` | Transform a valid document. |
| `setMode(JsonStudioMode)` / `toggleMode()` | Switch between tree and text. |
| `expandAll()` / `collapseAll()` | Expand/collapse the tree, or unfold/fold the text. |
| `openSearch()` / `setQuery(String)` / `nextMatch()` | Drive the search from code. |
| `undo()` / `redo()` | History. |
| `updateValue` / `renameKey` / `addChild` / `removeAt` / `duplicate` / `moveUp` / `moveDown` / `changeType` | Programmatic tree edits, addressed by `JsonPath`. |
| `goToDiagnostic(JsonDiagnostic)` | Jump to an error in the text view. |

## Callbacks

```dart
JsonStudio(
  json: text,
  onChanged: (value) {},        // valid documents only, decoded value
  onTextChanged: (text) {},     // every change, valid or not
  onErrorsChanged: (errors) {}, // empty list = valid
)
```

## Options

```dart
JsonStudio(
  json: text,
  mode: JsonStudioMode.tree,      // initial view
  readOnly: false,
  showToolbar: true,
  showStatusBar: true,
  enableMoreOptions: true,        // Format / Minify / Sort keys in the menu
  showLineNumbers: true,
  wordWrap: false,
  indent: 2,
  initialExpandDepth: 1,
  themeColor: Colors.indigo,      // accent color (or pass a full `theme:`)
  labels: const JsonStudioLabels.turkish(),
  toolbarActions: [IconButton(onPressed: save, icon: const Icon(Icons.check))],
)
```

## Theming

By default the editor follows `Theme.of(context)` (light or dark) and uses
`colorScheme.primary` as the accent. For full control:

```dart
JsonStudio(
  json: text,
  theme: JsonStudioTheme.dark(accent: Colors.tealAccent).copyWith(
    radius: 16,
    fontFamily: 'JetBrains Mono',
    keyColor: Colors.lightBlueAccent,
  ),
)
```

## Localization

```dart
JsonStudio(labels: const JsonStudioLabels.turkish())

// or override single strings
JsonStudio(labels: const JsonStudioLabels(tree: 'Baum', text: 'Text'))
```

## Migrating from `json_editor_flutter`

The most common parameters have the same names, so for many apps it is a
drop-in replacement:

```dart
// before
JsonEditor(
  json: initialJsonString,
  onChanged: (value) => ...,
  enableMoreOptions: true,
  themeColor: Theme.of(context).colorScheme.primary,
)

// after
JsonStudio(
  json: initialJsonString,
  onChanged: (value) => ...,
  enableMoreOptions: true,
  themeColor: Theme.of(context).colorScheme.primary,
)
```

Unlike `json_editor_flutter`, invalid text never throws: `onChanged` simply is
not called until the document is valid again, and `onErrorsChanged` tells you
what is wrong.

## Flutter Web notes

* Everything is pure Dart/Flutter; the package builds with both the JS and the
  WebAssembly (`--wasm`) compilers.
* For the crispest text, a monospace font such as *JetBrains Mono* is used when
  installed; otherwise the platform monospace font is used. Bundle your own and
  pass `JsonStudioTheme(fontFamily: ...)` for identical rendering everywhere.
* Numbers are Dart `num`: on the web integers above 2^53 lose precision (a
  JavaScript limitation), and `1.0` is printed as `1`. This only matters if
  you edit such values in the **tree**; the text view never rewrites your text.

## Limitations

* Besides **all** bracket problems, only the **first** syntax error is
  reported at a time (fix it and the next one appears).
* Editing in the tree re-formats the document with the configured `indent`
  (key order is preserved).
* While the text is invalid the tree keeps showing the last valid version,
  read-only, with a banner linking to the error.

## Roadmap

* Side-by-side tree + text layout
* Bracket-pair highlighting at the cursor
* JSON Schema validation
* Diff view

Ideas and pull requests are welcome — please
[open an issue](https://github.com/alperenderici/json_studio/issues).

## Türkçe özet

`json_studio`, Flutter için (Web dahil tüm platformlarda çalışan) modern bir JSON
editörüdür. **Ağaç** ve **metin** görünümü, her iki görünümde arama (regex
dahil), blokları katlama/açma, hatalı veya eksik parantezlerin kırmızı
işaretlenmesi ve Türkçe arayüz desteği (`JsonStudioLabels.turkish()`) sunar.

```dart
JsonStudio(
  json: jsonMetni,
  labels: const JsonStudioLabels.turkish(),
  onChanged: (deger) => print(deger), // yalnızca geçerli JSON'da çağrılır
)
```

---

## Author

Built with care by **Ali Alperen Derici**.

* 🌐 Website: [alialperenderici.dev](https://alialperenderici.dev)
* 🐙 GitHub: [@alperenderici](https://github.com/alperenderici)

If `json_studio` saves you time, a ⭐ on
[GitHub](https://github.com/alperenderici/json_studio) and a like on pub.dev
mean a lot. Need a Flutter app or admin panel built? Get in touch via
[alialperenderici.dev](https://alialperenderici.dev).

## License

MIT — see [LICENSE](LICENSE).

Text editing is powered by [`re_editor`](https://pub.dev/packages/re_editor)
and [`re_highlight`](https://pub.dev/packages/re_highlight) (MIT).
