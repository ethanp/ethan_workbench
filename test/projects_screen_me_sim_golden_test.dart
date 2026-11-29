import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_workbench/deploy/deploy_platform.dart';
import 'package:ethan_workbench/projects/projects_screen.dart';
import 'package:ethan_workbench/projects/workbench_project.dart';
import 'package:ethan_workbench/run/flutter_run_device.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/projects_screen_sample.dart';

/// The meSim simulator's screen in logical points (1290x2796 at 3x), with the
/// text size the simulator is set to.
const _meSimScreenSize = Size(430, 932);
const _meSimTextScaler = TextScaler.linear(1.235);

/// The whole projects screen, as it opens on the phone: no text may be cut
/// off, and the golden shows how it looks.
/// Every app deployed 7 hours ago to both platforms, the first two apps with
/// changes since: the screen shows `Changed` chips and `7h ago` captions.
List<WorkbenchProject> _deployedWithChanges(List<WorkbenchProject> projects) {
  return [
    for (final (int index, WorkbenchProject project) in projects.indexed)
      project.copyWith(
        lastDeployedAt: {
          for (final DeployPlatform platform in project.platforms)
            platform: DateTime.now().subtract(const Duration(hours: 7)),
        },
        sourceStatus: {
          for (final DeployPlatform platform in project.platforms)
            platform: index < 2
                ? DeploySourceStatus.changed
                : DeploySourceStatus.unchanged,
        },
      ),
  ];
}

void main() {
  setUpAll(ETheme.loadFontsForWidgetTests);

  testWidgets('projects screen fits the meSim screen without cutting off text', (
    tester,
  ) async {
    final GoldenFileComparator exactComparator = goldenFileComparator;
    goldenFileComparator = ToleratingRealGitTimingComparator(
      exactComparator as LocalFileComparator,
    );
    addTearDown(() => goldenFileComparator = exactComparator);
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = _meSimScreenSize * 3;
    addTearDown(tester.view.reset);
    final SampleCheckouts checkouts = (await tester.runAsync(
      SampleCheckouts.create,
    ))!;
    addTearDown(checkouts.delete);
    final registry = StubLocalRunRegistry([
      runningControls(
        projectId: 'book_track',
        projectName: 'book_track',
        device: FlutterRunDevice.meSim,
      ),
      runningControls(
        projectId: 'spend_trends',
        projectName: 'spend_trends',
        device: FlutterRunDevice.iphone,
      ),
    ]);
    addTearDown(registry.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: _meSimTextScaler),
          child: child!,
        ),
        home: ProjectsScreen(
          trigger: sampleDeployTrigger(_deployedWithChanges(checkouts.projects)),
          localRunRegistry: registry,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await letGitRecountsFinish(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
    final List<String> truncated = [
      for (final RenderParagraph paragraph in tester.renderObjectList(
        find.byType(RichText),
      ))
        if (paragraph.didExceedMaxLines) paragraph.text.toPlainText(),
    ];
    expect(truncated, isEmpty);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../screenshots/projects-iphone14promax.png'),
    );
    await letGitRecountsFinish(tester);
  });
}
