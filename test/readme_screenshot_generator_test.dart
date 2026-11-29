import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_workbench/deploy/deploy_job.dart';
import 'package:ethan_workbench/deploy/deploy_platform.dart';
import 'package:ethan_workbench/projects/projects_screen.dart';
import 'package:ethan_workbench/run/flutter_run_device.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/projects_screen_sample.dart';



const _desktopSize = Size(1600, 900);

void main() {
  setUpAll(ETheme.loadFontsForWidgetTests);

  testWidgets('writes projects homescreen for README', (tester) async {
    final GoldenFileComparator exactComparator = goldenFileComparator;
    goldenFileComparator = ToleratingRealGitTimingComparator(
      exactComparator as LocalFileComparator,
    );
    addTearDown(() => goldenFileComparator = exactComparator);
    await tester.binding.setSurfaceSize(_desktopSize);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final SampleCheckouts checkouts = (await tester.runAsync(
      SampleCheckouts.create,
    ))!;
    addTearDown(checkouts.delete);

    final bookTrack = runningControls(
      projectId: 'book_track',
      projectName: 'book_track',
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
        projectId: 'spend_trends',
        projectName: 'spend_trends',
        device: FlutterRunDevice.macos,
      ),
      idleControls(
        projectId: 'health_notes',
        projectName: 'health_notes',
        device: FlutterRunDevice.macos,
      ),
    ]);
    addTearDown(registry.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        home: ProjectsScreen(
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
    await letGitRecountsFinish(tester);
    // Finish the layout animations that the recounts started, so the capture
    // does not depend on how far real time moved them.
    await tester.pump(const Duration(seconds: 2));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../screenshots/projects.png'),
    );
    // The golden comparison runs in real time, so recounts move on during it.
    await letGitRecountsFinish(tester);
  });
}
