import 'dart:io';
import 'dart:ui' as ui;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/agents/unfinished_agents_note.dart';
import 'package:workbench/projects/project_workbench_row.dart';
import 'package:workbench/projects/projects_screen.dart';

import 'support/projects_screen_sample.dart';

/// Set to write a picture of each reviewed state there.
const _reviewDir = String.fromEnvironment('REVIEW_DIR');

void main() {
  setUpAll(
    _reviewDir.isEmpty
        ? ETheme.loadFontsForWidgetTests
        : ETheme.loadAssetsForWidgetTests,
  );

  for (final double? windowWidth in [null, 620, 860, 1400]) {
    final String window = windowWidth == null
        ? 'iPhone'
        : '${windowWidth.round()} wide window';
    testWidgets('marks only what an unfinished session is changing · $window', (
      tester,
    ) async {
      if (windowWidth == null) {
        EScreenFixture.ethansIphone.apply(tester);
      } else {
        tester.view.physicalSize = Size(windowWidth, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
      }
      final SampleCheckouts checkouts = (await tester.runAsync(
        SampleCheckouts.create,
      ))!;
      addTearDown(checkouts.delete);
      final StubLocalRunRegistry registry = StubLocalRunRegistry([]);
      addTearDown(registry.dispose);
      AgentWork agent(String name, AgentState state, List<String> files) =>
          AgentWork(
            sessionId: name,
            name: name,
            state: state,
            changedFiles: [
              for (final file in files)
                path.join(checkouts.flutterRoot.path, file),
            ],
          );
      await tester.pumpWidget(
        RepaintBoundary(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ETheme.material3Dark,
            home: ProjectsScreen(
              trigger: sampleDeployTrigger(
                checkouts.projects,
                onPhone: windowWidth == null,
                agentsAtWork: SampleAgentsAtWork([
                  agent('Redesign accounts', AgentState.working, [
                    'finances/lib/a.dart',
                    'monorepo/apps/ios_app/lib/a.dart',
                  ]),
                  agent('Fix sleep chart', AgentState.waitingForAnswer, [
                    'health/lib/a.dart',
                  ]),
                  agent('Add shelves', AgentState.finished, [
                    'books/lib/a.dart',
                  ]),
                ]),
              ),
              localRunRegistry: registry,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      if (windowWidth == null) {
        await tester.tap(find.text('Source').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      Finder noteOn(String projectName) => find.descendant(
        of: find.ancestor(
          of: find.text(projectName),
          matching: find.byType(ProjectWorkbenchRow),
        ),
        matching: find.byType(UnfinishedAgentsNote),
      );
      expect(noteOn('finances'), findsOneWidget);
      expect(noteOn('health'), findsOneWidget);
      expect(noteOn('books'), findsNothing);
      await _savePicture(tester, 'agents_$window');
      expect(tester.takeException(), isNull);
    });
  }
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
