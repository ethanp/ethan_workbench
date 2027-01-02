/// Reading and changing the JSON the service keeps and serves. It stays maps,
/// so that what an earlier version of the service wrote carries over whole.
extension StoredJson on Map<String, dynamic> {
  /// A copy with [changes] made. A null value removes its key, so that nothing
  /// absent is written as null.
  Map<String, dynamic> patched(Map<String, Object?> changes) {
    final Map<String, dynamic> changed = {...this};
    for (final MapEntry(:key, :value) in changes.entries) {
      if (value == null) {
        changed.remove(key);
      } else {
        changed[key] = value;
      }
    }
    return changed;
  }

  /// A copy that refuses to be changed, at any depth.
  Map<String, dynamic> get frozen => Map.unmodifiable({
    for (final MapEntry(:key, :value) in entries) key: _frozen(value),
  });

  static Object? _frozen(Object? value) => switch (value) {
    final Map<String, dynamic> object => object.frozen,
    final List<dynamic> list => List<dynamic>.unmodifiable(list.map(_frozen)),
    _ => value,
  };

  String? text(String key) => this[key] as String?;

  Map<String, dynamic>? object(String key) =>
      this[key] as Map<String, dynamic>?;

  /// The objects listed under [key], none when it is absent.
  List<Map<String, dynamic>> objects(String key) =>
      (this[key] as List? ?? const []).cast<Map<String, dynamic>>();
}

extension ServiceTimestamp on DateTime {
  /// As the service writes a time: UTC, to the millisecond, so that times sort
  /// as text.
  String get asServiceTime => DateTime.fromMillisecondsSinceEpoch(
    millisecondsSinceEpoch,
    isUtc: true,
  ).toIso8601String();
}
