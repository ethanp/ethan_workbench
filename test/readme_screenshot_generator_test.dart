import 'package:ethan_ui/ethan_ui.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/projects/projects_screen.dart';
import 'package:workbench/run/flutter_run_device.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/projects_screen_sample.dart';

const _desktopSize = Size(1600, 900);

void main() {
  setUpAll(ETheme.loadFontsForWidgetTests);

  testWidgets('writes projects homescreen for README', (tester) async {
    await tester.binding.setSurfaceSize(_desktopSize);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final SampleCheckouts checkouts = (await tester.runAsync(
      SampleCheckouts.create,
    ))!;
    addTearDown(checkouts.delete);

    final bookTrack = runningControls(
      projectId: 'books',
      projectName: 'books',
      device: FlutterRunDevice.macos,
    );
    final registry = StubLocalRunRegistry([
      bookTrack,
      idleControls(
        projectId: 'workouts',
        projectName: 'workouts',
        device: FlutterRunDevice.macos,
      ),
      idleControls(
        projectId: 'finances',
        projectName: 'finances',
        device: FlutterRunDevice.macos,
      ),
      idleControls(
        projectId: 'health',
        projectName: 'health',
        device: FlutterRunDevice.macos,
      ),
    ]);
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
    await tester.pump(const Duration(milliseconds: 50));
    // Finish the layout animations the screen load started.
    await tester.pump(const Duration(seconds: 2));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../screenshots/projects.png'),
    );
  });
}
