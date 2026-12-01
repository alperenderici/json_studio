/// An immutable location inside a JSON document.
///
/// Segments are either `String` (object keys) or `int` (array indexes).
class JsonPath {
  const JsonPath(this.segments);

  /// The path of the document root.
  static const JsonPath root = JsonPath(<Object>[]);

  final List<Object> segments;

  bool get isRoot => segments.isEmpty;

  int get depth => segments.length;

  /// Last segment (the key or index of this node), or `null` for the root.
  Object? get last => segments.isEmpty ? null : segments.last;

  JsonPath get parent =>
      segments.isEmpty
          ? this
          : JsonPath(segments.sublist(0, segments.length - 1));

  JsonPath child(Object segment) => JsonPath(<Object>[...segments, segment]);

  JsonPath replaceLast(Object segment) =>
      JsonPath(<Object>[...segments.sublist(0, segments.length - 1), segment]);

  /// Every ancestor path, from the root down to (excluding) this path.
  Iterable<JsonPath> get ancestors sync* {
    for (var i = 0; i < segments.length; i++) {
      yield JsonPath(segments.sublist(0, i));
    }
  }

  static final RegExp _identifier = RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$');

  /// JSONPath-like representation, e.g. `$.users[0].name` or `$["my key"]`.
  /// Also used as the stable id of a node.
  String get id {
    final buffer = StringBuffer(r'$');
    for (final segment in segments) {
      if (segment is int) {
        buffer.write('[$segment]');
      } else {
        final key = segment as String;
        if (_identifier.hasMatch(key)) {
          buffer.write('.$key');
        } else {
          final escaped = key.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
          buffer.write('["$escaped"]');
        }
      }
    }
    return buffer.toString();
  }

  @override
  String toString() => id;

  @override
  bool operator ==(Object other) => other is JsonPath && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
