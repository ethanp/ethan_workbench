import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../run/flutter_run_device.dart';
import '../run/local_run_state.dart';
import '../ui/widgets/workbench_action_cluster.dart';
import 'workbench_project.dart';
import 'workbench_row_deploy_column.dart';
import 'workbench_row_identity.dart';
import 'workbench_row_layout.dart';
import 'workbench_row_run_column.dart';
import 'workbench_row_surface.dart';

/// One project in the workbench list: identity, then RUN / DEPLOY / SOURCE
/// wells under the list's column headers.
class const ProjectWorkbenchRow({
  super.key,
  required final WorkbenchProject project,
  required final WorkbenchRowColumns columns,

  /// This project's platforms; empty leaves RUN and DEPLOY blank.
  required final List<DeployPlatform> platforms,
  required final LocalRunState Function(FlutterRunDevice device) runStateFor,

  /// The SOURCE well: the repo's Line age and Commit, or only this app's
  /// folder diff when the row sits in a repo group.
  required final Widget source,
  final DeployJob? ongoingDeploy,
  final List<DeployJob> waitingDeploys = const [],
  required final ValueChanged<DeployPlatform> onDeploy,
  required final ValueChanged<FlutterRunDevice> onRun,
  required final ValueChanged<FlutterRunDevice> onStopRun,
  required final VoidCallback onOpenOngoingDeploy,
  final BorderRadius? borderRadius,
}) extends StatelessWidget {
  bool get _needsAttention =>
      project.hasChangedSources ||
      FlutterRunDevice.all.any(
        (device) => runStateFor(device).status.isActive,
      ) ||
      ongoingDeploy != null;

  @override
  Widget build(BuildContext context) {
    return WorkbenchRowSurface(
      columns: columns,
      attention: _needsAttention,
      borderRadius: borderRadius,
      identity: WorkbenchRowIdentity(project: project),
      run: platforms.isEmpty
          ? const SizedBox(height: WorkbenchActionCluster.wellHeight)
          : WorkbenchRowRunColumn(
              project: project,
              platforms: platforms,
              runStateFor: runStateFor,
              onRun: onRun,
              onStopRun: onStopRun,
            ),
      deploy: platforms.isEmpty
          ? const SizedBox(height: WorkbenchActionCluster.wellHeight)
          : WorkbenchRowDeployColumn(
              project: project,
              platforms: platforms,
              ongoingDeploy: ongoingDeploy,
              waitingDeploys: waitingDeploys,
              onDeploy: onDeploy,
              onOpenOngoingDeploy: onOpenOngoingDeploy,
            ),
      source: source,
    );
  }
}
