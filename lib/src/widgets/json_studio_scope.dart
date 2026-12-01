import 'package:flutter/widgets.dart';

import '../json_studio_controller.dart';
import '../json_studio_labels.dart';
import '../theme/json_studio_theme.dart';

/// Shared configuration for the internal widgets.
class JsonStudioScope extends InheritedWidget {
  const JsonStudioScope({
    super.key,
    required this.controller,
    required this.theme,
    required this.labels,
    required this.readOnly,
    required super.child,
  });

  final JsonStudioController controller;
  final JsonStudioTheme theme;
  final JsonStudioLabels labels;
  final bool readOnly;

  static JsonStudioScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<JsonStudioScope>();
    assert(scope != null, 'JsonStudioScope not found in context');
    return scope!;
  }

  @override
  bool updateShouldNotify(JsonStudioScope old) =>
      controller != old.controller ||
      theme != old.theme ||
      labels != old.labels ||
      readOnly != old.readOnly;
}
