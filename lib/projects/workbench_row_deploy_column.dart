import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../ui/widgets/workbench_action_cluster.dart';
import '../ui/workbench_domain_appearance.dart';
import 'workbench_project.dart';

/// DEPLOY column: a line per preferred platform, named by where the deploy
/// installs (`iPhone`, `Mac`), with its status shown by tinting the line.
class const WorkbenchRowDeployColumn({
  required final WorkbenchProject project,
  required final List<DeployPlatform> platforms,
  required final DeployJob? ongoingDeploy,
  required final List<DeployJob> waitingDeploys,
  required final ValueChanged<DeployPlatform> onDeploy,
  required final VoidCallback onOpenOngoingDeploy,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return WorkbenchActionCluster(
      arrangement: WorkbenchActionClusterArrangement.stacked,
      cells: platforms.mapL(
        (platform) => project.supports(platform)
            ? _deployLine(platform)
            : _unavailableLine(platform),
      ),
    );
  }

  WorkbenchActionClusterCell _deployLine(DeployPlatform platform) {
    final DeployJob? ongoing = ongoingDeploy;
    if (ongoing != null &&
        !ongoing.status.isTerminal &&
        ongoing.platform == platform) {
      return WorkbenchActionClusterCell(
        icon: platform.icon,
        actionName: 'Deploy to ${platform.deployTargetLabel}',
        accent: platform.accent,
        statusLabel: ongoing.status.pillLabel,
        statusTone: ongoing.status.statusTone,
        live: true,
        onActivated: onOpenOngoingDeploy,
      );
    }

    final DateTime? lastDeployedAt = project.lastDeployedAt[platform];
    final DeployJob? waitingDeploy = _waitingDeployFor(platform);
    final DeploySourceStatus sourceStatus = project.sourceStatusFor(platform);
    return WorkbenchActionClusterCell(
      icon: platform.icon,
      actionName: 'Deploy to ${platform.deployTargetLabel}',
      accent: platform.accent,
      detail: lastDeployedAt?.relativeTimeAgo() ?? 'Never',
      statusLabel: waitingDeploy != null ? 'Queued' : sourceStatus.chipLabel,
      statusTone: waitingDeploy != null
          ? waitingDeploy.status.statusTone
          : sourceStatus.chipTone,
      onActivated: () => onDeploy(platform),
    );
  }

  WorkbenchActionClusterCell _unavailableLine(DeployPlatform platform) {
    return WorkbenchActionClusterCell(
      icon: platform.icon,
      actionName: platform.deployTargetLabel,
      accent: EColors.textMuted,
      detail: 'No target',
      onActivated: null,
    );
  }

  DeployJob? _waitingDeployFor(DeployPlatform platform) {
    for (final job in waitingDeploys) {
      if (job.projectId == project.projectId && job.platform == platform) {
        return job;
      }
    }
    return null;
  }
}
