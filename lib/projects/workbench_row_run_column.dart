import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_platform.dart';
import '../run/flutter_run_device.dart';
import '../run/local_run_state.dart';
import '../ui/widgets/workbench_action_cluster.dart';
import '../ui/workbench_domain_appearance.dart';
import 'workbench_project.dart';

/// RUN column: a tile per local `flutter run` device of every preferred
/// platform, so tiles line up across rows.
class const WorkbenchRowRunColumn({
  required final WorkbenchProject project,
  required final List<DeployPlatform> platforms,
  required final LocalRunState Function(FlutterRunDevice device) runStateFor,
  required final ValueChanged<FlutterRunDevice> onRun,
  required final ValueChanged<FlutterRunDevice> onStopRun,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return WorkbenchActionCluster(
      arrangement: WorkbenchActionClusterArrangement.sideBySide,
      cells: [
        for (final platform in platforms)
          for (final runDevice in platform.runDevices)
            project.supports(platform)
                ? _runTile(platform, runDevice)
                : _unavailableTile(platform, runDevice),
      ],
    );
  }

  WorkbenchActionClusterCell _runTile(
    DeployPlatform platform,
    FlutterRunDevice runDevice,
  ) {
    final LocalRunState runState = runStateFor(runDevice);
    final LocalRunStatus? activeStatus = runState.status.isActive
        ? runState.status
        : null;
    final bool runHasException =
        activeStatus != null && runState.flutterException != null;
    return WorkbenchActionClusterCell(
      icon: runDevice.icon,
      title: runDevice.runTileLabel,
      actionName: 'Run on ${runDevice.runTileLabel}',
      accent: platform.accent,
      condensedLabel: runDevice.runTileShortLabel,
      statusLabel: runHasException ? 'Exception' : activeStatus?.chipLabel,
      statusTone: runHasException ? EStatusTone.danger : activeStatus?.chipTone,
      live: activeStatus != null,
      liveControl: WorkbenchRunStopControl.maybe(
        runStatus: activeStatus,
        onStop: () => onStopRun(runDevice),
      ),
      onActivated: () => onRun(runDevice),
    );
  }

  WorkbenchActionClusterCell _unavailableTile(
    DeployPlatform platform,
    FlutterRunDevice runDevice,
  ) {
    return WorkbenchActionClusterCell(
      icon: runDevice.icon,
      title: runDevice.runTileLabel,
      accent: EColors.textMuted,
      detail: 'No target',
      condensedLabel: runDevice.runTileShortLabel,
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
