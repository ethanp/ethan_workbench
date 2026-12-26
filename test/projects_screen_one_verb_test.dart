import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/projects/projects_screen.dart';

import 'support/projects_screen_sample.dart';

void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

  testWidgets('the phone lists one verb at a time', (tester) async {
    EScreenFixture.ethansIphone.apply(tester);
    final SampleCheckouts checkouts = (await tester.runAsync(
      SampleCheckouts.create,
    ))!;
    addTearDown(checkouts.delete);
    final StubLocalRunRegistry registry = StubLocalRunRegistry([]);
    addTearDown(registry.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        home: ProjectsScreen(
          monitorsMacPower: false,
          trigger: sampleDeployTrigger(checkouts.projects, onPhone: true),
          localRunRegistry: registry,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));

    Future<void> switchTo(String verb) async {
      await tester.tap(find.text(verb).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    Finder cell(String tooltipStart) => find.byWidgetPredicate(
      (widget) =>
          widget is Tooltip &&
          (widget.message?.startsWith(tooltipStart) ?? false),
    );

    // Deploy: installable apps only, one column per device, iPhone first.
    expect(find.text('ethan_ui'), findsNothing);
    expect(cell('Deploy to iPhone'), findsWidgets);
    expect(cell('Run on'), findsNothing);
    expect(cell('Commit ·'), findsNothing);
    expect(
      tester.getTopLeft(find.text('IPHONE')).dx,
      lessThan(tester.getTopLeft(find.text('MAC')).dx),
    );
    expect(find.textContaining('Deploy all'), findsOneWidget);

    await switchTo('Run');
    expect(cell('Run on Simulator'), findsWidgets);
    expect(cell('Deploy to'), findsNothing);
    expect(find.textContaining('Deploy all'), findsNothing);

    await switchTo('Source');
    expect(find.text('ethan_ui'), findsOneWidget);
    expect(cell('Commit ·'), findsWidgets);
    expect(cell('Line age ·'), findsWidgets);
    expect(cell('Deploy to'), findsNothing);
    expect(find.textContaining('Commit all'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
