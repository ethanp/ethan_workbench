import 'dart:io';

import 'package:collection/collection.dart';
import 'package:path/path.dart' as path;

import '../checks/timed_test_run_record.dart';
import '../dashboard/dashboard_report.dart';
import '../feedback_service/campaign.dart';
import 'idle_cycles_status.dart';

/// A figure an idle cycle could improve: one area in one app, or in the factory.
class const ImprovementFigure({
  required final ImprovementArea area,

  /// Null for the factory.
  required final String? app,
  required final String measure,
  required final String unit,
  required final double value,

  /// How bad it is beside the other figures of its [area]; higher is worse.
  required final double badness,

  /// The records behind [value], for the session to start from.
  final List<String> evidence = const [],
});

/// The figures of every area, counted by plain code: no model runs for them.
class ImprovementFigures({
  /// The app folders under `Flutter/`.
  required final Future<List<String>> Function() listApps,
  required final String flutterRoot,

  /// The Dashboard's series, which hold the performance figures.
  required final Future<List<MeasureSeries>> Function(DateTime now) readSeries,
  required final Future<List<TimedTestRun>> Function(DateTime since)
  readTestRuns,

  /// The paths git tracks under a folder, relative to it.
  final Future<List<String>> Function(String folder) listTrackedFiles =
      _gitTrackedFiles,
}) {
  /// Measures where less is better, that a change to an app or to the factory
  /// can move.
  static const _performanceMeasures = {
    DashboardMeasure.appStartup,
    DashboardMeasure.appMemory,
    DashboardMeasure.appProcessor,
    DashboardMeasure.appSize,
    DashboardMeasure.tokensPerItem,
    DashboardMeasure.messageToInstalled,
    DashboardMeasure.testQueueWait,
    DashboardMeasure.trainTime,
  };

  static const _testWindow = Duration(days: 7);
  static const _longFile = 600;

  /// A size, color or padding written out where it is used.
  static final _literalStyle = RegExp(
    r'EdgeInsets\.\w+\([^)]*\b[1-9]|fontSize:\s*\d|Color\(0x'
    r'|BorderRadius\.circular\(\s*\d|SizedBox\((width|height):\s*\d',
  );

  static Future<List<String>> _gitTrackedFiles(String folder) async {
    final ProcessResult listed = await Process.run('git', [
      '-C',
      folder,
      'ls-files',
      '*.dart',
    ]);
    return '${listed.stdout}'
        .split('\n')
        .where((file) => file.isNotEmpty)
        .toList();
  }

  /// The figures of [area] at [now]. With [since], each is read only from what
  /// happened after it, and left out where that is not yet enough to tell.
  /// An app that [neverImprovesItself] has none.
  Future<List<ImprovementFigure>> of(
    ImprovementArea area, {
    required DateTime now,
    DateTime? since,
  }) async {
    final List<ImprovementFigure> figures = switch (area) {
      ImprovementArea.performance => await _performance(now, since),
      ImprovementArea.testValue => await _testTime(now, since),
      ImprovementArea.domainDesign ||
      ImprovementArea.uiCleanliness => await _countedInCode(area),
    };
    return [
      for (final figure in figures)
        if (figure.app == null || !neverImprovesItself(figure.app!)) figure,
    ];
  }

  /// Each series against its limit, or else against its own earlier days.
  Future<List<ImprovementFigure>> _performance(
    DateTime now,
    DateTime? since,
  ) async {
    final List<ImprovementFigure> figures = [];
    for (final series in await readSeries(now)) {
      if (!_performanceMeasures.contains(series.measure)) continue;
      final List<double> days = [
        for (final day in series.days)
          if (since == null || day.start.isAfter(since)) day.value,
      ];
      if (days.isEmpty) continue;
      final double value = since == null ? days.last : days.average;
      double? against = series.limit;
      if (against == null && since == null) {
        if (days.length < 4) continue;
        final List<double> earlier = days
            .sublist(0, days.length - 1)
            .sorted((left, right) => left.compareTo(right));
        against = earlier[earlier.length ~/ 2];
      }
      if (since == null && (against == null || against <= 0)) continue;
      figures.add(
        ImprovementFigure(
          area: ImprovementArea.performance,
          app: series.subject,
          measure: series.measure.title.toLowerCase(),
          unit: series.measure.unit,
          value: value,
          badness: since == null ? value / against! : 0,
          evidence: [
            if (series.limit case final limit?)
              'Its limit is ${series.measure.figure(limit)}.'
            else if (since == null)
              'Its earlier days had a median of '
                  '${series.measure.figure(against!)}.',
            for (final record in series.evidence.take(5))
              '${record.label}: ${series.measure.figure(record.value)}',
          ],
        ),
      );
    }
    return figures;
  }

  /// Minutes of test running a day, over the past week or since [since].
  Future<List<ImprovementFigure>> _testTime(
    DateTime now,
    DateTime? since,
  ) async {
    final DateTime weekAgo = now.subtract(_testWindow);
    final DateTime from = since != null && since.isAfter(weekAgo)
        ? since
        : weekAgo;
    final double days = now.difference(from).inMinutes / (24 * 60);
    if (days < 1) return const [];
    final Set<String> apps = {...await listApps()};
    final Map<String, List<TimedTestRun>> runsByApp = groupBy(
      await readTestRuns(from),
      (TimedTestRun run) => path.basename(run.project),
    );
    return [
      for (final MapEntry(key: app, value: runs) in runsByApp.entries)
        if (apps.contains(app)) _testFigure(app, runs, days),
    ];
  }

  ImprovementFigure _testFigure(
    String app,
    List<TimedTestRun> runs,
    double days,
  ) {
    final double minutesADay =
        runs.map((run) => run.endedAt.difference(run.startedAt).inSeconds).sum /
        60 /
        days;
    return ImprovementFigure(
      area: ImprovementArea.testValue,
      app: app,
      measure: 'test time a day',
      unit: 'min',
      value: minutesADay,
      badness: minutesADay,
      evidence: ['${runs.length} timed test runs in ${days.round()} days.'],
    );
  }

  /// Long files for domain design, literal styles for UI cleanliness.
  Future<List<ImprovementFigure>> _countedInCode(ImprovementArea area) async {
    final bool isLooks = area == ImprovementArea.uiCleanliness;
    final List<ImprovementFigure> figures = [];
    for (final app in await listApps()) {
      final String folder = path.join(flutterRoot, app);
      // Each file with how much of it counts.
      final Map<String, int> found = {};
      for (final file in await listTrackedFiles(folder)) {
        if (!'/$file'.contains('/lib/') || file.endsWith('.g.dart')) continue;
        final source = File(path.join(folder, file));
        if (!source.existsSync()) continue;
        final List<String> lines = await source.readAsLines();
        if (isLooks) {
          final int literals = lines.where(_literalStyle.hasMatch).length;
          if (literals > 0) found[file] = literals;
        } else if (lines.length > _longFile) {
          found[file] = lines.length;
        }
      }
      if (found.isEmpty) continue;
      final double count = (isLooks ? found.values.sum : found.length)
          .toDouble();
      figures.add(
        ImprovementFigure(
          area: area,
          app: app,
          measure: isLooks
              ? 'lines with a literal size, color or padding'
              : 'files over $_longFile lines',
          unit: '',
          value: count,
          badness: count,
          evidence: [
            for (final MapEntry(key: file, value: amount)
                in found.entries.sorted((a, b) => b.value - a.value).take(5))
              '$file: $amount ${isLooks ? 'such lines' : 'lines'}',
          ],
        ),
      );
    }
    return figures;
  }
}
