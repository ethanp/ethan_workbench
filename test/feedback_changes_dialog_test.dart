import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/commit/landed_repo.dart';
import 'package:workbench/commit/uncommitted_change_counts.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/feedback/feedback_changes.dart';
import 'package:workbench/feedback/feedback_detail.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/landed_header_button.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/line_age/line_age_analysis.dart';
import 'package:workbench/line_age/line_age_report.dart';
import 'package:workbench/projects/source_repos.dart';
import 'package:workbench/projects/workbench_project.dart';

import 'support/feedback_service_sample.dart';

/// The Changes button of an item's heading and the diff it opens.
void main() {
  setUpAll(() async {
    await ETheme.loadAssetsForWidgetTests();
    // The diff's font, which would otherwise draw as blocks.
    final codeFont = FontLoader('SeriousShanns Nerd Font Mono')
      ..addFont(rootBundle.load('fonts/SeriousShannsNerdFontMono-Regular.otf'));
    await codeFont.load();
  });

  String fileDiff(String path, List<String> hunk) => [
    'diff --git a/$path b/$path',
    '--- a/$path',
    '+++ b/$path',
    ...hunk,
  ].join('\n');

  final changes = <String, Object?>{
    'commits': <Object?>[
      for (final repo in ['Flutter/workouts', 'Flutter/ethan_ui'])
        {'repo': repo, 'base': 'a' * 40, 'head': 'b' * 40},
    ],
    'repos': [
      {
        'repo': 'Flutter/workouts',
        'diff': [
          fileDiff('lib/session/rest_timer_bar.dart', [
            '@@ -8,9 +8,11 @@ class RestTimerBar extends StatelessWidget {',
            '   @override',
            '   Widget build(BuildContext context) {',
            '-    return Positioned(',
            '-      bottom: 0,',
            '-      child: _countdown(context),',
            '+    return SafeArea(',
            '+      top: false,',
            '+      child: Padding(',
            '+        padding: ELayout.pagePadding,',
            '+        child: _countdown(context),',
            '+      ),',
            '     );',
            '   }',
          ]),
          fileDiff('lib/session/session_screen.dart', [
            '@@ -40,4 +40,4 @@ Widget _sessionBody(WorkoutSession session) {',
            '--- an old comment',
            '-    return Stack(',
            '+    return Column(',
            '       children: [',
          ]),
          // A second run that could not be combined with the first.
          fileDiff('lib/session/session_screen.dart', [
            '@@ -90,2 +90,3 @@',
            '+      if (session.isResting) RestTimerBar(session: session),',
            '       ],',
          ]),
          fileDiff('lib/theme/timer_style.dart', [
            '@@ -1 +1 @@',
            '-const restTimerSize = 32.0;',
            '+const restTimerSize = 40.0;',
          ]),
          fileDiff('docs/product/PRODUCT.md', [
            '@@ -12 +12 @@',
            '-The rest timer floats.',
            '+The rest timer sits under the sets.',
          ]),
          fileDiff('test/session/rest_timer_test.dart', [
            '@@ -0,0 +1,900 @@',
            for (var line = 1; line <= 900; line++) '+// line $line',
          ]),
        ].join('\n'),
      },
      {
        'repo': 'Flutter/ethan_ui',
        'diff': fileDiff('lib/theme/e_layout.dart', [
          '@@ -3,2 +3,2 @@',
          '-  static const pagePadding = EdgeInsets.all(12);',
          '+  static const pagePadding = EdgeInsets.all(16);',
        ]),
      },
    ],
  };

  final resolved = ReceivedFeedback(
    id: 'resolved',
    app: 'workouts',
    message: 'The rest timer covers the last set.',
    sentAt: DateTime(2026, 12, 29),
    platform: 'iOS 430x932',
    status: FeedbackStatus.resolved,
    hasScreenshot: false,
    resolvedAt: DateTime(2026, 12, 30),
    resolution: 'Moved the rest timer under the set list.',
    changeCounts: const FeedbackChangeCounts(
      commitCount: 3,
      repoCount: 2,
      added: 909,
      removed: 5,
    ),
  );

  Future<void> openChanges(
    WidgetTester tester, {
    required EScreenFixture screen,
    Map<String, Object?>? served,
  }) async {
    screen.apply(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: SingleChildScrollView(
            child: FeedbackDetail(
              feedback: resolved,
              stage: null,
              service: sampleFeedbackService(changes: served),
              sourceRepos: _LandedSourceRepos(),
              listProjects: () async => [
                WorkbenchProject(
                  projectId: 'workouts',
                  name: 'workouts',
                  path: '/active/Flutter/workouts',
                  platforms: const {DeployPlatform.macos},
                  lastDeployedAt: {
                    DeployPlatform.macos: screenshotMoment.subtract(
                      const Duration(hours: 2),
                    ),
                  },
                ),
              ],
              appIcon: null,
              onFeedbackSelected: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Changes'));
    await tester.pumpAndSettle();
  }

  void repaint(Element element) {
    element.renderObject?.markNeedsPaint();
    element.visitChildren(repaint);
  }

  Future<void> updateScreenshot(WidgetTester tester, String name) async {
    if (!autoUpdateGoldenFiles) return;
    // Tests otherwise draw a popover's shadow as a solid black ring.
    debugDisableShadows = false;
    tester.binding.rootElement!.visitChildren(repaint);
    await tester.pump();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../screenshots/$name.png'),
    );
    debugDisableShadows = true;
  }

  test('only a GitHub remote has a page, without its credentials', () {
    for (final remote in [
      'git@github.com:someone/workouts.git',
      'https://github.com/someone/workouts',
      'ssh://git@github.com/someone/workouts.git',
      'https://token@github.com/someone/workouts.git',
    ]) {
      expect(
        '${LandedRepo.gitHubPageOfRemote(remote)}',
        'https://github.com/someone/workouts',
      );
    }
    expect(LandedRepo.gitHubPageOfRemote('git@example.com:a/b.git'), isNull);
    expect(const CommitRun(base: '--all', head: 'HEAD').namesCommits, isFalse);
  });

  test('a file of two runs reads as one, removed comments included', () {
    final FeedbackChanges read = FeedbackChanges.fromJson(changes);
    final screenFile = read.repos.first.files[1];
    expect(read.fileCount, 6);
    expect((screenFile.added, screenFile.removed), (2, 2));
    expect(screenFile.lines.map((line) => line.patchLine), [
      '@@ -40,4 +40,4 @@ Widget _sessionBody(WorkoutSession session) {',
      '--- an old comment',
      '-    return Stack(',
      '+    return Column(',
      '       children: [',
      '@@ -90,2 +90,3 @@',
      '+      if (session.isResting) RestTimerBar(session: session),',
      '       ],',
    ]);
  });

  testWidgetsAtScreenshotMoment(
    'the Mac lists the files by repo beside their diffs',
    (tester) async {
      await openChanges(
        tester,
        screen: EScreenFixture.macWindow(width: 1440, height: 900),
        served: changes,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('3 commits'), findsOneWidget);
      expect(
        find.widgetWithText(LandedHeaderButton, 'workouts'),
        findsOneWidget,
      );
      expect(find.text('workouts'), findsAtLeast(1));
      expect(find.text('ethan_ui'), findsAtLeast(1));
      // A folder that only holds the next one shares its row.
      for (final folder in ['docs/product', 'lib', 'session', 'test/session']) {
        expect(find.text(folder), findsOneWidget);
      }
      expect(find.text('docs'), findsNothing);
      await updateScreenshot(tester, 'feedback-changes-mac');

      await tester.tap(find.text('3 commits'));
      await tester.pumpAndSettle();
      expect(
        find.text('Keep the rest timer above the home bar'),
        findsOneWidget,
      );
      await updateScreenshot(tester, 'feedback-changes-mac-commits');
      await tester.tapAt(const Offset(1400, 860));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(LandedHeaderButton, 'workouts'));
      await tester.pumpAndSettle();
      expect(find.text('18.4k'), findsOneWidget);
      expect(find.text('2h ago'), findsOneWidget);
      expect(find.text('Clean'), findsOneWidget);
      expect(find.text('GitHub'), findsOneWidget);
      await updateScreenshot(tester, 'feedback-changes-mac-repo');
      await tester.tapAt(const Offset(1400, 860));
      await tester.pumpAndSettle();

      await tester.tap(find.text('rest_timer_test.dart'));
      await tester.pumpAndSettle();
      final Finder showAll = find.text('Show all 901 lines');
      await tester.ensureVisible(showAll);
      await tester.tap(showAll);
      await tester.pumpAndSettle();
      // Picking another file leaves the long one whole.
      await tester.tap(find.text('e_layout.dart'));
      await tester.pumpAndSettle();
      expect(showAll, findsNothing);
    },
  );

  testWidgetsAtScreenshotMoment(
    'a narrow Mac window keeps both columns readable',
    (tester) async {
      await openChanges(
        tester,
        screen: EScreenFixture.macWindow(width: 900, height: 700),
        served: changes,
      );
      expect(tester.takeException(), isNull);
      await updateScreenshot(tester, 'feedback-changes-mac-narrow');
    },
  );

  testWidgetsAtScreenshotMoment(
    'the phone fills the screen with the diffs under each repo',
    (tester) async {
      await openChanges(
        tester,
        screen: EScreenFixture.ethansIphone,
        served: changes,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('workouts'), findsAtLeast(1));
      await updateScreenshot(tester, 'feedback-changes-iphone');

      // A shared package nothing deploys says so by leaving the figure out.
      await tester.tap(find.text('ethan_ui').last);
      await tester.pumpAndSettle();
      expect(find.text('deployed'), findsNothing);
      await tester.tapAt(const Offset(5, 840));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(LandedHeaderButton, 'workouts'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await updateScreenshot(tester, 'feedback-changes-iphone-repo');
    },
  );

  testWidgetsAtScreenshotMoment(
    'a diff that cannot be read can be asked for again',
    (tester) async {
      await openChanges(tester, screen: EScreenFixture.ethansIphone);
      expect(find.text('The changes could not be read'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    },
  );
}

/// A Mac whose checkouts are all on GitHub, clean and measured.
class _LandedSourceRepos() implements SourceRepos {
  @override
  Future<LandedRepo> landedRepo(String repoPath, List<CommitRun> runs) async {
    expect(runs, hasLength(1));
    return LandedRepo(
      gitRoot: '/active/$repoPath',
      gitHubPage: Uri.parse(
        'https://github.com/someone/${repoPath.split('/').last}',
      ),
      commits: [
        LandedCommit(
          sha: 'c' * 40,
          subject: repoPath.endsWith('workouts')
              ? 'Keep the rest timer above the home bar'
              : 'Widen the page padding',
        ),
      ],
      uncommitted: UncommittedChangeCounts.clean,
    );
  }

  @override
  String? gitRootOf(String projectPath) => projectPath;

  @override
  LineAgeAnalysis lineAgeOf(String gitRoot) => _MeasuredLineAge();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MeasuredLineAge() extends LineAgeAnalysis {
  @override
  String get title => 'workouts';

  @override
  bool get comparesRepos => false;

  @override
  Map<String, String>? domainByFile(LineAgeReport report) => null;

  @override
  String? extraCaption(LineAgeReport report) => null;

  @override
  void cancel() {}

  @override
  Future<LineAgeReport> analyzeOrCached({
    void Function(LineAgeProgress progress)? onProgress,
    void Function(LineAgeReport partial)? onPartialReport,
  }) async {
    const sizes = [9100, 10400, 11200, 12600, 13100, 14800, 15100, 16800];
    final now = screenshotMoment;
    String monthsAgo(int count) =>
        DateTime(now.year, now.month - count).yearMonthKey;
    return LineAgeReport(
      repoName: 'workouts',
      months: [
        for (var ago = 11; ago >= 0; ago--)
          LineAgeMonth(
            month: monthsAgo(ago),
            totalLines: ago == 0 ? 5200 : 500 + (ago * 370) % 1400,
            segments: const [],
          ),
      ],
      totalLinesByFile: const {'lib/a.dart': 18400},
      totalLines: 18400,
      fileCount: 1,
      projectSizeByMonth: ProjectSizeByMonth(
        linesByYearMonth: {
          for (final (index, lineCount) in [...sizes, 18400].indexed)
            monthsAgo(sizes.length - index): lineCount,
        },
      ),
    );
  }
}
