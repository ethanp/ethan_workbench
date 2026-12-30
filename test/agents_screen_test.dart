import 'dart:io';
import 'dart:ui' as ui;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/agents/agents_screen.dart';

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
  }) => AgentWork(
    sessionId: name,
    name: name,
    state: state,
    stateSince: DateTime.now().subtract(ago),
    isRecorded: isRecorded,
    waits: waits,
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
