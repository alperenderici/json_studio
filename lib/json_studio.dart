/// A modern JSON editor for Flutter with tree and text views, search,
/// code folding and precise error marks. Works on every platform, including
/// Flutter Web.
library;

export 'src/core/json_diagnostic.dart' show JsonDiagnostic, JsonDiagnosticKind;
export 'src/core/json_edit.dart' show JsonNodeType, encodeJson, sortKeysDeep;
export 'src/core/json_parser.dart' show JsonParseResult, parseJson;
export 'src/core/json_path.dart' show JsonPath;
export 'src/editor/json_code_controller.dart' show JsonCodeController;
export 'src/json_studio.dart' show JsonStudio;
export 'src/json_studio_controller.dart'
    show JsonStudioController, JsonStudioMode;
export 'src/json_studio_labels.dart' show JsonStudioLabels;
export 'src/theme/json_studio_theme.dart' show JsonStudioTheme;
