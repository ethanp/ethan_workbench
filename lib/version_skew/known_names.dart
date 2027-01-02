import 'dart:async';

/// A name this version does not know, in what another program wrote.
class const UnknownName(final Type type, final String name)
    implements Exception {
  @override
  String toString() => 'Unknown $type "$name"';
}

/// Notes the names that [during] met and did not know, so that whoever shows
/// what it read can say that something is missing.
class AnswerReading() {
  final List<UnknownName> unknownNames = [];

  static final _zoneKey = Object();

  T during<T>(T Function() read) =>
      runZoned(read, zoneValues: {_zoneKey: this});

  static void _note(UnknownName unknown) =>
      (Zone.current[_zoneKey] as AnswerReading?)?.unknownNames.add(unknown);
}

/// The one way to read an enum's name out of what another program wrote, which
/// may be of a newer or older version. Each throws a [FormatException] for what
/// is no name at all: that is a broken answer, whatever the version.
extension KnownNames<T extends Enum> on List<T> {
  /// Throws [UnknownName], which leaves the item out of a list read with
  /// [KnownItems.readEach]. Anything that would act on the name stops there.
  T named(Object? name) {
    final T? known = _find(name);
    if (known != null) return known;
    final unknown = UnknownName(T, name as String);
    AnswerReading._note(unknown);
    throw unknown;
  }

  /// For a state that would mislead by its absence: [unknown] is the constant
  /// that says it is not known, never one that claims another state.
  T namedOr(Object? name, T unknown) => _find(name) ?? _noted(name, unknown);

  /// For a detail that may be missing. Null, and not noted, for null.
  T? namedOrNull(Object? name) =>
      name == null ? null : _find(name) ?? _noted(name, null);

  R _noted<R>(Object? name, R instead) {
    AnswerReading._note(UnknownName(T, name as String));
    return instead;
  }

  T? _find(Object? name) {
    if (name is! String) throw FormatException('No $T', name);
    for (final constant in this) {
      if (constant.name == name) return constant;
    }
    return null;
  }
}

extension KnownItems on List<dynamic> {
  /// Each JSON object in this list as [read] reads it, without those that hold
  /// a name this version does not know.
  List<T> readEach<T>(T Function(Map<String, dynamic> json) read) {
    final List<T> known = [];
    for (final item in this) {
      try {
        known.add(read(item as Map<String, dynamic>));
      } on UnknownName {
        // Noted by the reading, which says that something is not shown.
      }
    }
    return known;
  }
}
