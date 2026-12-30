import 'dart:io';
import 'dart:ui' as ui;

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/agents/agent_progress.dart';
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/agents/agents_screen.dart';
import 'package:workbench/feedback/session_progress.dart';

import 'support/projects_screen_sample.dart';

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
  );

  Future<void> openAgentsScreen(
    WidgetTester tester, {
    double? windowWidth,
    required OpenAgents Function() read,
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
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ETheme.material3Dark,
          home: AgentsScreen(
            trigger: sampleDeployTrigger(
              checkouts.projects,
              openAgents: read(),
            ),
            feedbackService: FeedbackService(
              app: 'workbench',
              password: '',
              resolveBaseUrl: () async => null,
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
      expect(find.text('ios_app  1 file'), findsOneWidget);
      // A repo's own file, in none of its apps.
      expect(find.text('monorepo  1 file'), findsOneWidget);
      expect(find.text('No uncommitted changes'), findsOneWidget);
      expect(find.text('No changes recorded'), findsOneWidget);
      expect(badges.single?.count, 3);

      expect(find.text('lib/accounts/account_list.dart'), findsNothing);
      await tester.tap(find.text('Redesign accounts'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('lib/accounts/account_list.dart'), findsOneWidget);
      await _savePicture(tester, 'agents_tab_$window');

      await tester.tap(find.text('Answer'));
      expect(answersOpened, 1);
      await tester.pump(const Duration(seconds: 1));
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
      expect(
        find.textContaining('2 of 4 done · Now: Show the balance'),
        findsOneWidget,
      );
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
      expect(find.text('2 of 2 done'), findsOneWidget);
      expect(find.textContaining('books installed on the Mac'), findsOneWidget);
      // Nothing is going on in a finished one.
      expect(find.textContaining('Look at the install'), findsNothing);
      await _savePicture(tester, 'agents_progress_$window');

      await tester.tap(find.text('Redesign accounts'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Test it with real accounts'), findsOneWidget);
      expect(find.text('22 min'), findsOneWidget);
      // Without changed files left, it still opens for its plan.
      await tester.tap(find.text('Add shelves'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Install it'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _savePicture(tester, 'agents_progress_open_$window');
    });
  }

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
    expect(find.text('WAITING TO SHIP'), findsOneWidget);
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
      find.byType(RepaintBoundary).first,
    );
    final ui.Image image = await boundary.toImage(pixelRatio: 1.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path.join(_reviewDir, '${name.replaceAll(' ', '_')}.png'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}
