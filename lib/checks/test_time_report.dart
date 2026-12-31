import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';

import 'timed_test_run_record.dart';

/// What testing cost each session: how long its runs waited for a test slot,
/// how long they ran, and on which files.
class const TestTimeReport(final Directory folder) {
  static const _listedFiles = 3;
  static const _listedOverall = 10;

  String _minutes(Duration length) =>
      '${(length.inMilliseconds / 60000).toStringAsFixed(1)} min';

  Duration _sum(Iterable<Duration> lengths) =>
      lengths.fold(Duration.zero, (total, length) => total + length);

  String _totals(List<TimedTestRun> group) {
    final int stopped = group.where((run) => run.outcome == 'stopped').length;
    final int wholeSuites = group.where((run) => run.isWholeSuite).length;
    return '${group.length} runs, '
        'waited ${_minutes(_sum(group.map((run) => run.waited)))}, '
        'ran ${_minutes(_sum(group.map((run) => run.length)))}'
        '${stopped > 0 ? ', $stopped stopped' : ''}'
        '${wholeSuites > 0 ? ', $wholeSuites whole suites' : ''}';
  }

  String _costliestFiles(List<TimedTestRun> group, int count) {
    final lengths = <String, List<Duration>>{};
    for (final run in group) {
      for (final file in run.files) {
        (lengths['${run.project}/${file.file}'] ??= []).add(file.length);
      }
    }
    final ranked = lengths.entries.toList()
      ..sort((a, b) => _sum(b.value).compareTo(_sum(a.value)));
    return [
      for (final MapEntry(key: file, value: timings) in ranked.take(count))
        '    ${_minutes(_sum(timings))} in ${timings.length} runs  $file',
    ].join('\n');
  }

  String _sessionOf(TimedTestRun run) {
    if (run.isForTrain) return 'release train';
    final String? session = run.session;
    final String items = run.feedbackIds
        .map((id) => id.length > 8 ? id.substring(0, 8) : id)
        .join(', ');
    final String name = session == null
        ? 'outside Claude'
        : session.substring(0, session.length.clamp(0, 8));
    return items.isEmpty ? name : '$name (feedback $items)';
  }

  String describe({required double hours, DateTime? now}) {
    final DateTime since = (now ?? clock.now()).subtract(
      Duration(minutes: (hours * 60).round()),
    );
    final runs = <TimedTestRun>[];
    for (final entry in folder.existsSync() ? folder.listSync() : const []) {
      if (entry is! File || !entry.path.endsWith('.json')) continue;
      try {
        final run = TimedTestRun.fromJson(
          jsonDecode(entry.readAsStringSync()) as Map<String, dynamic>,
        );
        if (run.endedAt.isAfter(since)) runs.add(run);
      } on PathNotFoundException {
        // Another run may forget an old one between the listing and the read.
      } on FormatException {
        // Half written.
      }
    }
    final bySession = <String, List<TimedTestRun>>{};
    for (final run in runs) {
      (bySession[_sessionOf(run)] ??= []).add(run);
    }
    Duration cost(List<TimedTestRun> group) =>
        _sum(group.map((run) => run.waited + run.length));
    return [
      'Past ${hours == hours.round() ? hours.round() : hours} hours: '
          '${_totals(runs)}',
      _costliestFiles(runs, _listedOverall),
      for (final MapEntry(key: session, value: group)
          in bySession.entries.toList()
            ..sort((a, b) => cost(b.value).compareTo(cost(a.value))))
        '\n$session: ${_totals(group)}\n${_costliestFiles(group, _listedFiles)}',
    ].join('\n');
  }
}
