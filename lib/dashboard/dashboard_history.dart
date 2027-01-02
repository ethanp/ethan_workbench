import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:collection/collection.dart';

import 'dashboard_report.dart';

/// What one record or reading says a measure was at a moment.
class const MeasureObservation({
  required final DashboardMeasure measure,
  required final DateTime at,
  required final double value,

  /// As [MeasureSeries.subject].
  final String? subject,

  /// What the record is, for the evidence list.
  final String label = '',
  final String? feedbackId,
});

/// The readings of one hour or day, kept as their sums so that more can join.
class const _Bucket({
  required final int count,
  required final double sum,
  required final double lowest,
  required final double highest,

  /// Set for a figure worked out from records, which readings never change.
  final double? median,
}) {
  factory of(double value) =>
      _Bucket(count: 1, sum: value, lowest: value, highest: value);

  factory fromRecords(List<double> values) {
    final List<double> sorted = values.toList()..sort();
    final int middle = sorted.length ~/ 2;
    return _Bucket(
      count: sorted.length,
      sum: sorted.sum,
      lowest: sorted.first,
      highest: sorted.last,
      median: sorted.length.isOdd
          ? sorted[middle]
          : (sorted[middle - 1] + sorted[middle]) / 2,
    );
  }

  factory fromJson(List<dynamic> json) => _Bucket(
    count: json[0] as int,
    sum: (json[1] as num).toDouble(),
    lowest: (json[2] as num).toDouble(),
    highest: (json[3] as num).toDouble(),
    median: (json[4] as num?)?.toDouble(),
  );

  List<Object?> toJson() => [count, sum, lowest, highest, median];

  _Bucket adding(double value) => _Bucket(
    count: count + 1,
    sum: sum + value,
    lowest: min(lowest, value),
    highest: max(highest, value),
  );

  double figure(MeasureAggregation aggregation) => switch (aggregation) {
    MeasureAggregation.mean => sum / count,
    MeasureAggregation.median => median ?? sum / count,
    MeasureAggregation.sum => sum,
    MeasureAggregation.highest => highest,
    MeasureAggregation.lowest => lowest,
  };
}

/// One figure an hour for the past two days and one a day for a year, of every
/// measure, kept in [file].
class DashboardHistory(final File file) {
  static const _daysKept = Duration(days: 365);
  static const _hoursKept = Duration(hours: 48);

  /// By series, then by the local start of the hour or day.
  Map<String, Map<String, _Bucket>>? _hours;
  Map<String, Map<String, _Bucket>>? _days;

  /// The time of the newest reading added to each series.
  Map<String, DateTime>? _readThrough;

  /// Adds readings, each joining its hour and day. One no newer than those its
  /// series already has is left out, so the same reading may be offered again.
  void addReadings(List<MeasureObservation> readings) {
    _load();
    for (final reading in readings) {
      final String series = _seriesKey(reading.measure, reading.subject);
      final DateTime? through = _readThrough![series];
      if (through != null && !reading.at.isAfter(through)) continue;
      _readThrough![series] = reading.at;
      for (final (kept, start) in [
        (_hours!, _hourOf(reading.at)),
        (_days!, _dayOf(reading.at)),
      ]) {
        (kept[series] ??= {}).update(
          start,
          (bucket) => bucket.adding(reading.value),
          ifAbsent: () => _Bucket.of(reading.value),
        );
      }
    }
  }

  /// Works out again every hour and day that [records] hold all of: those
  /// beginning at or after [completeFrom]. Older figures stay as they were
  /// written.
  void replaceFromRecords(
    List<MeasureObservation> records, {
    required DateTime completeFrom,
  }) {
    _load();
    final Map<String, List<MeasureObservation>> bySeries = groupBy(
      records.where((record) => !record.at.isBefore(completeFrom)),
      (record) => _seriesKey(record.measure, record.subject),
    );
    for (final MapEntry(key: series, value: observations) in bySeries.entries) {
      for (final (kept, startOf) in [(_hours!, _hourOf), (_days!, _dayOf)]) {
        final Map<String, List<MeasureObservation>> byStart = groupBy(
          observations,
          (observation) => startOf(observation.at),
        );
        for (final MapEntry(key: start, value: inside) in byStart.entries) {
          (kept[series] ??= {})[start] = _Bucket.fromRecords([
            for (final observation in inside) observation.value,
          ]);
        }
      }
    }
  }

  /// Drops what is past keeping and writes the rest.
  void save(DateTime now) {
    _load();
    _drop(_hours!, before: _hourOf(now.subtract(_hoursKept)));
    _drop(_days!, before: _dayOf(now.subtract(_daysKept)));
    file.parent.createSync(recursive: true);
    // Renamed into place, so a read never sees half a file.
    File('${file.path}.writing')
      ..writeAsStringSync(
        jsonEncode({
          'hours': _encoded(_hours!),
          'days': _encoded(_days!),
          'readThrough': {
            for (final MapEntry(key: series, value: at)
                in _readThrough!.entries)
              series: at.toUtc().toIso8601String(),
          },
        }),
      )
      ..renameSync(file.path);
  }

  /// Every series with anything kept, its points oldest first. One total of a
  /// measure now kept by part is left out: the parts hold it.
  List<({DashboardMeasure measure, String? subject})> get seriesKept {
    _load();
    return [
      for (final key in {..._days!.keys, ..._hours!.keys}.toList()..sort())
        if (key.split('|') case [final name, final subject])
          if (DashboardMeasure.values.asNameMap()[name] case final measure?
              when !(measure.isByPart && subject.isEmpty))
            (measure: measure, subject: subject.isEmpty ? null : subject),
    ];
  }

  List<MeasurePoint> days(DashboardMeasure measure, String? subject) {
    _load();
    return _points(_days!, measure, subject);
  }

  List<MeasurePoint> hours(DashboardMeasure measure, String? subject) {
    _load();
    return _points(_hours!, measure, subject);
  }

  List<MeasurePoint> _points(
    Map<String, Map<String, _Bucket>> kept,
    DashboardMeasure measure,
    String? subject,
  ) {
    final Map<String, _Bucket> buckets =
        kept[_seriesKey(measure, subject)] ?? const {};
    return [
      for (final start in buckets.keys.toList()..sort())
        MeasurePoint(
          // `2027-01-01T09` is an hour, `2027-01-01` a day.
          DateTime.parse(start.length > 10 ? '$start:00' : start),
          buckets[start]!.figure(measure.aggregation),
        ),
    ];
  }

  void _load() {
    if (_days != null) return;
    final Map<String, dynamic> saved = file.existsSync()
        ? jsonDecode(file.readAsStringSync()) as Map<String, dynamic>
        : const {};
    Map<String, Map<String, _Bucket>> decoded(Object? series) => {
      for (final MapEntry(key: name, value: buckets)
          in (series as Map<String, dynamic>? ?? const {}).entries)
        name: {
          for (final MapEntry(key: start, value: bucket)
              in (buckets as Map<String, dynamic>).entries)
            start: _Bucket.fromJson(bucket as List<dynamic>),
        },
    };
    _readThrough = {
      for (final MapEntry(key: series, value: at)
          in (saved['readThrough'] as Map<String, dynamic>? ?? const {})
              .entries)
        series: DateTime.parse(at as String),
    };
    _hours = decoded(saved['hours']);
    _days = decoded(saved['days']);
  }

  static Map<String, Object> _encoded(
    Map<String, Map<String, _Bucket>> series,
  ) => {
    for (final MapEntry(key: name, value: buckets) in series.entries)
      name: {
        for (final MapEntry(key: start, value: bucket) in buckets.entries)
          start: bucket.toJson(),
      },
  };

  static void _drop(
    Map<String, Map<String, _Bucket>> series, {
    required String before,
  }) {
    for (final buckets in series.values) {
      buckets.removeWhere((start, _) => start.compareTo(before) < 0);
    }
    series.removeWhere((_, buckets) => buckets.isEmpty);
  }

  static String _seriesKey(DashboardMeasure measure, String? subject) =>
      '${measure.name}|${subject ?? ''}';

  static String _dayOf(DateTime at) =>
      at.toLocal().toIso8601String().substring(0, 10);

  static String _hourOf(DateTime at) =>
      at.toLocal().toIso8601String().substring(0, 13);
}
