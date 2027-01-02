import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../factory/factory_hold.dart';
import 'dashboard_apps.dart';
import 'dashboard_findings.dart';
import 'dashboard_report.dart';
import 'dashboard_style.dart';
import 'figure_parts.dart';
import 'measure_trend.dart';
import 'parts_bar.dart';
import 'parts_chart_section.dart';

/// The way to a grain's page, saying what the page would: the finding that
/// matters most, where it all goes as a bar, and the next thing to know.
class const GrainLink({
  super.key,
  required final DashboardGrain grain,
  required final DashboardReport report,
  required final DashboardApps apps,
  required final DateTime now,
}) extends StatelessWidget {
  static const _range = DashboardRange.week;

  DashboardFindings get _findings =>
      DashboardFindings(report: report, range: _range, now: now);

  @override
  Widget build(BuildContext context) {
    final DashboardFinding finding = _finding;
    final List<BarStretch> stretches = _stretches;
    final String caption = _caption;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 5,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          spacing: ELayout.spaceSm,
          children: [
            Text(grain.title, style: DashboardText.sectionTitle),
            Expanded(
              child: Text(
                finding.text,
                textAlign: TextAlign.end,
                style: _hasFigures
                    ? DashboardText.name.copyWith(color: finding.color)
                    : DashboardText.note,
              ),
            ),
            Text('›', style: DashboardText.note),
          ],
        ),
        if (stretches.isNotEmpty) PartsBar(stretches: stretches),
        if (caption.isNotEmpty) Text(caption, style: DashboardText.note),
      ],
    );
  }

  bool get _hasFigures => switch (grain) {
    DashboardGrain.tasks => false,
    DashboardGrain.agents => true,
    DashboardGrain.mac => _findings.freeDiskGB != null,
    DashboardGrain.factory ||
    DashboardGrain.apps => report.seriesOf(grain).isNotEmpty,
  };

  /// What the Apps link tells: memory, or the size of the apps while no app has
  /// been open to read it from.
  DashboardMeasure get _appsMeasure =>
      _findings.trendOf(DashboardMeasure.appMemory) == null
      ? DashboardMeasure.appSize
      : DashboardMeasure.appMemory;

  DashboardFinding get _finding {
    switch (grain) {
      case DashboardGrain.tasks:
        return const DashboardFinding('No journey runs yet');
      case DashboardGrain.mac:
        return _findings.disk;
      case DashboardGrain.agents:
        final double tokens = _tokensToday;
        return DashboardFinding(
          [
            if (tokens > 0)
              '${DashboardMeasure.tokensUsed.figure(tokens)} tokens today',
            _sessions,
          ].join(', '),
          color: report.sessionCount('stuck') > 0 ? EColors.warning : null,
        );
      case DashboardGrain.factory:
        final MeasureTrend? trend = _findings.trendOf(
          DashboardMeasure.messageToInstalled,
        );
        if (trend == null) return DashboardFinding.none;
        return DashboardFinding(
          ['${trend.figure} to installed', ?trend.wasCaption].join(', '),
          color: trend.color,
        );
      case DashboardGrain.apps:
        final MeasureTrend? trend = _findings.trendOf(_appsMeasure);
        if (trend == null) return DashboardFinding.none;
        final double change = trend.latest - (trend.before ?? trend.latest);
        return DashboardFinding(
          [
            '${trend.figure} '
                '${_appsMeasure == DashboardMeasure.appMemory ? 'of memory' : 'on disk'}',
            if (change.round() != 0)
              '${trend.measure.figure(change.abs())} '
                  '${change < 0 ? 'less' : 'more'}',
          ].join(', '),
          color: trend.color,
        );
    }
  }

  double get _tokensToday {
    final MeasureTrend? trend = _findings.trendOf(DashboardMeasure.tokensUsed);
    return trend != null && DateUtils.isSameDay(trend.day, now)
        ? trend.latest
        : 0;
  }

  /// Such as `2 working, 1 stuck`.
  String get _sessions {
    final String counts = [
      for (final state in const ['working', 'waiting', 'stuck'])
        if (report.sessionCount(state) > 0)
          '${report.sessionCount(state)} $state',
    ].join(', ');
    return counts.isEmpty ? 'no session working' : counts;
  }

  List<BarStretch> get _stretches => switch (grain) {
    DashboardGrain.tasks => const [],
    DashboardGrain.factory => _newestOf(
      FigureParts.ofInstallTime(report, range: _range, now: now),
      isReversed: true,
    ),
    DashboardGrain.apps => _newestOf(_byApp(_appsMeasure)),
    DashboardGrain.agents =>
      _tokensToday == 0 ? const [] : _newestOf(_byApp(.tokensUsed)),
    DashboardGrain.mac => _diskStretches,
  };

  FigureParts _byApp(DashboardMeasure measure) => FigureParts.byApp(
    report.seriesFor(measure),
    measure: measure,
    apps: apps,
    range: _range,
    now: now,
  );

  /// The newest day's parts.
  List<BarStretch> _newestOf(FigureParts figures, {bool isReversed = false}) =>
      [
        for (final part in isReversed ? figures.parts.reversed : figures.parts)
          BarStretch(
            value: part.values[figures.starts.last] ?? 0,
            color: part.color,
          ),
      ];

  /// What is used, what is free to use, and what must stay free.
  List<BarStretch> get _diskStretches {
    final double? size = report.room?.diskSizeGB;
    final double? free = report.room?.freeDiskGB;
    if (size == null || free == null) return const [];
    const double kept = FactoryHold.leastFreeDiskGB * 1.0;
    return [
      BarStretch(value: size - free, color: EColors.textMuted),
      if (free > kept) BarStretch(value: free - kept, color: EColors.warning),
      BarStretch(value: free > kept ? kept : free, color: EColors.danger),
    ];
  }

  String get _caption {
    switch (grain) {
      case DashboardGrain.tasks:
        return '';
      case DashboardGrain.mac:
        final double? free = _findings.freeDiskGB;
        if (free == null) return '';
        final int toGo = (free - FactoryHold.leastFreeDiskGB).floor();
        return toGo >= 0
            ? '$toGo GB to go before new work stops'
            : 'New work waits for ${FactoryHold.leastFreeDiskGB} GB';
      case DashboardGrain.factory:
        final FigureParts split = FigureParts.ofInstallTime(
          report,
          range: _range,
          now: now,
        );
        return [
          for (final part in split.parts.reversed)
            '${part.name} ${_short(part.values[split.starts.last] ?? 0)}',
        ].join(', ').toLowerCase().capitalize;
      case DashboardGrain.agents:
        final MeasureSeries? most = _findings.most(DashboardMeasure.tokensUsed);
        final MeasureTrend? perItem = _findings.trendOf(
          DashboardMeasure.tokensPerItem,
        );
        return [
          if (_tokensToday > 0) 'Most: ${_appFigure(most!)}',
          if (perItem != null)
            ['${perItem.figure} a change', ?perItem.wasCaption].join(', '),
        ].join('. ');
      case DashboardGrain.apps:
        final MeasureSeries? most = _findings.most(_appsMeasure);
        final slowed = _findings.slowedApp;
        return [
          if (most != null) 'Most: ${_appFigure(most)}',
          if (slowed != null)
            '${slowed.app.capitalize} opens slower, ${slowed.trend.figure}',
        ].join('. ');
    }
  }

  String _short(double minutes) => minutes < 59.5
      ? '${minutes.round()}'
      : DashboardMeasure.installTimePart.figure(minutes);

  String _appFigure(MeasureSeries series) =>
      '${series.subject!.capitalize} ${series.measure.figure(series.latest!)}';
}
