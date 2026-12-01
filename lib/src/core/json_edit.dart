import 'dart:convert';

import 'json_path.dart';

/// The JSON type of a value.
enum JsonNodeType { object, array, string, number, boolean, nullValue }

JsonNodeType jsonTypeOf(Object? value) {
  if (value is Map) return JsonNodeType.object;
  if (value is List) return JsonNodeType.array;
  if (value is String) return JsonNodeType.string;
  if (value is num) return JsonNodeType.number;
  if (value is bool) return JsonNodeType.boolean;
  return JsonNodeType.nullValue;
}

/// Default value created when the user switches a node to [type].
Object? defaultValueFor(JsonNodeType type) => switch (type) {
  JsonNodeType.object => <String, dynamic>{},
  JsonNodeType.array => <dynamic>[],
  JsonNodeType.string => '',
  JsonNodeType.number => 0,
  JsonNodeType.boolean => false,
  JsonNodeType.nullValue => null,
};

/// Pretty prints [value] with [indent] spaces.
String encodeJson(Object? value, {int indent = 2}) =>
    indent <= 0
        ? jsonEncode(value)
        : JsonEncoder.withIndent(' ' * indent).convert(value);

/// Recursively sorts all object keys alphabetically.
Object? sortKeysDeep(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((k) => k.toString()).toList()..sort();
    return <String, dynamic>{for (final k in keys) k: sortKeysDeep(value[k])};
  }
  if (value is List) return value.map(sortKeysDeep).toList();
  return value;
}

/// Returns the node at [path] or `null` when it does not exist.
Object? readAt(Object? root, JsonPath path) {
  Object? node = root;
  for (final segment in path.segments) {
    if (node is Map && segment is String) {
      node = node[segment];
    } else if (node is List &&
        segment is int &&
        segment >= 0 &&
        segment < node.length) {
      node = node[segment];
    } else {
      return null;
    }
  }
  return node;
}

/// Copy-on-write helpers. Every function returns a new root and leaves the
/// input untouched, so values already handed to `onChanged` never mutate.
class JsonEdit {
  const JsonEdit._();

  static Object? setAt(Object? root, JsonPath path, Object? value) {
    if (path.isRoot) return value;
    return _update(root, path.segments, 0, (_) => value);
  }

  static Object? removeAt(Object? root, JsonPath path) {
    if (path.isRoot) return null;
    return _update(root, path.parent.segments, 0, (container) {
      final last = path.last;
      if (container is Map && last is String) {
        return Map<String, dynamic>.of(container.cast<String, dynamic>())
          ..remove(last);
      }
      if (container is List && last is int) {
        return List<dynamic>.of(container)..removeAt(last);
      }
      return container;
    });
  }

  /// Renames the object key at [path] keeping its position.
  static Object? renameKey(Object? root, JsonPath path, String newKey) {
    final oldKey = path.last;
    if (oldKey is! String || oldKey == newKey) return root;
    return _update(root, path.parent.segments, 0, (container) {
      if (container is! Map || container.containsKey(newKey)) return container;
      return <String, dynamic>{
        for (final entry in container.entries)
          if (entry.key == oldKey)
            newKey: entry.value
          else
            entry.key as String: entry.value,
      };
    });
  }

  /// Adds a child to the container at [path]. For objects [key] is required.
  static Object? addChild(
    Object? root,
    JsonPath path,
    Object? value, {
    String? key,
  }) {
    return _update(root, path.segments, 0, (container) {
      if (container is Map) {
        final map = Map<String, dynamic>.of(container.cast<String, dynamic>());
        var name = key ?? 'key';
        if (map.containsKey(name)) {
          var i = 2;
          while (map.containsKey('$name$i')) {
            i++;
          }
          name = '$name$i';
        }
        map[name] = value;
        return map;
      }
      if (container is List) return <dynamic>[...container, value];
      return container;
    });
  }

  /// Duplicates the node at [path] right after itself.
  static Object? duplicate(Object? root, JsonPath path) {
    if (path.isRoot) return root;
    final copy = deepCopy(readAt(root, path));
    return _update(root, path.parent.segments, 0, (container) {
      final last = path.last;
      if (container is List && last is int) {
        return List<dynamic>.of(container)..insert(last + 1, copy);
      }
      if (container is Map && last is String) {
        var name = '${last}_copy';
        var i = 2;
        while (container.containsKey(name)) {
          name = '${last}_copy$i';
          i++;
        }
        final map = <String, dynamic>{};
        for (final entry in container.entries) {
          map[entry.key as String] = entry.value;
          if (entry.key == last) map[name] = copy;
        }
        return map;
      }
      return container;
    });
  }

  /// Moves an array item or object entry by [delta] positions.
  static Object? move(Object? root, JsonPath path, int delta) {
    if (path.isRoot) return root;
    return _update(root, path.parent.segments, 0, (container) {
      final last = path.last;
      if (container is List && last is int) {
        final to = last + delta;
        if (to < 0 || to >= container.length) return container;
        final list = List<dynamic>.of(container);
        list.insert(to, list.removeAt(last));
        return list;
      }
      if (container is Map && last is String) {
        final entries = container.entries.toList();
        final from = entries.indexWhere((e) => e.key == last);
        final to = from + delta;
        if (from < 0 || to < 0 || to >= entries.length) return container;
        entries.insert(to, entries.removeAt(from));
        return <String, dynamic>{
          for (final e in entries) e.key as String: e.value,
        };
      }
      return container;
    });
  }

  static Object? deepCopy(Object? value) {
    if (value is Map) {
      return <String, dynamic>{
        for (final e in value.entries) e.key as String: deepCopy(e.value),
      };
    }
    if (value is List) return value.map(deepCopy).toList();
    return value;
  }

  static Object? _update(
    Object? node,
    List<Object> segments,
    int depth,
    Object? Function(Object? current) apply,
  ) {
    if (depth == segments.length) return apply(node);
    final segment = segments[depth];
    if (node is Map && segment is String) {
      return <String, dynamic>{
        for (final e in node.entries)
          e.key as String:
              e.key == segment
                  ? _update(e.value, segments, depth + 1, apply)
                  : e.value,
      };
    }
    if (node is List &&
        segment is int &&
        segment >= 0 &&
        segment < node.length) {
      final list = List<dynamic>.of(node);
      list[segment] = _update(list[segment], segments, depth + 1, apply);
      return list;
    }
    return node;
  }
}
