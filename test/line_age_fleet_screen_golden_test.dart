import 'package:clock/clock.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing/e_screen_fixture.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:workbench/line_age/flutter_line_age.dart';
import 'package:workbench/line_age/line_age_chart.dart';
import 'package:workbench/line_age/line_age_month_detail_panel.dart';
import 'package:workbench/line_age/line_age_month_range_scrubber.dart';
import 'package:workbench/line_age/line_age_report.dart';
import 'package:workbench/line_age/line_age_screen.dart';
import 'package:workbench/line_age/repo_shares_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The fleet timeline runs through the current month, so every test pins it.
final _today = DateTime(2026, 9, 15);

void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

  Future<void> pumpFleetScreen(WidgetTester tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // One pixel per point. The test view's default of three makes each golden
    // nine times the pixels to encode, which was most of this file's run.
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.binding.setSurfaceSize(const Size(1300, 900));
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        home: LineAgeScreen(analysis: _SampleFleet()),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
  }

  Future<void> scrollToRepoShares(WidgetTester tester) async {
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -2000),
    );
    await tester.pumpAndSettle();
  }

  Future<TestGesture> mouseAt(WidgetTester tester, Offset position) async {
    final TestGesture mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(position);
    await tester.pump();
    return mouse;
  }

  List<String> timelineOf(LineAgeReport report) =>
      report.timelineMonths.mapL((month) => month.month);

  /// Repos the legend shows dimmed.
  List<String> dimmedInLegend(WidgetTester tester) => [
    for (final EChartLegendEntry entry
        in tester.widget<EChartLegend>(find.byType(EChartLegend)).entries)
      if (entry.dimmed) entry.label,
  ];

  testWidgets('selected month shows the full file count and project size', (
    tester,
  ) async {
    await withClock(Clock.fixed(_today), () async {
      await pumpFleetScreen(tester);
      final LineAgeChart chart = tester.widget(find.byType(LineAgeChart));
      chart.onMonthAndGroupSelected(chart.report.months.last, null);
      await tester.pumpAndSettle();
      for (final double width in <double>[1300, 390]) {
        await tester.binding.setSurfaceSize(Size(width, 900));
        await tester.pumpAndSettle();
        final Finder caption = find.textContaining('last-touched · 3 files ·');
        expect(
          tester.renderObject<RenderParagraph>(caption).didExceedMaxLines,
          isFalse,
        );
      }
    });
  });

  testWidgets('a phone shows the fleet, then a tapped month and its files', (
    tester,
  ) async {
    await withClock(Clock.fixed(_today), () async {
      await pumpFleetScreen(tester);
      EScreenFixture.ethansIphone.apply(tester);
      await tester.binding.setSurfaceSize(null);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/line_age_fleet_iphone.png'),
      );
      final LineAgeChart chart = tester.widget(find.byType(LineAgeChart));
      chart.onMonthAndGroupSelected(chart.report.months.last, null);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final Rect fileList = tester.getRect(find.byType(LineAgeMonthFileList));
      expect(fileList.left, greaterThanOrEqualTo(0));
      expect(
        fileList.right,
        lessThanOrEqualTo(EScreenFixture.ethansIphone.logicalSize.width),
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/line_age_fleet_iphone_month.png'),
      );
    });
  });

  testWidgets('fleet screen opens on Nov 2024 through today', (tester) async {
    await withClock(Clock.fixed(_today), () async {
      await pumpFleetScreen(tester);
      final List<String> histogramMonths = timelineOf(
        tester.widget<LineAgeChart>(find.byType(LineAgeChart)).report,
      );
      expect(histogramMonths.first, '2024-11');
      expect(histogramMonths.last, '2026-09');
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/line_age_fleet_default_window.png'),
      );
    });
  });

  testWidgets('repo share charts sit under the histogram on its months', (
    tester,
  ) async {
    await withClock(Clock.fixed(_today), () async {
      await pumpFleetScreen(tester);
      await scrollToRepoShares(tester);
      expect(
        timelineOf(
          tester.widget<RepoSharesChart>(find.byType(RepoSharesChart)).report,
        ),
        timelineOf(
          tester.widget<LineAgeChart>(find.byType(LineAgeChart)).report,
        ),
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/line_age_fleet_repo_shares.png'),
      );
    });
  });

  testWidgets(
    'dragging the scrubber start narrows every chart to later months',
    (tester) async {
      await withClock(Clock.fixed(_today), () async {
        await pumpFleetScreen(tester);
        final Rect scrubber = tester.getRect(
          find.byType(LineAgeMonthRangeScrubber),
        );
        // The window's start handle sits at Nov 1 2024 on the Jan 2024 to
        // today axis.
        final double defaultStartFraction =
            DateTime(2024, 11).difference(DateTime(2024)).inDays /
            _today.difference(DateTime(2024)).inDays;
        await tester.dragFrom(
          Offset(
            scrubber.left + scrubber.width * defaultStartFraction + 1,
            scrubber.center.dy,
          ),
          Offset(scrubber.width * 0.4, 0),
        );
        await tester.pumpAndSettle();

        final List<String> histogramMonths = timelineOf(
          tester.widget<LineAgeChart>(find.byType(LineAgeChart)).report,
        );
        expect(histogramMonths.first.compareTo('2025-06'), greaterThan(0));
        expect(histogramMonths.last, '2026-09');
        expect(
          timelineOf(
            tester.widget<RepoSharesChart>(find.byType(RepoSharesChart)).report,
          ),
          histogramMonths,
        );
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/line_age_fleet_scrubbed.png'),
        );
      });
    },
  );

  testWidgets('hovering a share band highlights that repo everywhere', (
    tester,
  ) async {
    await withClock(Clock.fixed(_today), () async {
      await pumpFleetScreen(tester);
      await scrollToRepoShares(tester);
      // Top of the project size share pane, late in the window: the band
      // stacked last in the legend.
      final Rect sharesChart = tester.getRect(find.byType(RepoSharesChart));
      await mouseAt(
        tester,
        Offset(
          sharesChart.left + sharesChart.width * 0.8,
          sharesChart.top + 40,
        ),
      );

      final String? hoveredRepo = tester
          .widget<RepoSharesChart>(find.byType(RepoSharesChart))
          .emphasizedRepo;
      expect(hoveredRepo, isNotNull);
      expect(
        tester.widget<LineAgeChart>(find.byType(LineAgeChart)).emphasizedGroup,
        hoveredRepo,
      );
      expect(
        dimmedInLegend(tester),
        unorderedEquals(
          ['repo_a', 'repo_b', 'repo_c'].whereL((repo) => repo != hoveredRepo),
        ),
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/line_age_fleet_share_band_hovered.png'),
      );
    });
  });

  testWidgets('hovering a legend repo highlights it in the share charts', (
    tester,
  ) async {
    await withClock(Clock.fixed(_today), () async {
      await pumpFleetScreen(tester);
      await scrollToRepoShares(tester);
      await mouseAt(tester, tester.getCenter(find.text('repo_c')));

      expect(
        tester
            .widget<RepoSharesChart>(find.byType(RepoSharesChart))
            .emphasizedRepo,
        'repo_c',
      );
      expect(dimmedInLegend(tester), unorderedEquals(['repo_a', 'repo_b']));
    });
  });
}

/// Three repos over Jan 2024 – Aug 2026, starting at different months; no
/// repo has last-touched lines in Oct 2025, so that month is blank.
class _SampleFleet() extends FlutterLineAge {
  this : super(flutterRoots: const []);

  @override
  String? extraCaption(LineAgeReport report) => '3 repos';

  @override
  Future<LineAgeReport> analyzeOrCached({
    void Function(LineAgeProgress progress)? onProgress,
    void Function(LineAgeReport partial)? onPartialReport,
  }) async {
    return LineAgeReport.acrossRepos([
      _sampleRepo('repo_a', seed: 7, firstMonthIndex: 0),
      _sampleRepo('repo_b', seed: 3, firstMonthIndex: 2),
      _sampleRepo('repo_c', seed: 11, firstMonthIndex: 6),
    ]);
  }

  static const _monthCount = 32;
  static const _blankMonthIndex = 21;

  LineAgeReport _sampleRepo(
    String repoName, {
    required int seed,
    required int firstMonthIndex,
  }) {
    final months = <LineAgeMonth>[];
    final projectSizeByYearMonth = <String, int>{};
    var projectSize = 0;
    for (
      var monthIndex = firstMonthIndex;
      monthIndex < _monthCount;
      monthIndex++
    ) {
      final String yearMonth = DateTime(2024, monthIndex + 1).yearMonthKey;
      final int lastTouchedLines = monthIndex == _blankMonthIndex
          ? 0
          : (seed * (monthIndex % 5 + 1) * 37) % 900 + 50;
      projectSize += lastTouchedLines;
      projectSizeByYearMonth[yearMonth] = projectSize;
      if (lastTouchedLines == 0) continue;
      months.add(
        LineAgeMonth(
          month: yearMonth,
          totalLines: lastTouchedLines,
          segments: [
            LineAgeSegment(file: 'lib/main.dart', lineCount: lastTouchedLines),
          ],
        ),
      );
    }
    return LineAgeReport(
      repoName: repoName,
      months: months,
      totalLinesByFile: {'lib/main.dart': projectSize},
      totalLines: projectSize,
      fileCount: 1,
      projectSizeByMonth: ProjectSizeByMonth(
        linesByYearMonth: projectSizeByYearMonth,
      ),
    );
  }
}
