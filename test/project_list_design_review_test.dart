import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/projects/workbench_row_cell.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/projects/projects_screen.dart';

import 'support/projects_screen_sample.dart';

const _reviewDir = String.fromEnvironment('REVIEW_DIR');

enum _Activity({required final bool deploy, required final bool run}) {
  idle(deploy: false, run: false),
  deploying(deploy: true, run: false),
  running(deploy: false, run: true),
  both(deploy: true, run: true),
}

void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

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

  for (final activity in _Activity.values) {
    for (final EScreenFixture fixture in fixtures) {
      testWidgets('${activity.name} at ${fixture.name}', (tester) async {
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
              monitorsMacPower: false,
              trigger:
                  (activity.deploy
                  ? SampleFleetActivity.trigger
                  : sampleDeployTrigger)(
                    checkouts.projects,
                    showLineAgeAnalysis: fixture.platform != TargetPlatform.iOS,
                  ),
              localRunRegistry: registry,
            ),
          ),
        );
        await tester.pump();
        await checkouts.precacheIcons(tester);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(seconds: 2));
        expect(tester.takeException(), isNull);
        final String fileName = fixture.name
            .replaceAll(RegExp('[^A-Za-z0-9]+'), '_')
            .toLowerCase();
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
        if (fixture.platform == TargetPlatform.iOS) {
          for (final cell in tester.renderObjectList<RenderBox>(
            find.byType(WorkbenchRowCell),
          )) {
            expect(
              cell.size.shortestSide,
              greaterThanOrEqualTo(kMinInteractiveDimension),
            );
          }
          for (final stop in tester.renderObjectList<RenderBox>(
            find.byTooltip('Stop run'),
          )) {
            expect(
              stop.size.shortestSide,
              greaterThanOrEqualTo(kMinInteractiveDimension),
            );
          }
          expect(
            find.byWidgetPredicate(
              (w) =>
                  w is WorkbenchRowCell &&
                  (w.title == 'Simulator' || w.title == 'Sim'),
            ),
            findsWidgets,
          );
          expect(
            find.byWidgetPredicate(
              (w) =>
                  w is WorkbenchRowCell &&
                  (w.title == 'iPhone' || w.title == 'Phone') &&
                  w.tooltip.contains('on iPhone'),
            ),
            findsWidgets,
          );
          if (activity.deploy) {
            expect(find.text('Queued', findRichText: true), findsWidgets);
          }
        }
        if (_reviewDir.isEmpty) return;
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('$_reviewDir/${activity.name}_$fileName.png'),
        );
      });
    }
  }
}
