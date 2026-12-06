import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/projects/homescreen_side_panel_selection.dart';
import 'package:workbench/deploy/deploy_queue_panel.dart';
import 'package:workbench/run/flutter_run_device.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/projects_screen_sample.dart';

void main() {
  HomescreenSidePanelSelection selectionWithRun() {
    final rails = HomescreenSidePanelSelection(onChanged: () {});
    rails.inlineRun = runningControls(
      projectId: 'weather',
      projectName: 'weather',
      device: FlutterRunDevice.macos,
    );
    return rails;
  }

  test('a collapsed Run rail takes only its edge strip', () {
    final rails = selectionWithRun()..foldRun();
    final widths = rails.widths(hasQueuePanelContent: false);
    expect(widths.minWidth, HomescreenSidePanelSelection.foldedWidth);
    expect(widths.maxWidth, widths.minWidth);
    expect(rails.inlineRun, isNotNull);
    rails.unfoldRun();
    expect(
      rails.widths(hasQueuePanelContent: false).minWidth,
      HomescreenSidePanelSelection.runWidths.minWidth,
    );
  });

  test('the open section determines the shared panel width', () {
    final panel = selectionWithRun()..foldRun();
    expect(
      panel.widths(hasQueuePanelContent: true).minWidth,
      DeployQueuePanel.queueOnlyWidth,
    );
    panel.unfoldRun();
    panel.foldDeploy();
    expect(
      panel.widths(hasQueuePanelContent: true).minWidth,
      HomescreenSidePanelSelection.runWidths.minWidth,
    );
  });

  test('showing a deploy in the rail expands a collapsed queue rail', () {
    final rails = selectionWithRun()..foldDeploy();
    rails.showJob(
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
    expect(rails.deployFolded, isFalse);
  });
}
