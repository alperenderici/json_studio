import 'package:flutter/material.dart';
import 'package:json_studio/json_studio.dart';

void main() => runApp(const ExampleApp());

const _sample = '''
{
  "name": "json_studio",
  "version": "0.1.0",
  "author": {
    "name": "Ali Alperen Derici",
    "website": "https://alialperenderici.dev"
  },
  "features": ["tree view", "text view", "search", "code folding", "error marks"],
  "stats": { "stars": 128, "ratio": 0.97, "stable": true, "deprecated": null },
  "matrix": [[1, 2, 3], [4, 5, 6]],
  "release notes": "Supports \\"Flutter Web\\"\\nand every other platform."
}
''';

const _broken = '''
{
  "name": "broken",
  "items": [1, 2, 3,
  "nested": { "a": 1, },
  "oops": [10, 20}
}
''';

class ExampleApp extends StatefulWidget {
  const ExampleApp({super.key});

  @override
  State<ExampleApp> createState() => _ExampleAppState();
}

class _ExampleAppState extends State<ExampleApp> {
  ThemeMode _mode = switch (Uri.base.queryParameters['theme']) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };
  bool _turkish = false;
  // Handy for demos/screenshots: ?sample=broken&mode=text&theme=light&q=flutter
  static final Map<String, String> _query = Uri.base.queryParameters;
  late final JsonStudioController _controller = JsonStudioController(
    json: _query['sample'] == 'broken' ? _broken : _sample,
    mode: _query['mode'] == 'text' ? JsonStudioMode.text : JsonStudioMode.tree,
  );
  String _status = 'Valid';

  @override
  void initState() {
    super.initState();
    final q = _query['q'];
    if (q != null) {
      _controller.openSearch();
      _controller.setQuery(q);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'json_studio example',
      themeMode: _mode,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF4F46E5),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: const Color(0xFF8C9EFF),
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: Builder(
        builder:
            (context) => Scaffold(
              appBar: AppBar(
                title: const Text('json_studio'),
                actions: [
                  TextButton(
                    onPressed: () => _controller.setText(_sample),
                    child: const Text('Valid sample'),
                  ),
                  TextButton(
                    onPressed: () {
                      _controller.setText(_broken);
                      _controller.setMode(JsonStudioMode.text);
                    },
                    child: const Text('Broken sample'),
                  ),
                  IconButton(
                    tooltip: 'Türkçe / English',
                    onPressed: () => setState(() => _turkish = !_turkish),
                    icon: const Icon(Icons.translate),
                  ),
                  IconButton(
                    tooltip: 'Toggle theme',
                    onPressed:
                        () => setState(
                          () =>
                              _mode =
                                  Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? ThemeMode.light
                                      : ThemeMode.dark,
                        ),
                    icon: const Icon(Icons.brightness_6_outlined),
                  ),
                ],
              ),
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Expanded(
                      child: JsonStudio(
                        controller: _controller,
                        labels:
                            _turkish
                                ? const JsonStudioLabels.turkish()
                                : const JsonStudioLabels(),
                        onChanged:
                            (value) => setState(
                              () => _status = 'Valid · ${value.runtimeType}',
                            ),
                        onErrorsChanged:
                            (errors) => setState(
                              () =>
                                  _status =
                                      errors.isEmpty
                                          ? 'Valid'
                                          : '${errors.length} error(s)',
                            ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text('onChanged / onErrorsChanged → $_status'),
                    ),
                  ],
                ),
              ),
            ),
      ),
    );
  }
}
