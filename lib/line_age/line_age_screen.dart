import 'package:clock/clock.dart';

import 'dart:async';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/workbench_action_accents.dart';
import 'flutter_line_age.dart';
import 'line_age_analysis.dart';
import 'line_age_analysis_cancelled.dart';
import 'line_age_blame_progress.dart';
import 'line_age_chart.dart';
import 'line_age_legend.dart';
import 'line_age_histogram_geometry.dart';
import 'line_age_month_detail_header.dart';
import 'line_age_month_range_scrubber.dart';
import 'line_age_report.dart';
import 'repo_shares_chart.dart';
import 'user_code.dart';

class const LineAgeScreen({required final LineAgeAnalysis analysis})
    extends StatefulWidget {
  factory repo({required String repoPath, required String repoName}) {
    return LineAgeScreen(
      analysis: RepoLineAge(repoPath: repoPath, repoName: repoName),
    );
  }

  factory flutterFleet({required List<String> flutterRoots}) {
    return LineAgeScreen(analysis: FlutterLineAge(flutterRoots: flutterRoots));
  }

  @override
  State<LineAgeScreen> createState() => _LineAgeScreenState();
}

class _LineAgeScreenState() extends State<LineAgeScreen> {
  static const _progressPaintInterval = Duration(milliseconds: 80);

  LineAgeProgress? _progress;
  LineAgeReport? _report;
  String? _errorMessage;
  bool _running = true;
  DateTime? _lastProgressPaintedAt;

  LineAgeMonth? _selectedMonth;
  String? _selectedGroup;
  String? _focusedFile;
  String? _hoveredGroup;

  /// Fleet only: the range scrubber's window as last dragged; null before
  /// the first drag.
  EChartVisibleRange? _draggedRange;

  /// Fleet charts open here rather than on all history: earlier months are
  /// sparse and squeeze the months worth reading.
  static final _fleetDefaultStart = DateTime(2024, 11);

  @override
  void initState() {
    super.initState();
    unawaited(_analyzeOrShowCached());
  }

  @override
  void dispose() {
    widget.analysis.cancel();
    super.dispose();
  }

  Future<void> _analyzeOrShowCached() async {
    setState(() {
      _running = true;
      _errorMessage = null;
      _progress = null;
      _lastProgressPaintedAt = null;
    });
    try {
      final report = await widget.analysis.analyzeOrCached(
        onProgress: _onProgress,
        onPartialReport: (partial) {
          if (!mounted) return;
          setState(() => _keepSelectedMonthIfStillPresent(partial));
        },
      );
      if (!mounted) return;
      setState(() {
        _keepSelectedMonthIfStillPresent(report);
        _running = false;
      });
    } on LineAgeAnalysisCancelled {
      if (!mounted) return;
      setState(() => _running = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (_report == null) _errorMessage = error.toString();
        _running = false;
      });
    }
  }

  void _onProgress(LineAgeProgress progress) {
    if (!mounted) return;
    _progress = progress;
    final now = DateTime.now();
    final lastPaintedAt = _lastProgressPaintedAt;
    if (lastPaintedAt != null &&
        now.difference(lastPaintedAt) < _progressPaintInterval) {
      return;
    }
    _lastProgressPaintedAt = now;
    setState(() {});
  }

  void _keepSelectedMonthIfStillPresent(LineAgeReport report) {
    final selectedKey = _selectedMonth?.month;
    LineAgeMonth? nextMonth;
    if (selectedKey != null) {
      for (final month in report.months) {
        if (month.month == selectedKey) {
          nextMonth = month;
          break;
        }
      }
    }
    _report = report;
    _selectedMonth = nextMonth;
    if (nextMonth == null) {
      _selectedGroup = null;
      _focusedFile = null;
      _hoveredGroup = null;
    }
  }

  void _selectMonthAndGroup(LineAgeMonth? month, String? group) {
    setState(() {
      _selectedMonth = month;
      _selectedGroup = group;
      _focusedFile = null;
      _hoveredGroup = null;
    });
  }

  /// Hover from any chart, legend, or the file breakdown wins; then the
  /// breakdown's focused file; then the selected group.
  String? _emphasizedGroup(LineAgeLegend legend) {
    if (_hoveredGroup != null) return _hoveredGroup;
    if (_focusedFile != null) return legend.resolveKey(_focusedFile!);
    return _selectedGroup;
  }

  String? get _headerSubtitle {
    final report = _report;
    if (report != null) {
      final extra = widget.analysis.extraCaption(report);
      final extraPart = extra == null ? '' : '$extra · ';
      final projectSizeToday = report.projectSizeByMonth.at(
        clock.now().yearMonthKey,
      );
      final projectSizeCaption = projectSizeToday == null
          ? ''
          : ' · ${projectSizeToday.asCompactCount} project size';
      final String? languageShares = report.languageSharesCaption;
      final languagesPart = languageShares == null ? '' : ' · $languageShares';
      return '${report.totalLines.asCompactCount} last-touched · '
          '$extraPart${report.fileCount} files$projectSizeCaption'
          '$languagesPart';
    }
    if (_errorMessage != null) return 'Analysis failed';
    if (_running) {
      final progress = _progress;
      if (progress == null) return 'Measuring last-touched months…';
      return 'Last-touched ${progress.completedFiles}/'
          '${progress.totalFiles} files';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final legend = report == null ? null : widget.analysis.legendFor(report);
    return EScaffoldShell(
      contentMaxWidth: double.infinity,
      appBar: EAppHeader(
        eyebrow: 'LINE AGE',
        title: widget.analysis.title,
        subtitle: _headerSubtitle,
        accent: WorkbenchActionAccents.lineAge,
        actions: [
          if (report != null && legend != null)
            LineAgeMonthDetailHeaderAction(
              report: report,
              legend: legend,
              month: _selectedMonth,
              focusedFile: _focusedFile,
              emphasizedGroup: _emphasizedGroup(legend),
              onFocusFile: (file) => setState(() {
                _focusedFile = file;
                if (file != null) {
                  _hoveredGroup = null;
                  _selectedGroup = legend.resolveKey(file);
                }
              }),
              onHoverGroup: (group) => setState(() {
                _hoveredGroup = group;
                if (group != null) _focusedFile = null;
              }),
              onDismissed: () => _selectMonthAndGroup(null, null),
            ),
        ],
      ),
      body: _body(report: report, legend: legend),
    );
  }

  Widget _body({
    required LineAgeReport? report,
    required LineAgeLegend? legend,
  }) {
    if (_errorMessage != null && report == null) return _failedAnalysis();
    if (report != null && legend != null) {
      if (!_running && report.fileCount == 0) return _noCountedCode;
      return _chartWithRefresh(report, legend);
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: LineAgeBlameProgress(progress: _progress),
      ),
    );
  }

  static const _noCountedCode = EEmptyState(
    icon: Icons.bar_chart_rounded,
    title: 'No code to count',
    message:
        'List the folders that hold your code under user_code in this '
        'repo\u2019s ${UserCode.configFileName}.',
  );

  Widget _failedAnalysis() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _errorMessage!,
              style: EText.body.medium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => unawaited(_analyzeOrShowCached()),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chartWithRefresh(LineAgeReport report, LineAgeLegend legend) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_running) LineAgeRefreshBar(progress: _progress),
        Expanded(
          child: widget.analysis is FlutterLineAge
              ? _fleetChartsInScrubbedMonths(report, legend)
              : Padding(
                  padding: _chartPadding,
                  child: _lineAgeChart(report, legend),
                ),
        ),
      ],
    );
  }

  static const _chartPadding = EdgeInsets.fromLTRB(12, 4, 12, 12);

  /// Scrubber on top; the histogram fills the screen, and the repo share
  /// charts sit below it on the same month columns.
  Widget _fleetChartsInScrubbedMonths(
    LineAgeReport report,
    LineAgeLegend legend,
  ) {
    final EChartVisibleRange? shownRange = LineAgeMonthRangeScrubber.shownRange(
      report,
      draggedRange: _draggedRange,
      defaultStart: _fleetDefaultStart,
    );
    final LineAgeReport scrubbedReport = shownRange == null
        ? report
        : report.within(LineAgeMonthRangeScrubber.monthWindowOf(shownRange));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            12 + LineAgeHistogramGeometry.leftGutter,
            8,
            12 + LineAgeHistogramGeometry.rightGutter,
            0,
          ),
          child: LineAgeMonthRangeScrubber(
            report: report,
            legend: legend,
            draggedRange: _draggedRange,
            defaultStart: _fleetDefaultStart,
            onVisibleRangeChanged: (visibleRange) =>
                setState(() => _draggedRange = visibleRange),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: constraints.maxHeight,
                    child: Padding(
                      padding: _chartPadding,
                      child: _lineAgeChart(scrubbedReport, legend),
                    ),
                  ),
                  Padding(
                    padding: _chartPadding,
                    child: RepoSharesChart(
                      report: scrubbedReport,
                      legend: legend,
                      selectedMonth: _selectedMonth?.month,
                      emphasizedRepo: _emphasizedGroup(legend),
                      onRepoHovered: _hoverGroupInCharts,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _hoverGroupInCharts(String? group) {
    if (group == _hoveredGroup) return;
    setState(() => _hoveredGroup = group);
  }

  Widget _lineAgeChart(LineAgeReport report, LineAgeLegend legend) {
    return LineAgeChart(
      report: report,
      legend: legend,
      selectedMonth: _selectedMonth,
      selectedGroup: _selectedGroup,
      emphasizedGroup: _emphasizedGroup(legend),
      onMonthAndGroupSelected: _selectMonthAndGroup,
      onGroupHovered: _hoverGroupInCharts,
    );
  }
}
