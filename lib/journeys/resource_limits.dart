import 'dart:convert';
import 'dart:io';

/// The most each measured figure may be, per size: `journeys/resources/limits.json`.
/// A figure with no limit is only reported.
class const ResourceLimits(final Map<String, dynamic> _limitsBySize) {
  factory read(File file) => ResourceLimits(
    file.existsSync()
        ? jsonDecode(file.readAsStringSync()) as Map<String, dynamic>
        : const {},
  );

  /// One line per figure of [measured] that is over its limit.
  List<String> exceededBy(Map<String, Object?> measured) => [
    for (final MapEntry(key: size, value: limits) in _limitsBySize.entries)
      for (final MapEntry(key: figure, value: limit)
          in (limits as Map<String, dynamic>).entries)
        if ((measured[size] as Map<String, Object?>?)?[figure]
            case final num got when got > (limit as num))
          '$size $figure: $got, limit $limit',
  ];
}
