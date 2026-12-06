import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_platform.dart';
import '../run/flutter_run_device.dart';
import '../run/local_run_state.dart';
import '../ui/widgets/workbench_action_cluster.dart';
import '../ui/workbench_domain_appearance.dart';
import 'workbench_project.dart';
import 'workbench_row_detail.dart';
import 'workbench_row_layout.dart';

/// RUN column: a line per local `flutter run` device of every preferred
/// platform, so lines line up across rows. Shows the row's
/// [WorkbenchRowDetails]: device names drop as it narrows. A line never
/// spells out its run's state: the stop control, tint, and left edge (red on
/// an exception) carry it, and the tooltip names it.
class const WorkbenchRowRunColumn({
  required final WorkbenchProject project,
  required final List<DeployPlatform> platforms,
  required final LocalRunState Function(FlutterRunDevice device) runStateFor,
  required final ValueChanged<FlutterRunDevice> onRun,
  required final ValueChanged<FlutterRunDevice> onStopRun,
}) extends StatelessWidget {
  /// `Simulator`, the widest device name.
  static const _nameTextWidth = 66.0;

  /// The column's width at [details]: device names, else icons alone.
  static double widthShowing(
    WorkbenchRowDetails details, {
    required double textScale,
  }) {
    if (!details.shows(WorkbenchRowDetail.runDeviceNames)) {
      return WorkbenchActionCluster.iconOnlyWidth;
    }
    return WorkbenchActionCluster.widthForText(
      WorkbenchRowLayout.textWidth(_nameTextWidth, textScale),
    ).ceilToDouble();
  }

  @override
  Widget build(BuildContext context) {
    final WorkbenchRowDetails details = WorkbenchRowDetails.of(context);
    return WorkbenchActionCluster(
      cells: [
        for (final platform in platforms)
          for (final runDevice in platform.runDevices)
            project.supports(platform)
                ? _runLine(runDevice, platform: platform, details: details)
                : _unavailableLine(runDevice, details: details),
      ],
    );
  }

  WorkbenchActionClusterCell _runLine(
    FlutterRunDevice runDevice, {
    required DeployPlatform platform,
    required WorkbenchRowDetails details,
  }) {
    final LocalRunState runState = runStateFor(runDevice);
    final LocalRunStatus? activeStatus = runState.status.isActive
        ? runState.status
        : null;
    final bool runHasException =
        activeStatus != null && runState.flutterException != null;
    return WorkbenchActionClusterCell(
      icon: runDevice.icon,
      title: details.shows(WorkbenchRowDetail.runDeviceNames)
          ? runDevice.runColumnName
          : null,
      tooltip: activeStatus == null
          ? 'Run on ${runDevice.runColumnName}'
          : '${runHasException ? 'Exception' : activeStatus.chipLabel} on '
                '${runDevice.runColumnName}',
      accent: platform.accent,
      statusTone: runHasException ? EStatusTone.danger : activeStatus?.chipTone,
      live: activeStatus != null,
      liveControl: WorkbenchRunStopControl.maybe(
        runStatus: activeStatus,
        onStop: () => onStopRun(runDevice),
      ),
      onActivated: () => onRun(runDevice),
    );
  }

  WorkbenchActionClusterCell _unavailableLine(
    FlutterRunDevice runDevice, {
    required WorkbenchRowDetails details,
  }) {
    return WorkbenchActionClusterCell(
      icon: runDevice.icon,
      title: details.shows(WorkbenchRowDetail.runDeviceNames)
          ? runDevice.runColumnName
          : null,
      tooltip: '${runDevice.runColumnName} · No target',
      accent: EColors.textMuted,
      struckThrough: true,
      onActivated: null,
    );
  }
}

extension DeployPlatformRunDevices on DeployPlatform {
  List<FlutterRunDevice> get runDevices => switch (this) {
    DeployPlatform.ios => [FlutterRunDevice.meSim, FlutterRunDevice.iphone],
    DeployPlatform.macos => [FlutterRunDevice.macos],
  };
}

/// Stop control drawn in place of a live Run tile's play icon.
class const WorkbenchRunStopControl({required final VoidCallback onStop})
    extends StatelessWidget {
  static Widget? maybe({
    required LocalRunStatus? runStatus,
    required VoidCallback onStop,
  }) {
    if (runStatus != LocalRunStatus.starting &&
        runStatus != LocalRunStatus.running) {
      return null;
    }
    return WorkbenchRunStopControl(onStop: onStop);
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Stop run',
      child: InkWell(
        onTap: onStop,
        customBorder: const CircleBorder(),
        child: const SizedBox(
          width: 18,
          height: 18,
          child: Icon(
            Icons.stop_circle_rounded,
            size: 18,
            color: EColors.danger,
          ),
        ),
      ),
    );
  }
}
