import 'dart:io';
import 'dart:ui' as ui;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/agents/agent_progress.dart';
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/agents/agents_screen.dart';
import 'package:workbench/commit/checkout_working_tree.dart';
import 'package:workbench/commit/folder_diff_screen.dart';
import 'package:workbench/commit/git_working_tree.dart';
import 'package:workbench/feedback/feedback_changes.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/feedback/session_progress.dart';

import 'support/feedback_service_sample.dart';
import 'support/projects_screen_sample.dart';

const _appKey = ValueKey('app');

/// Set to write a picture of each reviewed state there.
const _reviewDir = String.fromEnvironment('REVIEW_DIR');

void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

  late SampleCheckouts checkouts;
  late List<ETabBadge?> badges;
  late int answersOpened;

  AgentWork agent(
    String name,
    AgentState state,
    Duration ago, {
    List<String> files = const [],
    bool isRecorded = true,
    List<AgentWait> waits = const [],
    AgentProgress progress = const AgentProgress(),
  }) => AgentWork(
    sessionId: name,
    name: name,
    state: state,
    stateSince: DateTime.now().subtract(ago),
    isRecorded: isRecorded,
    waits: waits,
    progress: progress,
    changedFiles: [
      for (final file in files) path.join(checkouts.flutterRoot.path, file),
    ],
    repoDiffs: [
      for (final repo in {for (final file in files) path.split(file).first})
        SessionRepoDiff(
          gitRoot: path.join(checkouts.flutterRoot.path, repo),
          checkout: path.join(checkouts.flutterRoot.path, repo),
          base: 'HEAD',
          files: [
            for (final file in files)
              if (path.split(file).first == repo)
                SessionFileChange(
                  path: path.relative(file, from: repo),
                  added: 24,
                  removed: 6,
                ),
          ],
        ),
    ],
  );

  Future<void> openAgentsScreen(
    WidgetTester tester, {
    double? windowWidth,
    required OpenAgents Function() read,
    List<ReceivedFeedback> feedback = const [],
  }) async {
    if (windowWidth == null) {
      EScreenFixture.ethansIphone.apply(tester);
    } else {
      tester.view.physicalSize = Size(windowWidth, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }
    checkouts = (await tester.runAsync(SampleCheckouts.create))!;
    addTearDown(checkouts.delete);
    badges = [];
    answersOpened = 0;
    await tester.pumpWidget(
      RepaintBoundary(
        key: _appKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ETheme.material3Dark,
          home: AgentsScreen(
            feedbackService: sampleFeedbackService(received: feedback),
            trigger: sampleDeployTrigger(
              checkouts.projects,
              openAgents: read(),
            ),
            onTabBadgeChanged: badges.add,
            onAnswerSelected: () => answersOpened++,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await checkouts.precacheIcons(tester);
    await tester.pump();
    addTearDown(() => tester.pumpWidget(const SizedBox()));
  }

  OpenAgents severalAgents() => OpenAgents(
    agents: [
      agent(
        'Redesign accounts',
        AgentState.working,
        const Duration(minutes: 12),
        files: [
          'finances/lib/accounts/account_list.dart',
          'finances/test/account_list_test.dart',
          'monorepo/apps/ios_app/lib/a.dart',
          'monorepo/README.md',
        ],
      ),
      agent(
        'Read through the backup scripts and explain what the Sunday restore '
        'check compares',
        AgentState.working,
        const Duration(minutes: 2),
      ),
      agent(
        'Fix sleep chart',
        AgentState.waitingForAnswer,
        const Duration(minutes: 40),
        files: ['health/lib/sleep/sleep_chart.dart'],
      ),
      agent(
        'Add shelves',
        AgentState.finished,
        const Duration(hours: 3),
        files: ['books/lib/a.dart'],
      ),
      agent(
        'Plan a trip',
        AgentState.finished,
        const Duration(days: 1),
        isRecorded: false,
      ),
    ],
  );

  for (final double? windowWidth in [null, 620, 1400]) {
    final String window = windowWidth == null
        ? 'iPhone'
        : '${windowWidth.round()} wide window';
    testWidgets('lists every session, those that need you first · $window', (
      tester,
    ) async {
      await openAgentsScreen(
        tester,
        windowWidth: windowWidth,
        read: severalAgents,
      );
      double topOf(String text) => tester.getTopLeft(find.text(text)).dy;

      expect(find.text('1 agent needs you'), findsOneWidget);
      expect(
        find.text('2 working · 5 sessions open on the Mac'),
        findsOneWidget,
      );
      expect(topOf('Fix sleep chart'), lessThan(topOf('Redesign accounts')));
      expect(topOf('Redesign accounts'), lessThan(topOf('Add shelves')));
      // Each under the app it changes most.
      for (final app in ['health', 'finances', 'books', 'No app yet']) {
        expect(find.text(app), findsOneWidget);
      }
      expect(find.textContaining('4 files'), findsOneWidget);
      expect(find.text('No uncommitted changes'), findsOneWidget);
      expect(find.text('No changes recorded'), findsOneWidget);
      expect(badges.single?.count, 3);
      await _savePicture(tester, 'agents_tab_$window');

      await tester.tap(find.text('Answer'));
      expect(answersOpened, 1);

      expect(find.text('account_list.dart'), findsNothing);
      await tester.tap(find.text('Redesign accounts'));
      await tester.pumpAndSettle();
      expect(find.text('account_list.dart'), findsOneWidget);
      expect(find.text('lib/accounts/'), findsOneWidget);
      await _savePicture(tester, 'agents_card_started_on_mac_$window');
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('account_list.dart'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final double? windowWidth in [null, 1400]) {
    final String window = windowWidth == null
        ? 'iPhone'
        : '${windowWidth.round()} wide window';
    testWidgets('says how far each session is · $window', (tester) async {
      DateTime ago(int minutes) =>
          DateTime.now().subtract(Duration(minutes: minutes));
      await openAgentsScreen(
        tester,
        windowWidth: windowWidth,
        read: () => OpenAgents(
          agents: [
            agent(
              'Redesign accounts',
              AgentState.working,
              const Duration(minutes: 40),
              files: ['finances/lib/accounts/account_list.dart'],
              progress: AgentProgress(
                planBeganAt: ago(40),
                plan: [
                  PlanStep(title: 'Read the accounts page', doneAt: ago(31)),
                  PlanStep(title: 'Group accounts by bank', doneAt: ago(9)),
                  const PlanStep(
                    title:
                        'Show the balance of each bank beside its name, on '
                        'the phone and the Mac',
                  ),
                  const PlanStep(title: 'Test it with real accounts'),
                ],
                lastStep: 'Run the account tests',
                lastStepAt: ago(1),
                testRun: ProvenTestRun(
                  passed: true,
                  count: 214,
                  at: ago(11),
                  isSinceLastChange: false,
                ),
              ),
            ),
            agent(
              'Fix sleep chart',
              AgentState.working,
              const Duration(minutes: 12),
              files: ['health/lib/sleep/sleep_chart.dart'],
              progress: AgentProgress(
                lastStep: 'Run the sleep chart tests',
                lastStepAt: ago(2),
                testRun: ProvenTestRun(
                  passed: false,
                  at: ago(2),
                  isSinceLastChange: true,
                ),
                committedAt: ago(90),
              ),
            ),
            agent(
              'Add shelves',
              AgentState.finished,
              const Duration(hours: 3),
              progress: AgentProgress(
                planBeganAt: ago(300),
                plan: [
                  PlanStep(title: 'Add the shelf', doneAt: ago(200)),
                  PlanStep(title: 'Install it', doneAt: ago(180)),
                ],
                lastStep: 'Look at the install',
                lastStepAt: ago(180),
                testRun: ProvenTestRun(
                  passed: true,
                  count: 88,
                  at: ago(190),
                  isSinceLastChange: true,
                ),
                committedAt: ago(185),
                installs: [
                  AgentInstall(
                    projectName: 'books',
                    onPhone: false,
                    at: ago(180),
                  ),
                  AgentInstall(
                    projectName: 'books',
                    onPhone: true,
                    at: ago(180),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
      expect(find.textContaining('step 3 of 4'), findsOneWidget);
      // The plan says more than the last command does.
      expect(find.textContaining('Run the account tests'), findsNothing);
      expect(
        find.textContaining('Tests passed 11m ago, before the last change'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Last: Run the sleep chart tests'),
        findsOneWidget,
      );
      expect(find.textContaining('Tests failed'), findsOneWidget);
      expect(find.textContaining('books installed on the Mac'), findsOneWidget);
      // Nothing is going on in a finished one.
      expect(find.textContaining('Look at the install'), findsNothing);
      await _savePicture(tester, 'agents_progress_$window');

      await tester.tap(find.text('Redesign accounts'));
      await tester.pumpAndSettle();
      expect(find.text('Test it with real accounts'), findsOneWidget);
      expect(find.text('22 min'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _savePicture(tester, 'agents_progress_open_$window');
    });
  }

  for (final double? windowWidth in [null, 1100]) {
    final String window = windowWidth == null
        ? 'iPhone'
        : '${windowWidth.round()} wide window';
    testWidgets('names a feedback session by what was asked · $window', (
      tester,
    ) async {
      DateTime ago(int minutes) =>
          DateTime.now().subtract(Duration(minutes: minutes));
      const asked = 'The rest timer should sit under the set list';
      const askedRule = 'Show which rule put a charge in its category';
      const askedDates = 'Finished books should show the date';
      ReceivedFeedback received(
        String id,
        String app,
        String summary, {
        FeedbackStatus status = FeedbackStatus.working,
        FeedbackProgress? progress,
        List<String> markNotes = const [],
      }) => ReceivedFeedback(
        id: id,
        app: app,
        message: '',
        summary: summary,
        sentAt: ago(45),
        startedAt: ago(40),
        platform: 'iOS 430x932',
        status: status,
        hasScreenshot: true,
        markNotes: markNotes,
        progress: progress,
      );
      final List<PlanStep> plan = [
        PlanStep(title: 'Find the live workout screen', doneAt: ago(31)),
        PlanStep(title: 'Move the timer', doneAt: ago(14)),
        const PlanStep(title: 'Check it on iPhone sizes'),
        const PlanStep(title: 'Test and render the result'),
      ];
      await openAgentsScreen(
        tester,
        windowWidth: windowWidth,
        feedback: [
          received(
            '7c1e04ab-1',
            'finances',
            asked,
            markNotes: ['I lose the timer up here.'],
            progress: FeedbackProgress(
              step: 'Running finances tests',
              updatedAt: ago(1),
              plan: plan,
              changedFileCount: 3,
              filesChangedAt: ago(4),
            ),
          ),
          received('b93d55f0-1', 'health', askedRule),
          received(
            '5a0f11c2-1',
            'books',
            askedDates,
            status: FeedbackStatus.resolved,
          ),
        ],
        read: () {
          final AgentWork timer = agent(
            'Feedback 7c1e04ab',
            AgentState.working,
            const Duration(minutes: 40),
            progress: AgentProgress(planBeganAt: ago(40), plan: plan),
          );
          return OpenAgents(
            agents: [
              AgentWork(
                sessionId: timer.sessionId,
                name: timer.name,
                state: timer.state,
                stateSince: timer.stateSince,
                progress: timer.progress,
                changedFiles: const [],
                repoDiffs: [
                  SessionRepoDiff(
                    gitRoot: path.join(checkouts.flutterRoot.path, 'finances'),
                    checkout: path.join(checkouts.flutterRoot.path, 'copy'),
                    base: 'abc',
                    files: const [
                      SessionFileChange(
                        path: 'lib/timer/rest_timer.dart',
                        added: 120,
                        removed: 0,
                        isNew: true,
                      ),
                      SessionFileChange(
                        path: 'lib/workout/live_workout.dart',
                        added: 31,
                        removed: 44,
                      ),
                      SessionFileChange(
                        path: 'test/rest_timer_test.dart',
                        added: 62,
                        removed: 0,
                        isNew: true,
                      ),
                    ],
                  ),
                ],
              ),
              agent(
                'Feedback b93d55f0',
                AgentState.waitingForAnswer,
                const Duration(minutes: 4),
                files: ['health/lib/rules/charge_rule.dart'],
              ),
              agent(
                'Feedback 5a0f11c2',
                AgentState.finished,
                const Duration(minutes: 12),
                progress: AgentProgress(
                  planBeganAt: ago(70),
                  plan: [PlanStep(title: 'Add the date', doneAt: ago(30))],
                  installs: [
                    AgentInstall(
                      projectName: 'books',
                      onPhone: true,
                      at: ago(12),
                    ),
                  ],
                ),
              ),
              // The session that drew the designs, before this one built.
              AgentWork(
                sessionId: 'earlier round',
                name: 'Feedback 7c1e04ab',
                state: AgentState.finished,
                stateSince: ago(50),
                changedFiles: const [],
              ),
              agent(
                'Tidy the server backup script',
                AgentState.working,
                const Duration(minutes: 8),
              ),
            ],
          );
        },
      );

      expect(find.text(asked), findsOneWidget);
      expect(find.text(askedRule), findsOneWidget);
      expect(find.text('Feedback 7c1e04ab'), findsNothing);
      expect(find.text('Feedback 7c1e04ab · step 3 of 4'), findsOneWidget);
      // A session started by hand keeps its title.
      expect(find.text('Tidy the server backup script'), findsOneWidget);
      expect(
        find.textContaining('+213 −44 · 3 files in its own copy'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await _savePicture(tester, 'board_$window');

      await tester.tap(find.text(asked));
      for (var frame = 0; frame < 8; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      for (final image in tester.widgetList<Image>(find.byType(Image))) {
        await tester.runAsync(
          () => precacheImage(
            image.image,
            tester.element(find.byType(Navigator).first),
          ),
        );
      }
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('rest_timer.dart  new'), findsOneWidget);
      expect(find.text('lib/timer/'), findsOneWidget);
      expect(find.textContaining('I lose the timer up here.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _savePicture(tester, 'card_$window');
    });
  }

  for (final double? windowWidth in [null, 1100]) {
    final String window = windowWidth == null
        ? 'iPhone'
        : '${windowWidth.round()} wide window';
    testWidgets('a resolved session shows what was committed · $window', (
      tester,
    ) async {
      DateTime ago(int minutes) =>
          DateTime.now().subtract(Duration(minutes: minutes));
      const asked = 'Finished books should show the date';
      await openAgentsScreen(
        tester,
        windowWidth: windowWidth,
        feedback: [
          ReceivedFeedback(
            id: '5a0f11c2-1',
            app: 'books',
            message: 'When did I finish it?',
            changeSummary: asked,
            sentAt: ago(90),
            startedAt: ago(80),
            resolvedAt: ago(12),
            platform: 'iOS 430x932',
            status: FeedbackStatus.resolved,
            hasScreenshot: false,
            hasBeforeScreenshot: true,
            hasAfterScreenshot: true,
            resolution: 'Finished books now show the date they were finished.',
            changeCounts: const FeedbackChangeCounts(
              commitCount: 1,
              repoCount: 1,
              added: 41,
              removed: 3,
            ),
          ),
        ],
        read: () => OpenAgents(
          agents: [
            agent(
              'Feedback 5a0f11c2',
              AgentState.finished,
              const Duration(minutes: 12),
              progress: AgentProgress(
                planBeganAt: ago(70),
                plan: [PlanStep(title: 'Add the date', doneAt: ago(30))],
              ),
            ),
          ],
        ),
      );
      expect(find.textContaining('+41 −3 committed'), findsOneWidget);
      expect(find.text('No uncommitted changes'), findsNothing);

      await tester.tap(find.text(asked));
      for (var frame = 0; frame < 8; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('RESULT'), findsOneWidget);
      expect(find.text('Changes'), findsOneWidget);
      expect(find.text('Before / after'), findsOneWidget);
      expect(find.text('CHANGES SO FAR'), findsNothing);
      expect(find.textContaining('Waiting for your Mac'), findsNothing);
      expect(tester.takeException(), isNull);
      await _savePicture(tester, 'card_resolved_$window');
    });
  }

  testWidgets('a file of a session opens its diff', (tester) async {
    late List<SessionFileChange> edited;
    await openAgentsScreen(tester, windowWidth: 1100, read: severalAgents);
    final String financesRepo = path.join(
      checkouts.flutterRoot.path,
      'finances',
    );
    await tester.runAsync(() async {
      final file = File(path.join(financesRepo, 'lib', 'rest_timer.dart'))
        ..createSync(recursive: true)
        ..writeAsStringSync('class RestTimer {\n  int seconds = 60;\n}\n');
      for (final arguments in [
        ['init', '-q'],
        ['add', '.'],
        ['-c', 'user.name=T', '-c', 'user.email=t@e.com', 'commit', '-qm', 'a'],
      ]) {
        await Process.run('git', arguments, workingDirectory: financesRepo);
      }
      file.writeAsStringSync('class RestTimer {\n  int seconds = 90;\n}\n');
      edited = await GitWorkingTree.at(financesRepo).fileChangesSince('HEAD');
    });
    expect(edited, isNotEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      RepaintBoundary(
        key: _appKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ETheme.material3Dark,
          home: FolderDiffScreen(
            folderDiff: CheckoutSessionDiff(
              repoDiff: SessionRepoDiff(
                gitRoot: financesRepo,
                checkout: financesRepo,
                base: 'HEAD',
                files: edited,
              ),
            ),
            openedFilePath: edited.first.path,
          ),
        ),
      ),
    );
    for (var turn = 0; turn < 20; turn++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.textContaining(path.basename(edited.first.path)), findsWidgets);
    expect(tester.takeException(), isNull);
    await _savePicture(tester, 'session_diff');
  });

  testWidgets('a session that waits to ship says for whom', (tester) async {
    await openAgentsScreen(
      tester,
      read: () => OpenAgents(
        agents: [
          ...severalAgents().agents,
          agent(
            'Warm up before lifting',
            AgentState.finished,
            const Duration(minutes: 5),
            files: ['health/lib/a.dart'],
            waits: const [
              AgentWait(
                projectName: 'health',
                blockers: [
                  WaitBlocker(
                    name: 'Fix sleep chart',
                    state: AgentState.waitingForAnswer,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    expect(find.text('Started on the Mac · waiting to ship'), findsOneWidget);
    expect(
      find.text('health waits for “Fix sleep chart”, which needs your answer'),
      findsOneWidget,
    );
    expect(
      find.text('2 working · 1 waiting to ship · 6 sessions open on the Mac'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await _savePicture(tester, 'agents_tab_waiting_to_ship');
  });

  testWidgets('says when changes are not being recorded', (tester) async {
    await openAgentsScreen(
      tester,
      read: () => OpenAgents(
        recordingProblem:
            'The hook is not in Claude Code\'s settings. Run '
            'agent_work/install-record-change-hook.sh.',
        agents: [
          agent(
            'Redesign accounts',
            AgentState.finished,
            const Duration(minutes: 12),
            files: ['finances/lib/a.dart'],
          ),
        ],
      ),
    );
    expect(find.text('No agent at work'), findsOneWidget);
    expect(
      find.textContaining('install-record-change-hook.sh'),
      findsOneWidget,
    );
    expect(badges.single?.meaning, ETabBadgeMeaning.needsAttention);
    await _savePicture(tester, 'agents_tab_not_recorded');
  });
}

Future<void> _savePicture(WidgetTester tester, String name) async {
  if (_reviewDir.isEmpty) return;
  await tester.runAsync(() async {
    final RenderRepaintBoundary boundary = tester.renderObject(
      find.byKey(_appKey),
    );
    final ui.Image image = await boundary.toImage(pixelRatio: 1.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path.join(_reviewDir, '${name.replaceAll(' ', '_')}.png'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}
