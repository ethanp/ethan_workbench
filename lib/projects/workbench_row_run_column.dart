import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_platform.dart';
import '../run/flutter_run_device.dart';
import '../run/local_run_state.dart';
import '../ui/workbench_domain_appearance.dart';
import 'workbench_row_cell.dart';
import 'workbench_row_detail.dart';
import 'workbench_row_layout.dart';

/// RUN: a cell per local `flutter run` device of every preferred platform,
/// stacked in the same order in every row. A cell never spells out its
/// run's state: its tint carries it (red on an exception), the stop control
/// shows while the run can be stopped, and the tooltip names it.
class const WorkbenchRowRunColumn({
  /// Supported install targets in the list's preferred order.
  required final List<DeployPlatform> platforms,
  required final LocalRunState Function(FlutterRunDevice device) runStateFor,
  required final ValueChanged<FlutterRunDevice> onRun,
  required final ValueChanged<FlutterRunDevice> onStopRun,
}) {
  /// The column at [details]: every device's name when shown, and room for
  /// the stop control in every cell so a run starting never resizes it.
  static WorkbenchColumnWidths measure(
    List<DeployPlatform> platforms, {
    required WorkbenchRowDetails details,
    required TextScaler textScaler,
    required double minimumTargetSize,
  }) {
    final List<String> titles = details.shows(WorkbenchRowDetail.runDeviceNames)
        ? [
            for (final (_, device) in platforms.runTargets) device.runColumnName,
          ]
        : const [];
    return WorkbenchColumnWidths(
      width: WorkbenchRowCell.widthFor(
        textScaler: textScaler,
        titles: titles,
        hasTrailingControl: true,
        minimumTargetSize: minimumTargetSize,
      ),
      titleWidth: WorkbenchRowCell.titleWidthFor(
        titles,
        textScaler: textScaler,
      ),
    );
  }

  List<Widget> cells(WorkbenchRowLayout layout) {
    final bool showsNames = layout.details.shows(
      WorkbenchRowDetail.runDeviceNames,
    );
    return [
      for (final (platform, device) in platforms.runTargets)
        _runCell(device, platform: platform, showsName: showsNames),
    ];
  }

  Widget _runCell(
    FlutterRunDevice runDevice, {
    required DeployPlatform platform,
    required bool showsName,
  }) {
    final LocalRunState runState = runStateFor(runDevice);
    final LocalRunStatus? activeStatus = runState.status.isActive
        ? runState.status
        : null;
    final bool runHasException =
        activeStatus != null && runState.flutterException != null;
    return WorkbenchRowCell(
      icon: runDevice.icon,
      accent: platform.accent,
      title: showsName ? runDevice.runColumnName : null,
      tooltip: activeStatus == null
          ? 'Run on ${runDevice.runColumnName}'
          : '${runHasException ? 'Exception' : activeStatus.chipLabel} on '
                '${runDevice.runColumnName}',
      tint: runHasException ? EStatusTone.danger : activeStatus?.chipTone,
      trailingControl:
          activeStatus == LocalRunStatus.starting ||
              activeStatus == LocalRunStatus.running
          ? WorkbenchRunStopControl(onStop: () => onStopRun(runDevice))
          : null,
      onActivated: () => onRun(runDevice),
    );
  }
}

/// Keep physical devices opposite their install targets. Simulator has no
/// install counterpart, so it follows every physical device.
extension on List<DeployPlatform> {
  Iterable<(DeployPlatform, FlutterRunDevice)> get runTargets sync* {
    for (final platform in this) {
      yield (platform, switch (platform) {
        DeployPlatform.macos => FlutterRunDevice.macos,
        DeployPlatform.ios => FlutterRunDevice.iphone,
      });
    }
    if (contains(DeployPlatform.ios)) yield (DeployPlatform.ios, FlutterRunDevice.meSim);
  }
}

/// Stops a live run from its RUN cell.
class const WorkbenchRunStopControl({required final VoidCallback onStop})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Stop run',
      child: InkResponse(
        onTap: onStop,
        radius: WorkbenchRowCell.trailingControlSize,
        child: Icon(
          Icons.stop_rounded,
          size: WorkbenchRowCell.trailingControlSize,
          color: EColors.danger,
        ),
      ),
    );
  }
}
