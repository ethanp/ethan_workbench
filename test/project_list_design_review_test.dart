import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/projects/workbench_row_cell.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/projects/projects_screen.dart';
import 'package:workbench/projects/workbench_verb_columns.dart';

import 'support/projects_screen_sample.dart';

/// Set to draw every state at every size into this folder. A plain run checks
/// only the fullest rows on the phone and on the narrowest and a usual window.
const _reviewDir = String.fromEnvironment('REVIEW_DIR');

enum _Activity({required final bool deploy, required final bool run}) {
  idle(deploy: false, run: false),
  deploying(deploy: true, run: false),
  running(deploy: false, run: true),
  both(deploy: true, run: true),
}

void main() {
  setUpAll(
    _reviewDir.isEmpty
        ? ETheme.loadFontsForWidgetTests
        : ETheme.loadAssetsForWidgetTests,
  );

  final fixtures = <EScreenFixture>[
    EScreenFixture.ethansIphone,
    const EScreenFixture(
      name: 'iphone_accessibility',
      logicalSize: Size(375, 812),
      pixelRatio: 2,
      platform: TargetPlatform.iOS,
      textScale: 2,
    ),
    const EScreenFixture(
      name: 'iphone_tall',
      logicalSize: Size(430, 1900),
      pixelRatio: 2,
      platform: TargetPlatform.iOS,
      textScale: 21 / 17,
    ),
    const EScreenFixture(
      name: 'iphone_default_text_tall',
      logicalSize: Size(393, 1700),
      pixelRatio: 2,
      platform: TargetPlatform.iOS,
      textScale: 1,
    ),
    const EScreenFixture(
      name: 'macos_accessibility',
      logicalSize: Size(520, 1100),
      pixelRatio: 1,
      platform: TargetPlatform.macOS,
      textScale: 2,
    ),
    for (final double width in [1800, 1500, 1280, 1040, 860, 700, 520])
      EScreenFixture.macWindow(width: width, height: 1500, pixelRatio: 1),
  ];

  const checkedEveryRun = {
    'iPhone 14 Pro Max, Dynamic Type XXL',
    'iphone_accessibility',
    'macOS window 520x1500',
    'macOS window 1280x1500',
  };
  for (final activity
      in _reviewDir.isEmpty ? [_Activity.both] : _Activity.values) {
    for (final EScreenFixture fixture in fixtures.where(
      (fixture) =>
          _reviewDir.isNotEmpty || checkedEveryRun.contains(fixture.name),
    )) {
      testWidgetsAtScreenshotMoment('${activity.name} at ${fixture.name}', (
        tester,
      ) async {
        fixture.apply(tester);
        final SampleCheckouts checkouts = (await tester.runAsync(
          SampleCheckouts.create,
        ))!;
        addTearDown(checkouts.delete);
        final StubLocalRunRegistry registry = activity.run
            ? SampleFleetActivity.runRegistry()
            : StubLocalRunRegistry([]);
        addTearDown(registry.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: ETheme.material3Dark,
            debugShowCheckedModeBanner: false,
            home: ProjectsScreen(
              trigger:
                  (activity.deploy
                  ? SampleFleetActivity.trigger
                  : sampleDeployTrigger)(
                    checkouts.projects,
                    onPhone: fixture.platform == TargetPlatform.iOS,
                  ),
              localRunRegistry: registry,
            ),
          ),
        );
        await tester.pump();
        await checkouts.precacheIcons(tester);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(seconds: 2));
        final String fileName = fixture.name
            .replaceAll(RegExp('[^A-Za-z0-9]+'), '_')
            .toLowerCase();
        Future<void> checkScreen(String suffix) async {
          expect(tester.takeException(), isNull);
          final visibleText = find.descendant(
            of: find.byType(WorkbenchRowCell),
            matching: find.byType(RichText),
          );
          expect(
            tester
                .renderObjectList<RenderParagraph>(visibleText)
                .where((p) => p.didExceedMaxLines)
                .map((p) => p.text.toPlainText()),
            isEmpty,
          );
          if (_reviewDir.isEmpty) return;
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile(
              '$_reviewDir/${activity.name}_$fileName$suffix.png',
            ),
          );
        }

        // A compact screen lists one verb at a time.
        if (find.byType(ESegmentedControl).evaluate().isEmpty) {
          await checkScreen('');
          return;
        }
        for (final WorkbenchVerb verb in WorkbenchVerb.values) {
          await tester.tap(
            find.descendant(
              of: find.byType(ESegmentedControl),
              matching: find.text(verb.label),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await checkScreen('_${verb.name}');
          if (verb == WorkbenchVerb.deploy && activity.deploy) {
            expect(find.text('Queued', findRichText: true), findsWidgets);
          }
          if (verb == WorkbenchVerb.run) {
            // By tooltip: a column header names the device, not its cells.
            for (final deviceName in ['Simulator', 'iPhone']) {
              expect(
                find.byWidgetPredicate(
                  (widget) =>
                      widget is WorkbenchRowCell &&
                      widget.tooltip.endsWith('on $deviceName'),
                ),
                findsWidgets,
                reason: deviceName,
              );
            }
          }
        }
      });
    }
  }
}
