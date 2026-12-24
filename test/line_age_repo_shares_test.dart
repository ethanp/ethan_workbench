import 'package:clock/clock.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:workbench/line_age/line_age_histogram_emphasis.dart';
import 'package:workbench/line_age/line_age_histogram_geometry.dart';
import 'package:workbench/line_age/line_age_legend.dart';
import 'package:workbench/line_age/line_age_month_range_scrubber.dart';
import 'package:workbench/line_age/line_age_repo_groups.dart';
import 'package:workbench/line_age/line_age_report.dart';
import 'package:workbench/line_age/repo_share_panes.dart';
import 'package:workbench/line_age/repo_shares_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  LineAgeReport repoReport(
    String repoName, {
    required Map<String, int> lastTouchedByMonth,
    required Map<String, int> projectSizeByMonth,
  }) {
    final int totalLines = lastTouchedByMonth.values.fold(
      0,
      (sum, lines) => sum + lines,
    );
    return LineAgeReport(
      repoName: repoName,
      months: [
        for (final MapEntry(key: month, value: lines)
            in lastTouchedByMonth.entries)
          LineAgeMonth(
            month: month,
            totalLines: lines,
            segments: [LineAgeSegment(file: 'lib/a.dart', lineCount: lines)],
          ),
      ],
      totalLinesByFile: {'lib/a.dart': totalLines},
      totalLines: totalLines,
      fileCount: 1,
      projectSizeByMonth: ProjectSizeByMonth(
        linesByYearMonth: projectSizeByMonth,
      ),
    );
  }

  final LineAgeReport fleet = LineAgeReport.acrossRepos([
    repoReport(
      'repo_a',
      lastTouchedByMonth: {'2026-01': 30, '2026-03': 10},
      projectSizeByMonth: {'2026-01': 300, '2026-02': 300, '2026-03': 310},
    ),
    repoReport(
      'repo_b',
      lastTouchedByMonth: {'2026-01': 10},
      projectSizeByMonth: {'2026-02': 100, '2026-03': 90},
    ),
  ]);

  test('a fleet report keeps each repo project size beside the sum', () {
    expect(fleet.projectSizeByRepo.keys, ['repo_a', 'repo_b']);
    expect(fleet.projectSizeByRepo['repo_b']!.at('2026-02'), 100);
    expect(fleet.projectSizeByMonth.at('2026-02'), 400);
  });

  test('within narrows the timeline to exactly the window months', () {
    final LineAgeReport narrowed = fleet.within(
      const LineAgeMonthWindow(firstMonth: '2026-02', lastMonth: '2026-03'),
    );
    expect(narrowed.timelineMonths.map((month) => month.month), [
      '2026-02',
      '2026-03',
    ]);
    expect(narrowed.months.map((month) => month.month), ['2026-03']);
    expect(narrowed.projectSizeByRepo['repo_a']!.linesByYearMonth.keys, [
      '2026-02',
      '2026-03',
    ]);
    expect(narrowed.totalLines, fleet.totalLines);
  });

  test('the scrubber window covers every month its days touch', () {
    expect(
      LineAgeMonthRangeScrubber.monthWindowOf(
        EChartVisibleRange(
          start: DateTime(2026, 1, 20),
          end: DateTime(2026, 3, 2),
        ),
      ),
      const LineAgeMonthWindow(firstMonth: '2026-01', lastMonth: '2026-03'),
    );
  });

  test('before a drag the window runs from the default start to today', () {
    withClock(Clock.fixed(DateTime(2026, 3, 20)), () {
      expect(
        LineAgeMonthRangeScrubber.shownRange(
          fleet,
          draggedRange: null,
          defaultStart: DateTime(2026, 2),
        ),
        EChartVisibleRange(
          start: DateTime(2026, 2),
          end: DateTime(2026, 3, 20),
        ),
      );
      expect(
        LineAgeMonthRangeScrubber.shownRange(
          fleet,
          draggedRange: null,
          defaultStart: DateTime(2024, 11),
        )!.start,
        DateTime(2026, 1),
        reason: 'a default before the first month starts at the first month',
      );
      final dragged = EChartVisibleRange(
        start: DateTime(2026, 1, 5),
        end: DateTime(2026, 1, 25),
      );
      expect(
        LineAgeMonthRangeScrubber.shownRange(
          fleet,
          draggedRange: dragged,
          defaultStart: DateTime(2026, 2),
        ),
        dragged,
      );
    });
  });

  test('share panes read each repo lines for a month', () {
    final legend = LineAgeLegend.groupedBy(LineAgeRepoGroups.keyForFile, fleet);
    final geometry = LineAgeHistogramGeometry(const Size(800, 560));
    const emphasis = LineAgeHistogramEmphasis(
      hoveredMonth: null,
      selectedMonth: null,
      emphasizedGroup: null,
    );
    final LineAgeMonth january = fleet.timelineMonths.first;
    final projectSizeShares = ProjectSizeSharePane(
      report: fleet,
      geometry: geometry,
      columns: geometry.columnsFor(fleet.timelineMonths.length),
      emphasis: emphasis,
      legend: legend,
      plot: Rect.zero,
      titleY: 0,
    );
    final lastTouchedShares = LastTouchedSharePane(
      report: fleet,
      geometry: geometry,
      columns: geometry.columnsFor(fleet.timelineMonths.length),
      emphasis: emphasis,
      legend: legend,
      plot: Rect.zero,
      titleY: 0,
    );
    expect(projectSizeShares.linesByRepoIn(january), {
      'repo_a': 300,
      'repo_b': 0,
    });
    expect(lastTouchedShares.linesByRepoIn(january), {
      'repo_a': 30,
      'repo_b': 10,
    });
  });

  testWidgets('the share charts paint with a month that has no lines', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RepoSharesChart(
            report: fleet,
            legend: LineAgeLegend.groupedBy(
              LineAgeRepoGroups.keyForFile,
              fleet,
            ),
            selectedMonth: '2026-02',
            emphasizedRepo: 'repo_b',
            onRepoHovered: (_) {},
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
