import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/projects/run_side_panel_selection.dart';
import 'package:workbench/run/flutter_run_device.dart';

import 'support/projects_screen_sample.dart';

void main() {
  test('a folded run takes only its edge strip and keeps its run', () {
    final panel = RunSidePanelSelection(onChanged: () {})
      ..showRun(
        runningControls(
          projectId: 'weather',
          projectName: 'weather',
          device: FlutterRunDevice.macos,
        ),
      )
      ..fold();
    expect(panel.widths.minWidth, RunSidePanelSelection.foldedWidth);
    expect(panel.widths.maxWidth, RunSidePanelSelection.foldedWidth);
    expect(panel.shownRun, isNotNull);
    panel.unfold();
    expect(panel.widths, RunSidePanelSelection.runWidths);
    panel.close();
    expect(panel.widths.maxWidth, 0);
  });
}
