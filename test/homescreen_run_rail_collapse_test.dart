import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/projects/homescreen_rail_selection.dart';
import 'package:workbench/projects/workbench_row_layout.dart';
import 'package:workbench/run/flutter_run_device.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/projects_screen_sample.dart';

void main() {
  const columns = WorkbenchRowColumns(
    platforms: [DeployPlatform.ios, DeployPlatform.macos],
    canRunLocally: true,
    showSource: true,
  );

  HomescreenRailSelection selectionWithRun() {
    final rails = HomescreenRailSelection(onChanged: () {});
    rails.inlineRun = runningControls(
      projectId: 'weather',
      projectName: 'weather',
      device: FlutterRunDevice.macos,
    );
    return rails;
  }

  test('a collapsed Run rail takes only its edge strip', () {
    final rails = selectionWithRun()..collapseRunRail();
    final widths = rails.paneWidths(
      totalWidth: 1600,
      compact: false,
      textScale: 1,
      rowColumns: columns,
      hasQueuePanelContent: false,
    );
    expect(widths.run, HomescreenRailSelection.collapsedRailWidth);
    expect(widths.deploy, 0);
  });

  test('a collapsed Run rail gives its width to the queue rail', () {
    final rails = selectionWithRun()..collapseRunRail();
    final widths = rails.paneWidths(
      totalWidth: 1600,
      compact: false,
      textScale: 1,
      rowColumns: columns,
      hasQueuePanelContent: true,
    );
    expect(widths.run, HomescreenRailSelection.collapsedRailWidth);
    expect(
      widths.deploy,
      greaterThanOrEqualTo(HomescreenRailSelection.queueOnlyWidth),
    );
  });

  test('expanding restores the full Run rail', () {
    final rails = selectionWithRun()
      ..collapseRunRail()
      ..expandRunRail();
    final widths = rails.paneWidths(
      totalWidth: 1600,
      compact: false,
      textScale: 1,
      rowColumns: columns,
      hasQueuePanelContent: false,
    );
    expect(
      widths.run,
      greaterThanOrEqualTo(HomescreenRailSelection.detailPaneMinWidth),
    );
  });

  test('a collapsed queue rail leaves the Run rail the surplus', () {
    final rails = selectionWithRun()..collapseDeployRail();
    final widths = rails.paneWidths(
      totalWidth: 1600,
      compact: false,
      textScale: 1,
      rowColumns: columns,
      hasQueuePanelContent: true,
    );
    expect(widths.deploy, HomescreenRailSelection.collapsedRailWidth);
    expect(widths.run, greaterThan(HomescreenRailSelection.detailPaneMinWidth));
  });

  test('showing a deploy in the rail expands a collapsed queue rail', () {
    final rails = selectionWithRun()..collapseDeployRail();
    rails.showJobInSideRail(
      DeployJob(
        jobId: 'job',
        projectId: 'weather',
        projectName: 'weather',
        platform: DeployPlatform.macos,
        force: false,
        status: DeployJobStatus.running,
        log: '',
        createdAt: DateTime(2026),
      ),
    );
    expect(rails.deployRailCollapsed, isFalse);
  });
}
