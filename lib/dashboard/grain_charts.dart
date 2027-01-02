import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../factory/factory_hold.dart';
import '../factory/factory_pipeline.dart';
import '../factory/factory_style.dart';
import 'dashboard_apps.dart';
import 'dashboard_card_columns.dart';
import 'dashboard_findings.dart';
import 'dashboard_report.dart';
import 'dashboard_style.dart';
import 'figure_parts.dart';
import 'parts_chart.dart';
import 'parts_chart_section.dart';

/// The charts of a grain's page: all apps, steps or outcomes of a figure share
/// one, side by side where there is room for two.
class const GrainCharts({
  super.key,
  required final DashboardGrain grain,
  required final DashboardReport report,
  required final DashboardApps apps,
  required final DashboardRange range,
  required final DateTime now,
  required final ValueChanged<String> onFeedbackSelected,
}) extends StatelessWidget {
  static const _leadingHeight = 220.0;
  static const _secondHeight = 130.0;
  static const _lowHeight = 90.0;

  DashboardFindings get _findings =>
      DashboardFindings(report: report, range: range, now: now);

  String get _each => range.isByHour ? 'an hour' : 'a day';

  @override
  Widget build(BuildContext context) {
    final List<Widget> charts = switch (grain) {
      DashboardGrain.tasks => const [],
      DashboardGrain.factory => _factory,
      DashboardGrain.apps => _apps,
      DashboardGrain.agents => _agents,
      DashboardGrain.mac => _mac,
    };
    return DashboardCardColumns(
      mostColumns: 2,
      narrowest: 360,
      spacing: ELayout.spaceXl,
      cards: charts,
    );
  }

  List<Widget> get _factory => [
    _section(
      title: 'Where the minutes go',
      finding: _findings.of(DashboardMeasure.messageToInstalled),
      figures: FigureParts.ofInstallTime(report, range: range, now: now),
      recorded: DashboardMeasure.messageToInstalled,
      height: _leadingHeight,
    ),
    _section(
      title: 'Tests $_each, by app',
      finding: DashboardFinding(
        _findings.countToday(DashboardMeasure.testTime),
      ),
      figures: _byApp(DashboardMeasure.testTime),
      recorded: DashboardMeasure.testTime,
      height: _secondHeight,
    ),
    _section(
      title: 'Deploys $_each',
      finding: _findings.deploys,
      figures: FigureParts.inOrder(
        [
          ..._whole(
            DashboardMeasure.deployFailures,
            name: 'Failed',
            color: EColors.danger,
          ),
          ..._whole(
            DashboardMeasure.deploysWorked,
            name: 'Worked',
            color: EColors.success,
          ),
        ],
        measure: DashboardMeasure.deploysWorked,
        range: range,
        now: now,
      ),
      recorded: DashboardMeasure.deployFailures,
    ),
    _line(
      DashboardMeasure.trainTime,
      title: 'Release train',
      name: 'Length',
      color: PipelineStage.merging.color,
    ),
    _line(
      DashboardMeasure.testQueueWait,
      title: 'Wait for a test slot',
      name: 'Wait',
      color: PipelineStage.testing.color,
    ),
  ];

  List<Widget> get _apps => [
    _section(
      title: 'Memory',
      finding: _findings.memory,
      figures: _byApp(DashboardMeasure.appMemory),
      height: _leadingHeight,
    ),
    _section(
      title: 'Opens in',
      finding: _findings.startup,
      figures: _byApp(DashboardMeasure.appStartup, isAdded: false),
      recorded: DashboardMeasure.appStartup,
      form: PartsChartForm.lines,
      height: _secondHeight,
    ),
    _section(
      title: 'Processor',
      finding: _findings.of(DashboardMeasure.appProcessor),
      figures: _byApp(DashboardMeasure.appProcessor),
      height: _secondHeight,
    ),
    _section(
      title: 'Size on disk',
      finding: _findings.of(DashboardMeasure.appSize),
      figures: _byApp(DashboardMeasure.appSize),
      height: _secondHeight,
    ),
  ];

  List<Widget> get _agents => [
    _section(
      title: 'Tokens $_each, by app',
      finding: DashboardFinding(
        _findings.countToday(DashboardMeasure.tokensUsed),
      ),
      figures: _byApp(DashboardMeasure.tokensUsed),
      recorded: DashboardMeasure.tokensUsed,
      height: _leadingHeight,
    ),
    _line(
      DashboardMeasure.tokensPerItem,
      title: 'Tokens a change',
      name: 'Median',
      color: PipelineStage.working.color,
      height: _secondHeight,
    ),
  ];

  List<Widget> get _mac => [
    _section(
      title: 'Disk',
      finding: _findings.disk,
      figures: FigureParts.inOrder(
        [
          ..._whole(
            DashboardMeasure.freeDisk,
            name: 'Free',
            color: EColors.warning,
            limit: FactoryHold.leastFreeDiskGB * 1.0,
          ),
        ],
        measure: DashboardMeasure.freeDisk,
        range: range,
        now: now,
      ),
      form: PartsChartForm.lines,
      height: _secondHeight,
    ),
    _section(
      title: 'Memory',
      finding: _findings.of(DashboardMeasure.memoryUsed),
      figures: FigureParts.inOrder(
        [
          ..._whole(
            DashboardMeasure.memoryUsed,
            name: 'Used',
            color: PipelineStage.testing.color,
          ),
          ..._whole(DashboardMeasure.swap, name: 'Swap', color: EColors.danger),
        ],
        measure: DashboardMeasure.memoryUsed,
        range: range,
        now: now,
      ),
      form: PartsChartForm.lines,
      height: _secondHeight,
    ),
    _line(
      DashboardMeasure.processor,
      title: 'Processor',
      name: 'Busy',
      color: PipelineStage.working.color,
    ),
  ];

  Widget _section({
    required String title,
    required DashboardFinding finding,
    required FigureParts figures,
    DashboardMeasure? recorded,
    PartsChartForm form = PartsChartForm.stacked,
    double height = _secondHeight,
  }) => PartsChartSection(
    key: ValueKey(title),
    title: title,
    finding: finding,
    figures: figures,
    range: range,
    apps: apps,
    form: form,
    chartHeight: height,
    onFeedbackSelected: onFeedbackSelected,
    recorded: recorded == null ? const [] : [...report.seriesFor(recorded)],
  );

  /// A figure that has no parts.
  Widget _line(
    DashboardMeasure measure, {
    required String title,
    required String name,
    required Color color,
    double height = _lowHeight,
  }) => _section(
    title: title,
    finding: _findings.of(measure),
    figures: FigureParts.inOrder(
      [..._whole(measure, name: name, color: color)],
      measure: measure,
      range: range,
      now: now,
    ),
    recorded: measure,
    form: PartsChartForm.lines,
    height: height,
  );

  /// [measure] as one part of a chart, or nothing before it has a figure.
  Iterable<FigurePart> _whole(
    DashboardMeasure measure, {
    required String name,
    required Color color,
    double? limit,
  }) => report
      .seriesFor(measure)
      .map(
        (series) => FigurePart.of(
          series,
          name: name,
          color: color,
          range: range,
          now: now,
          limit: limit,
        ),
      );

  FigureParts _byApp(DashboardMeasure measure, {bool isAdded = true}) =>
      FigureParts.byApp(
        report.seriesFor(measure),
        measure: measure,
        apps: apps,
        range: range,
        now: now,
        isAdded: isAdded,
      );
}
