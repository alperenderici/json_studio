// Not part of the regular suite (run manually):
//   flutter test tool/visual_snapshots.dart --update-goldens
// Renders the editor with real fonts to PNG files for visual inspection.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:json_studio/json_studio.dart';

const _fonts =
    '/Volumes/ExternalPortableSSD/Development/Flutter/puro/envs/stable/flutter/bin/cache/artifacts/material_fonts';

Future<void> _load(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    loader.addFont(
      Future.value(
        ByteData.view(Uint8List.fromList(File(p).readAsBytesSync()).buffer),
      ),
    );
  }
  await loader.load();
}

const _broken = '''
{
  "name": "broken",
  "items": [1, 2, 3,
  "nested": { "a": 1, },
  "oops": [10, 20}
}
''';

const _ok = '''
{
  "name": "json_studio",
  "author": { "name": "Ali Alperen Derici", "website": "https://alialperenderici.dev" },
  "features": ["tree view", "text view", "search"],
  "stats": { "stars": 128, "ratio": 0.97, "stable": true, "deprecated": null }
}
''';

void main() {
  setUpAll(() async {
    await _load('Roboto', [
      '$_fonts/Roboto-Regular.ttf',
      '$_fonts/Roboto-Medium.ttf',
      '$_fonts/Roboto-Bold.ttf',
    ]);
    await _load('MaterialIcons', ['$_fonts/MaterialIcons-Regular.otf']);
    await _load('Courier New', [
      '/System/Library/Fonts/Supplemental/Courier New.ttf',
      '/System/Library/Fonts/Supplemental/Courier New Bold.ttf',
    ]);
  });

  Future<void> shoot(
    WidgetTester tester,
    String name,
    JsonStudioController c, {
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = const Size(1100, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('shot'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            brightness: brightness,
            fontFamily: 'Roboto',
            useMaterial3: true,
          ),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(12),
              child: JsonStudio(
                controller: c,
                theme: (brightness == Brightness.dark
                        ? JsonStudioTheme.dark()
                        : JsonStudioTheme.light())
                    .copyWith(fontFamily: 'Courier New'),
              ),
            ),
          ),
        ),
      ),
    );
    // Let the highlight / chunk isolates deliver their results.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await expectLater(
      find.byKey(const ValueKey('shot')),
      matchesGoldenFile('../screenshots/$name.png'),
    );
  }

  testWidgets('text broken', (tester) async {
    final c = JsonStudioController(json: _broken, mode: JsonStudioMode.text);
    addTearDown(c.dispose);
    await shoot(tester, 'text_broken', c);
  });

  testWidgets('text valid dark with search', (tester) async {
    final c = JsonStudioController(json: _ok, mode: JsonStudioMode.text);
    addTearDown(c.dispose);
    c.openSearch();
    c.setQuery('name');
    await shoot(tester, 'text_dark_search', c, brightness: Brightness.dark);
  });

  testWidgets('tree dark', (tester) async {
    final c = JsonStudioController(json: _ok, initialExpandDepth: 2);
    addTearDown(c.dispose);
    await shoot(tester, 'tree_dark', c, brightness: Brightness.dark);
  });

  testWidgets('tree light search', (tester) async {
    final c = JsonStudioController(json: _ok, initialExpandDepth: 2);
    addTearDown(c.dispose);
    c.openSearch();
    c.setQuery('a');
    await shoot(tester, 'tree_light_search', c);
  });
}
