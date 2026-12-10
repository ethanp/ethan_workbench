import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/projects/projects_screen.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:workbench/run/flutter_run_device.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/projects_screen_sample.dart';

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
  setUpAll(ETheme.loadAssetsForWidgetTests);

  testWidgets(
    'projects screen fits the meSim screen without cutting off text',
    (tester) async {
      EScreenFixture.ethansIphone.apply(tester);
      final SampleCheckouts checkouts = (await tester.runAsync(
        SampleCheckouts.create,
      ))!;
      addTearDown(checkouts.delete);
      final registry = StubLocalRunRegistry([
        runningControls(
          projectId: 'books',
          projectName: 'books',
          device: FlutterRunDevice.meSim,
        ),
        runningControls(
          projectId: 'finances',
          projectName: 'finances',
          device: FlutterRunDevice.iphone,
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
              _deployedWithChanges(checkouts.projects),
              showLineAgeAnalysis: false,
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
    },
  );
}
