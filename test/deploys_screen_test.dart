import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/deploy/deploy.dart';
import 'package:workbench/deploy/deploy_batch_apps.dart';
import 'package:workbench/deploy/deploy_batch_list.dart';
import 'package:workbench/deploy/deploy_checklist.dart';
import 'package:workbench/deploy/deploy_failure.dart';
import 'package:workbench/deploy/deploys_screen.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_queue.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/deploy/deploy_trigger.dart';
import 'package:workbench/deploy/deployed_changes.dart';
import 'package:workbench/deploy/job_screen.dart';
import 'package:workbench/projects/workbench_project.dart';

import 'support/projects_screen_sample.dart';
import 'support/screens_drawn_this_run.dart';

/// The Deploys screen on the phone and on the Mac: no text may be cut off, the
/// queue can be managed, a failed deploy can be done again, and earlier
/// batches open.
void main() {
  setUpAll(
    autoUpdateGoldenFiles
        ? ETheme.loadAssetsForWidgetTests
        : ETheme.loadFontsForWidgetTests,
  );

  DeployRunRecord deploy(
    String projectName,
    DeployPlatform platform, {
    required Duration startedAgo,
    Duration took = const Duration(seconds: 62),
    DeployFailure? failure,
    bool cancelled = false,
    bool unchanged = false,
    String? runId,
    DeployJobStatus? status,
    DeployedChanges? changes,
  }) {
    final DateTime startedAt = screenshotMoment.subtract(startedAgo);
    return DeployRunRecord(
      runId: runId ?? '$projectName-${platform.name}-${startedAgo.inSeconds}',
      projectId: projectName,
      projectName: projectName,
      platform: platform,
      force: false,
      status:
          status ??
          (cancelled
              ? DeployJobStatus.cancelled
              : failure != null
              ? DeployJobStatus.failed
              : DeployJobStatus.succeeded),
      startedAt: startedAt,
      finishedAt: startedAt.add(took),
      failure: failure,
      changes: changes,
      stageDurations: unchanged
          ? const {'checking': Duration(milliseconds: 120)}
          : const {},
    );
  }

  const ios = DeployPlatform.ios;
  const macos = DeployPlatform.macos;

  const sleepChart = SessionChanges(
    sessionId: 'sleep',
    title: 'Feedback 1a2b3c4d',
    fileCount: 6,
    hadUncommittedEdits: false,
    commitSubjects: [
      'Draw each night of sleep as its stages instead of one solid bar',
    ],
  );
  const sharedCards = SessionChanges(
    sessionId: 'cards',
    title: 'Redesign the cards every app uses, and their empty states',
    fileCount: 1,
    hadUncommittedEdits: true,
  );
  const changesByApp = {
    'health': DeployedChanges(
      sessions: [sleepChart, sharedCards],
      otherFileCount: 2,
    ),
    'finances': DeployedChanges(sessions: [sharedCards], otherFileCount: 0),
    'books': DeployedChanges(sessions: [], otherFileCount: 4),
  };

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
          changes: changesByApp[projectName],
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

  Future<List<Deploy>> openDeploys(
    WidgetTester tester, {
    required EScreenFixture screen,
    required List<DeployRunRecord> history,
    void Function(DateTime? startedBefore)? onHistoryPageRequested,
    DeployJob? ongoing,
    DeployQueue queue = const DeployQueue(),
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
        home: DeploysScreen(
          trigger: sampleDeployTrigger(
            projects,
            deployHistory: history,
            onHistoryPageRequested: onHistoryPageRequested,
            activeJob: ongoing,
            deployQueue: queue,
            startDeploy: ({required projectId, required deploy}) async {
              deploysStarted.add(deploy);
              return SampleFleetActivity.ongoingDeploy();
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await checkouts.precacheIcons(tester);
    // The screen polls on a timer; end it before the test ends.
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

  /// Written with `--update-goldens` and never compared. Drawing it again at
  /// another time gives the same pixels.
  Future<void> updateScreenshot(WidgetTester tester, String name) async {
    if (!autoUpdateGoldenFiles) return;
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../screenshots/$name.png'),
    );
  }

  testWidgetsAtScreenshotMoment('the phone leads with the latest batch', (
    tester,
  ) async {
    await openDeploys(
      tester,
      screen: EScreenFixture.ethansIphone,
      history: fleetHistory(),
    );
    expect(find.text('2 of 14 deploys failed'), findsOneWidget);
    expect(find.text('No physical iPhone connected'), findsOneWidget);
    // Named once for finances, though it went to both platforms.
    expect(find.textContaining('and their empty states'), findsNWidgets(2));
    expect(find.text('uncommitted edits'), findsNWidgets(2));
    expect(
      find.textContaining('each night of sleep as its stages'),
      findsOneWidget,
    );
    expectNoTextCutOff(tester);
    await updateScreenshot(tester, 'deploys-iphone14promax');
  });

  testWidgetsAtScreenshotMoment(
    'a failed install is installed again, a failed build deployed',
    (tester) async {
      final List<Deploy> deploysStarted = await openDeploys(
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
    },
  );

  testWidgetsAtScreenshotMoment(
    'a build the iPhone never got is a success that says so',
    (tester) async {
      await openDeploys(
        tester,
        screen: EScreenFixture.ethansIphone,
        history: [
          deploy('workouts', macos, startedAgo: const Duration(minutes: 3)),
          deploy(
            'workouts',
            ios,
            startedAgo: const Duration(minutes: 5),
            status: DeployJobStatus.notOnPhone,
          ),
        ],
      );
      expect(find.text('1 of 2 deploys not on iPhone'), findsOneWidget);
      expect(find.text('Away'), findsOneWidget);
      expect(find.text('Install again'), findsNothing);
      expectNoTextCutOff(tester);
      await updateScreenshot(tester, 'deploys-not-on-iphone');
    },
  );

  testWidgetsAtScreenshotMoment(
    'its job screen offers to install the build later',
    (tester) async {
      EScreenFixture.ethansIphone.apply(tester);
      final DateTime startedAt = screenshotMoment;
      final job = DeployJob(
        jobId: 'away',
        projectId: 'workouts',
        projectName: 'workouts',
        platform: ios,
        force: false,
        status: DeployJobStatus.notOnPhone,
        log: 'iPhone is not on the home network or a cable\n',
        createdAt: startedAt,
        finishedAt: startedAt,
        exitCode: 3,
        checklist: DeployChecklist.advanceToPhase(
          Deploy.full(platform: ios).plannedChecklist(),
          'notOnPhone',
          at: startedAt,
        ),
      );
      final deploysStarted = <Deploy>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: ETheme.material3Dark,
          debugShowCheckedModeBanner: false,
          home: JobScreen(
            trigger: sampleDeployTrigger(
              const [],
              startDeploy: ({required projectId, required deploy}) async {
                deploysStarted.add(deploy);
                return job;
              },
            ),
            initialJob: job,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Not on iPhone'), findsOneWidget);
      expectNoTextCutOff(tester);
      await updateScreenshot(tester, 'job-not-on-iphone');

      await tester.tap(find.text('Install on iPhone').last);
      await tester.pump();
      expect(deploysStarted.single.installStep.existingBuild, isTrue);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgetsAtScreenshotMoment(
    'a deploy says who asked for it and whose changes it holds',
    (tester) async {
      EScreenFixture.ethansIphone.apply(tester);
      final startedAt = screenshotMoment;
      await tester.pumpWidget(
        MaterialApp(
          theme: ETheme.material3Dark,
          debugShowCheckedModeBanner: false,
          home: JobScreen(
            trigger: sampleDeployTrigger(const []),
            initialJob: DeployJob(
              jobId: 'traced',
              projectId: 'health',
              projectName: 'health',
              platform: ios,
              force: false,
              status: DeployJobStatus.succeeded,
              log: 'Changed since the installed version:\n',
              createdAt: startedAt,
              finishedAt: startedAt,
              exitCode: 0,
              requestedBy: 'Claude session “Fix sleep chart”',
              changes: changesByApp['health'],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.text('Asked for by Claude session “Fix sleep chart”'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'Draw each night of sleep as its stages instead of one solid bar'
          '  6 files',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Feedback 1a2b3c4d'), findsNothing);
      expect(
        find.textContaining('and their empty states  1 file'),
        findsOneWidget,
      );
      expect(find.text('uncommitted edits'), findsOneWidget);
      expect(find.textContaining('No known session  2 files'), findsOneWidget);
      expectNoTextCutOff(tester);
      await updateScreenshot(tester, 'job-whose-changes-iphone');
    },
  );

  testWidgetsAtScreenshotMoment(
    'an earlier batch opens on its own page on the phone',
    (tester) async {
      await openDeploys(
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
      await updateScreenshot(tester, 'deploys-earlier-batch-iphone14promax');
    },
  );

  testWidgetsAtScreenshotMoment(
    'the Mac shows batches beside the selected one',
    (tester) async {
      await openDeploys(
        tester,
        screen: EScreenFixture.macWindow(width: 1440, height: 900),
        history: fleetHistory(),
      );
      expect(find.text('2 of 14 deploys failed'), findsOneWidget);
      expectNoTextCutOff(tester);
      await updateScreenshot(tester, 'deploys-mac');

      await tester.tap(find.text('1 cancelled'));
      await tester.pump();
      expect(find.text('Deploy cancelled'), findsOneWidget);
      expect(find.text('2 of 14 deploys failed'), findsNothing);
    },
  );

  testWidgetsAtScreenshotMoment(
    'a deploy log opens over the batch on the Mac',
    (tester) async {
      await openDeploys(
        tester,
        screen: EScreenFixture.macWindow(width: 1440, height: 900),
        history: [
          deploy(
            'books',
            ios,
            startedAgo: const Duration(minutes: 1),
            took: const Duration(seconds: 20),
          ),
          deploy(
            'finances',
            ios,
            startedAgo: const Duration(minutes: 3),
            runId: SampleFleetActivity.ongoingDeploy().jobId,
          ),
        ],
        ongoing: SampleFleetActivity.ongoingDeploy(),
      );
      await tester.tap(find.text('1:02'));
      await tester.pump();
      await tester.pump();
      expect(find.byType(DeployJobDetail), findsOneWidget);
      expect(find.text('Both deploys succeeded'), findsNothing);
      await tester.tap(find.byTooltip('Close Deploy'));
      await tester.pump();
      expect(find.text('Both deploys succeeded'), findsOneWidget);
    },
  );

  testWidgetsAtScreenshotMoment(
    'the narrowest two-pane window cuts nothing off',
    (tester) async {
      await openDeploys(
        tester,
        screen: EScreenFixture.macWindow(width: 900, height: 700),
        history: fleetHistory(),
      );
      expectNoTextCutOff(tester);
    },
  );

  testWidgetsAtScreenshotMoment(
    'a list row shows app icons and counts what does not fit',
    (tester) async {
      await openDeploys(
        tester,
        screen: EScreenFixture.macWindow(width: 900, height: 700),
        history: fleetHistory(),
      );
      final Finder list = find.byType(DeployBatchList);
      Finder inList(Finder finder) =>
          find.descendant(of: list, matching: finder);
      expect(inList(find.byTooltip('finances')), findsNWidgets(2));
      expect(inList(find.text('finances')), findsNothing);
      // No icon to show, so the name stands in.
      expect(
        inList(find.text('a_project_with_a_very_long_name')),
        findsOneWidget,
      );
      expectNoTextCutOff(tester);
    },
  );

  testWidgetsAtScreenshotMoment(
    'apps that do not fit on a phone row are counted',
    (tester) async {
      await openDeploys(
        tester,
        screen: EScreenFixture.ethansIphone,
        history: [
          deploy('books', ios, startedAgo: const Duration(minutes: 5)),
          for (var index = 0; index < 9; index++)
            deploy(
              'app_number_$index',
              ios,
              startedAgo: Duration(hours: 5, minutes: index),
            ),
        ],
      );
      final Finder apps = find.byType(DeployBatchApps);
      final int shown = find
          .descendant(of: apps, matching: find.textContaining('app_number_'))
          .evaluate()
          .length;
      expect(shown, inInclusiveRange(1, 8));
      expect(find.text('+${9 - shown}'), findsOneWidget);
      expectNoTextCutOff(tester);
    },
  );

  /// One deploy a day, so each is its own batch.
  List<DeployRunRecord> dailyHistory(int days) => [
    for (var day = 0; day < days; day++)
      deploy(
        day == days - 1 ? 'first_app' : 'books',
        ios,
        startedAgo: Duration(days: day, minutes: 5),
      ),
  ];

  for (final (deviceName, screen) in [
    ('phone', EScreenFixture.ethansIphone),
    ('Mac', EScreenFixture.macWindow(width: 1440, height: 900)),
  ].drawnThisRun) {
    testWidgetsAtScreenshotMoment(
      'scrolling on the $deviceName reaches the first deploy',
      (tester) async {
        await openDeploys(tester, screen: screen, history: dailyHistory(250));
        expect(find.text('first_app'), findsNothing);
        for (var drag = 0; drag < 60; drag++) {
          await tester.dragFrom(const Offset(150, 600), const Offset(0, -500));
          await tester.pump();
          await tester.pump();
        }
        expect(find.text('first_app'), findsOneWidget);
        expect(find.text('Loading older deploys'), findsNothing);
        // A refresh of the newest deploys keeps the older ones on screen.
        await tester.pump(const Duration(seconds: 4));
        await tester.pump();
        expect(find.text('first_app'), findsOneWidget);
        expectNoTextCutOff(tester);
      },
    );
  }

  testWidgetsAtScreenshotMoment(
    'one long batch loads on until the list has more to show',
    (tester) async {
      await openDeploys(
        tester,
        screen: EScreenFixture.ethansIphone,
        history: [
          for (var index = 0; index < 220; index++)
            deploy('books', ios, startedAgo: Duration(minutes: 5 + index * 2)),
          deploy('first_app', ios, startedAgo: const Duration(days: 9)),
        ],
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(find.text('first_app'), findsOneWidget);
    },
  );

  testWidgetsAtScreenshotMoment(
    'older deploys that fail to load wait for Try again',
    (tester) async {
      var isFailing = true;
      var olderRequests = 0;
      await openDeploys(
        tester,
        screen: EScreenFixture.macWindow(width: 1440, height: 900),
        history: dailyHistory(101),
        onHistoryPageRequested: (startedBefore) {
          if (startedBefore == null) return;
          olderRequests++;
          if (isFailing) throw StateError('no answer');
        },
      );
      for (var drag = 0; drag < 20; drag++) {
        await tester.dragFrom(const Offset(150, 600), const Offset(0, -500));
        await tester.pump();
        await tester.pump();
      }
      expect(olderRequests, 1);
      isFailing = false;
      await tester.tap(find.text('Could not load older deploys. Try again'));
      await tester.pump();
      await tester.pump();
      expect(find.text('first_app'), findsOneWidget);
    },
  );

  DeployJob queuedJob(
    String projectName,
    DeployPlatform platform, {
    AgentWait? hold,
  }) => DeployJob(
    jobId: '$projectName-${platform.name}-waiting',
    projectId: projectName,
    projectName: projectName,
    platform: platform,
    force: projectName == 'a_project_with_a_very_long_name',
    status: DeployJobStatus.waiting,
    hold: hold,
    requestedBy: hold == null
        ? 'Workbench app'
        : 'Claude session “Fix sleep chart”',
    log: '',
    createdAt: screenshotMoment,
  );

  DeployJob ongoingBuild() {
    final DateTime startedAt = screenshotMoment.subtract(
      const Duration(seconds: 42),
    );
    return DeployJob(
      jobId: 'weather-ongoing',
      projectId: 'weather',
      projectName: 'weather',
      platform: ios,
      force: false,
      status: DeployJobStatus.running,
      log: 'building\n',
      createdAt: startedAt,
      checklist: DeployChecklist.advanceToPhase(
        Deploy.full(platform: ios).plannedChecklist(),
        'building',
        at: startedAt,
      ),
    );
  }

  /// The ongoing deploy is in the ledger too, on top of the fleet's batch.
  List<DeployRunRecord> historyWithOngoing(DeployJob ongoing) => [
    DeployRunRecord(
      runId: ongoing.jobId,
      projectId: ongoing.projectId,
      projectName: ongoing.projectName,
      platform: ongoing.platform,
      force: false,
      status: DeployJobStatus.running,
      startedAt: ongoing.createdAt,
    ),
    ...fleetHistory().skip(14),
  ];

  for (final (deviceName, screen) in [
    ('iphone14promax', EScreenFixture.ethansIphone),
    ('mac', EScreenFixture.macWindow(width: 1440, height: 900)),
    ('mac-narrow', EScreenFixture.macWindow(width: 900, height: 700)),
  ].drawnThisRun) {
    testWidgetsAtScreenshotMoment(
      'the queue leads the past deploys on $deviceName',
      (tester) async {
        final DeployJob ongoing = ongoingBuild();
        await openDeploys(
          tester,
          screen: screen,
          history: historyWithOngoing(ongoing),
          ongoing: ongoing,
          queue: DeployQueue(
            waiting: [
              queuedJob('finances', macos),
              queuedJob('a_project_with_a_very_long_name', ios),
            ],
            restartAfterQueue: true,
          ),
        );
        expect(find.text('Cancel deploy'), findsOneWidget);
        expect(find.byTooltip('Remove from queue'), findsNWidgets(2));
        expect(find.byType(ReorderableDragStartListener), findsNWidgets(2));
        expect(find.text('Restart after queue'), findsOneWidget);
        // The queue shows it in full; its batch would only repeat it.
        expect(find.text('Deploying weather'), findsNothing);
        expect(
          tester.getTopLeft(find.text('Up next')).dy,
          lessThan(tester.getTopLeft(find.byType(DeployBatchList)).dy),
        );
        expectNoTextCutOff(tester);
        await updateScreenshot(tester, 'deploys-queue-$deviceName');

        // The ongoing deploy's log: beside the queue when both fit.
        await tester.tap(find.text('Step 3 of 5'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(DeployJobDetail), findsOneWidget);
        final bool isPhone = deviceName == 'iphone14promax';
        expect(find.byType(JobScreen), isPhone ? findsOneWidget : findsNothing);
        expect(
          find.text('Cancel deploy'),
          isPhone ? findsNothing : findsOneWidget,
        );
        expectNoTextCutOff(tester);
        await updateScreenshot(tester, 'deploys-log-$deviceName');
      },
    );
  }

  for (final (deviceName, screen) in [
    ('iphone14promax', EScreenFixture.ethansIphone),
    ('mac', EScreenFixture.macWindow(width: 1440, height: 900)),
  ].drawnThisRun) {
    testWidgetsAtScreenshotMoment(
      'held deploys follow those up next on $deviceName',
      (tester) async {
        final DeployJob ongoing = ongoingBuild();
        await openDeploys(
          tester,
          screen: screen,
          history: historyWithOngoing(ongoing),
          ongoing: ongoing,
          queue: DeployQueue(
            waiting: [
              queuedJob(
                'health',
                ios,
                hold: const AgentWait(
                  projectName: null,
                  blockers: [
                    WaitBlocker(
                      name:
                          'Redesign the cards every app uses, and their empty '
                          'states',
                      state: AgentState.waitingForAnswer,
                    ),
                  ],
                ),
              ),
              queuedJob('finances', macos),
              queuedJob(
                'a_project_with_a_very_long_name',
                ios,
                hold: const AgentWait(
                  projectName: null,
                  blockers: [
                    WaitBlocker(name: 'Add shelves', state: AgentState.working),
                  ],
                ),
              ),
            ],
          ),
        );
        expect(find.text('Deploy anyway'), findsNWidgets(2));
        expect(find.byType(ReorderableDragStartListener), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('Up next')).dy,
          lessThan(tester.getTopLeft(find.text('Held')).dy),
        );
        expect(find.text('Waits for “Add shelves”'), findsOneWidget);
        expectNoTextCutOff(tester);
        await updateScreenshot(tester, 'deploys-held-$deviceName');
      },
    );
  }

  testWidgetsAtScreenshotMoment(
    'a batch under way shows its results so far below the queue',
    (tester) async {
      final DeployJob ongoing = ongoingBuild();
      await openDeploys(
        tester,
        screen: EScreenFixture.ethansIphone,
        history: [historyWithOngoing(ongoing).first, ...fleetHistory()],
        ongoing: ongoing,
      );
      expect(find.text('2 failed, deploying weather'), findsOneWidget);
      expectNoTextCutOff(tester);
    },
  );

  testWidgetsAtScreenshotMoment(
    'a first deploy shows before any has finished',
    (tester) async {
      await openDeploys(
        tester,
        screen: EScreenFixture.ethansIphone,
        history: const [],
        ongoing: ongoingBuild(),
      );
      expect(find.text('Cancel deploy'), findsOneWidget);
      expectNoTextCutOff(tester);
    },
  );

  testWidgetsAtScreenshotMoment(
    'waiting deploys are dragged into order and removed',
    (tester) async {
      EScreenFixture.macWindow(width: 1440, height: 900).apply(tester);
      final calls = <String>[];
      final DeployTrigger queued = sampleDeployTrigger(
        const [],
        deployQueue: DeployQueue(
          waiting: [
            queuedJob('finances', macos),
            queuedJob(
              'health',
              macos,
              hold: const AgentWait(
                projectName: null,
                blockers: [
                  WaitBlocker(name: 'Add shelves', state: AgentState.working),
                ],
              ),
            ),
            queuedJob('books', ios),
            queuedJob('stocks', ios),
          ],
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ETheme.material3Dark,
          home: DeploysScreen(
            trigger: DeployTrigger(
              sourceRepos: queued.sourceRepos,
              listProjects: queued.listProjects,
              evaluateSourceChanges: queued.evaluateSourceChanges,
              startDeploy: queued.startDeploy,
              fetchJob: queued.fetchJob,
              fetchActiveJob: queued.fetchActiveJob,
              listDeployHistory: queued.listDeployHistory,
              fetchBackupReport: queued.fetchBackupReport,
              fetchFactoryReport: queued.fetchFactoryReport,
              fetchFactoryVitals: queued.fetchFactoryVitals,
              fetchReleaseTrain: () => throw UnimplementedError(),
              fetchTestRuns: () => throw UnimplementedError(),
              fetchFactoryTimeline: ({required since}) =>
                  throw UnimplementedError(),
              pauseFactory: queued.pauseFactory,
              resumeFactory: queued.resumeFactory,
              stopFactory: queued.stopFactory,
              fetchOpenAgents: queued.fetchOpenAgents,
              fetchSlowChecks: queued.fetchSlowChecks,
              fetchDeployQueue: queued.fetchDeployQueue,
              cancelQueuedDeploy: (jobId) async => calls.add('remove $jobId'),
              cancelOngoingDeploy: queued.cancelOngoingDeploy,
              reorderQueuedDeploy: ({required jobId, required toIndex}) async =>
                  calls.add('move $jobId to $toIndex'),
              startHeldDeploy: (jobId) async => calls.add('start $jobId'),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      final Finder handles = find.byType(ReorderableDragStartListener);
      final TestGesture drag = await tester.startGesture(
        tester.getCenter(handles.first),
      );
      await tester.pump(const Duration(milliseconds: 100));
      for (var step = 0; step < 10; step++) {
        await drag.moveBy(const Offset(0, 20));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await drag.up();
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      // Behind stocks, which is fourth when the held one is counted.
      expect(calls, ['move finances-macos-waiting to 3']);
      await tester.tap(find.text('Deploy anyway'));
      await tester.pump();
      expect(calls.last, 'start health-macos-waiting');
      await tester.tap(find.byTooltip('Remove from queue').first);
      await tester.pump();
      expect(calls.last, startsWith('remove '));
      await tester.pumpWidget(const SizedBox());
    },
  );
}
