import 'json_edit.dart';
import 'json_path.dart';

/// One visible line of the tree view.
class JsonTreeRow {
  const JsonTreeRow({
    required this.path,
    required this.value,
    required this.type,
    required this.depth,
    required this.childCount,
    required this.expanded,
  });

  final JsonPath path;
  final Object? value;
  final JsonNodeType type;
  final int depth;
  final int childCount;
  final bool expanded;

  bool get isContainer =>
      type == JsonNodeType.object || type == JsonNodeType.array;

  bool get isExpandable => isContainer && childCount > 0;

  /// Object key (`String`), array index (`int`) or `null` for the root.
  Object? get key => path.last;

  String get id => path.id;
}

/// A search hit in the tree.
class JsonTreeMatch {
  const JsonTreeMatch(this.path, {required this.inKey});

  final JsonPath path;

  /// `true` when the object key matched, `false` when the scalar value did.
  final bool inKey;

  String get id => '${path.id}|${inKey ? 'k' : 'v'}';
}

/// Pure functions that turn a decoded JSON value into tree rows.
class JsonTreeBuilder {
  const JsonTreeBuilder._();

  /// Flattens [root] into the rows that are currently visible.
  static List<JsonTreeRow> flatten(Object? root, Set<String> expandedIds) {
    final rows = <JsonTreeRow>[];
    void visit(Object? value, JsonPath path) {
      final type = jsonTypeOf(value);
      final isContainer =
          type == JsonNodeType.object || type == JsonNodeType.array;
      final count =
          value is Map ? value.length : (value is List ? value.length : 0);
      final expanded =
          isContainer && count > 0 && expandedIds.contains(path.id);
      rows.add(
        JsonTreeRow(
          path: path,
          value: value,
          type: type,
          depth: path.depth,
          childCount: count,
          expanded: expanded,
        ),
      );
      if (!expanded) return;
      if (value is Map) {
        for (final entry in value.entries) {
          visit(entry.value, path.child(entry.key as String));
        }
      } else if (value is List) {
        for (var i = 0; i < value.length; i++) {
          visit(value[i], path.child(i));
        }
      }
    }

    visit(root, JsonPath.root);
    return rows;
  }

  /// All container ids down to [maxDepth] (root = depth 0). `null` = unlimited.
  static Set<String> containerIds(Object? root, {int? maxDepth}) {
    final ids = <String>{};
    void visit(Object? value, JsonPath path) {
      if (maxDepth != null && path.depth > maxDepth) return;
      if (value is Map) {
        if (value.isNotEmpty) ids.add(path.id);
        for (final e in value.entries) {
          visit(e.value, path.child(e.key as String));
        }
      } else if (value is List) {
        if (value.isNotEmpty) ids.add(path.id);
        for (var i = 0; i < value.length; i++) {
          visit(value[i], path.child(i));
        }
      }
    }

    visit(root, JsonPath.root);
    return ids;
  }

  /// Text a scalar is searched/displayed as.
  static String scalarText(Object? value) {
    if (value == null) return 'null';
    return value.toString();
  }

  /// Finds every key and scalar value matching [pattern], in document order.
  static List<JsonTreeMatch> search(Object? root, RegExp pattern) {
    final matches = <JsonTreeMatch>[];
    void visit(Object? value, List<Object> segments) {
      final path = JsonPath(List<Object>.of(segments));
      if (segments.isNotEmpty && segments.last is String) {
        if (pattern.hasMatch(segments.last as String)) {
          matches.add(JsonTreeMatch(path, inKey: true));
        }
      }
      if (value is Map) {
        for (final e in value.entries) {
          segments.add(e.key as String);
          visit(e.value, segments);
          segments.removeLast();
        }
      } else if (value is List) {
        for (var i = 0; i < value.length; i++) {
          segments.add(i);
          visit(value[i], segments);
          segments.removeLast();
        }
      } else if (pattern.hasMatch(scalarText(value))) {
        matches.add(JsonTreeMatch(path, inKey: false));
      }
    }

    visit(root, <Object>[]);
    return matches;
  }
}
