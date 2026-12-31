import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/projects/projects_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/support/projects_screen_sample.dart';

/// Draws the README's picture of the projects screen:
/// `flutter test tool/readme_screenshot.dart --update-goldens`
void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

  testWidgetsAtScreenshotMoment('writes projects homescreen for README', (tester) async {
    EScreenFixture.macWindow(
      width: 1600,
      height: 900,
      pixelRatio: 1,
    ).apply(tester);
    final SampleCheckouts checkouts = (await tester.runAsync(
      SampleCheckouts.create,
    ))!;
    addTearDown(checkouts.delete);

    final registry = SampleFleetActivity.runRegistry();
    addTearDown(registry.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        home: ProjectsScreen(
          monitorsMacPower: false,
          trigger: sampleDeployTrigger(
            checkouts.projects,
            activeJob: DeployJob(
              jobId: 'job-workouts',
              projectId: 'workouts',
              projectName: 'workouts',
              platform: DeployPlatform.ios,
              force: false,
              status: DeployJobStatus.running,
              log: 'building…',
              createdAt: DateTime(2026, 9, 12),
            ),
          ),
          localRunRegistry: registry,
        ),
      ),
    );
    await tester.pump();
    await checkouts.precacheIcons(tester);
    await tester.pump(const Duration(milliseconds: 50));
    // Finish the layout animations the screen load started.
    await tester.pump(const Duration(seconds: 2));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../screenshots/projects.png'),
    );
  });
}
