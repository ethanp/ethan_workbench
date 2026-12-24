import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/deploy/deploy.dart';
import 'package:workbench/deploy/deploy_failure.dart';
import 'package:workbench/deploy/deploy_history_screen.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/deploy/job_screen.dart';
import 'package:workbench/projects/workbench_project.dart';

import 'support/projects_screen_sample.dart';

/// The History tab on the phone and on the Mac: no text may be cut off, a
/// failed deploy can be done again from it, and earlier batches open.
void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

  DeployRunRecord deploy(
    String projectName,
    DeployPlatform platform, {
    required Duration startedAgo,
    Duration took = const Duration(seconds: 62),
    DeployFailure? failure,
    bool cancelled = false,
    bool unchanged = false,
    String? runId,
  }) {
    final DateTime startedAt = DateTime.now().subtract(startedAgo);
    return DeployRunRecord(
      runId: runId ?? '$projectName-${platform.name}-${startedAgo.inSeconds}',
      projectId: projectName,
      projectName: projectName,
      platform: platform,
      force: false,
      status: failure != null || cancelled
          ? DeployJobStatus.failed
          : DeployJobStatus.succeeded,
      startedAt: startedAt,
      finishedAt: startedAt.add(took),
      failure: failure,
      cancelled: cancelled,
      stageDurations: unchanged
          ? const {'checking': Duration(milliseconds: 120)}
          : const {},
    );
  }

  const ios = DeployPlatform.ios;
  const macos = DeployPlatform.macos;

  /// Ten apps deployed one after another, two of them failing, then earlier
  /// batches of every kind.
  List<DeployRunRecord> fleetHistory() {
    const latestBatch = [
      ('workouts', macos),
      ('workouts', ios),
      ('workbench', macos),
      ('workbench', ios),
      ('weather', macos),
      ('weather', ios),
      ('viant_macos', macos),
      ('viant_ios', ios),
      ('stocks', macos),
      ('stocks', ios),
      ('health', ios),
      ('finances', macos),
      ('finances', ios),
      ('books', ios),
    ];
    const failures = {
      ('health', ios): DeployFailure(
        step: DeployFailureStep.install,
        reason: 'No physical iPhone connected',
      ),
      ('workouts', ios): DeployFailure(
        step: DeployFailureStep.build,
        reason: 'Could not resolve package dependencies',
      ),
    };
    return [
      for (final (index, (projectName, platform)) in latestBatch.indexed)
        deploy(
          projectName,
          platform,
          startedAgo: Duration(minutes: 10 + index, seconds: 5),
          took: Duration(seconds: 48 + index * 2),
          failure: failures[(projectName, platform)],
        ),
      deploy(
        'workbench',
        macos,
        startedAgo: const Duration(minutes: 70),
        took: Duration.zero,
        unchanged: true,
      ),
      deploy('viant_macos', macos, startedAgo: const Duration(hours: 24)),
      deploy(
        'viant_ios',
        ios,
        startedAgo: const Duration(hours: 24, minutes: 2),
      ),
      deploy('finances', ios, startedAgo: const Duration(hours: 30)),
      deploy(
        'workouts',
        macos,
        startedAgo: const Duration(days: 3),
        cancelled: true,
      ),
      deploy(
        'workouts',
        ios,
        startedAgo: const Duration(days: 3, hours: 2),
        failure: failures[('health', ios)],
      ),
      deploy(
        'a_project_with_a_very_long_name',
        ios,
        startedAgo: const Duration(days: 40),
        took: const Duration(minutes: 12, seconds: 5),
      ),
    ];
  }

  Future<List<Deploy>> openHistory(
    WidgetTester tester, {
    required EScreenFixture screen,
    required List<DeployRunRecord> history,
    ValueChanged<int>? onLatestBatchFailuresChanged,
  }) async {
    screen.apply(tester);
    final SampleCheckouts checkouts = (await tester.runAsync(
      SampleCheckouts.create,
    ))!;
    addTearDown(checkouts.delete);
    final deploysStarted = <Deploy>[];
    final List<WorkbenchProject> projects = checkouts.projects;
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        home: DeployHistoryScreen(
          trigger: sampleDeployTrigger(
            projects,
            deployHistory: history,
            activeJob: SampleFleetActivity.ongoingDeploy(),
            startDeploy: ({required projectId, required deploy}) async {
              deploysStarted.add(deploy);
              return SampleFleetActivity.ongoingDeploy();
            },
          ),
          onLatestBatchFailuresChanged: onLatestBatchFailuresChanged,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await checkouts.precacheIcons(tester);
    // The history screen polls on a timer; end it before the test ends.
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    return deploysStarted;
  }

  void expectNoTextCutOff(WidgetTester tester) {
    expect(tester.takeException(), isNull);
    expect([
      for (final RenderParagraph paragraph in tester.renderObjectList(
        find.byType(RichText),
      ))
        if (paragraph.didExceedMaxLines) paragraph.text.toPlainText(),
    ], isEmpty);
  }

  /// Rows show clock times, so a picture taken now differs from one taken an
  /// hour ago. It is written with `--update-goldens` and never compared.
  Future<void> updateScreenshot(WidgetTester tester, String name) async {
    if (!autoUpdateGoldenFiles) return;
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../screenshots/$name.png'),
    );
  }

  testWidgets('the phone leads with the latest batch', (tester) async {
    final failureCounts = <int>[];
    await openHistory(
      tester,
      screen: EScreenFixture.ethansIphone,
      history: fleetHistory(),
      onLatestBatchFailuresChanged: failureCounts.add,
    );
    expect(find.text('2 of 14 deploys failed'), findsOneWidget);
    expect(find.text('No physical iPhone connected'), findsOneWidget);
    expect(failureCounts, [2]);
    expectNoTextCutOff(tester);
    await updateScreenshot(tester, 'history-iphone14promax');
  });

  testWidgets('a failed install is installed again, a failed build deployed', (
    tester,
  ) async {
    final List<Deploy> deploysStarted = await openHistory(
      tester,
      screen: EScreenFixture.ethansIphone,
      history: fleetHistory(),
    );
    await tester.tap(find.text('Install again'));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Deploy again'));
    await tester.pump();
    expect(deploysStarted.map((deploy) => deploy.installStep.existingBuild), [
      true,
      false,
    ]);
  });

  testWidgets('an earlier batch opens on its own page on the phone', (
    tester,
  ) async {
    await openHistory(
      tester,
      screen: EScreenFixture.ethansIphone,
      history: fleetHistory(),
    );
    await tester.scrollUntilVisible(
      find.text('1 failed'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('1 failed'));
    await tester.pumpAndSettle();
    expect(find.text('Deploy failed'), findsOneWidget);
    // workouts went to the iPhone again in the latest batch.
    expect(find.text('Deployed again since'), findsOneWidget);
    expect(find.text('Install again'), findsNothing);
    expectNoTextCutOff(tester);
    await updateScreenshot(tester, 'history-earlier-batch-iphone14promax');
  });

  testWidgets('the Mac shows batches beside the selected one', (tester) async {
    await openHistory(
      tester,
      screen: EScreenFixture.macWindow(width: 1440, height: 900),
      history: fleetHistory(),
    );
    expect(find.text('2 of 14 deploys failed'), findsOneWidget);
    expectNoTextCutOff(tester);
    await updateScreenshot(tester, 'history-mac');

    await tester.tap(find.text('1 cancelled'));
    await tester.pump();
    expect(find.text('Deploy cancelled'), findsOneWidget);
    expect(find.text('2 of 14 deploys failed'), findsNothing);
  });

  testWidgets('a deploy log opens over the batch on the Mac', (tester) async {
    await openHistory(
      tester,
      screen: EScreenFixture.macWindow(width: 1440, height: 900),
      history: [
        deploy(
          'finances',
          ios,
          startedAgo: const Duration(minutes: 3),
          runId: SampleFleetActivity.ongoingDeploy().jobId,
        ),
      ],
    );
    await tester.tap(find.text('1:02'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(DeployJobDetail), findsOneWidget);
    expect(find.text('Deploy succeeded'), findsNothing);
    await tester.tap(find.byTooltip('Close Deploy'));
    await tester.pump();
    expect(find.text('Deploy succeeded'), findsOneWidget);
  });

  testWidgets('the narrowest two-pane window cuts nothing off', (tester) async {
    await openHistory(
      tester,
      screen: EScreenFixture.macWindow(width: 900, height: 700),
      history: fleetHistory(),
    );
    expectNoTextCutOff(tester);
  });

  testWidgets('no failures, no count on the tab', (tester) async {
    final failureCounts = <int>[];
    await openHistory(
      tester,
      screen: EScreenFixture.ethansIphone,
      history: [deploy('books', ios, startedAgo: const Duration(minutes: 3))],
      onLatestBatchFailuresChanged: failureCounts.add,
    );
    expect(find.text('Deploy succeeded'), findsOneWidget);
    expect(failureCounts, isEmpty);
  });
}
