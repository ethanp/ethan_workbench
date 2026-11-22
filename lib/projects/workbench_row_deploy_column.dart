import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../ui/widgets/e_action_cluster.dart';
import '../ui/workbench_domain_appearance.dart';
import 'workbench_project.dart';

/// DEPLOY column: a line per preferred platform, named by where the deploy
/// installs (`iPhone`, `Mac`), with its status chip inside the line.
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
    return EActionCluster(
      arrangement: EActionClusterArrangement.stacked,
      cells: platforms.mapL(
        (platform) => project.supports(platform)
            ? _deployLine(platform)
            : _unavailableLine(platform),
      ),
    );
  }

  EActionClusterCell _deployLine(DeployPlatform platform) {
    final DeployJob? ongoing = ongoingDeploy;
    if (ongoing != null &&
        !ongoing.status.isTerminal &&
        ongoing.platform == platform) {
      return EActionClusterCell(
        icon: Icons.rocket_launch_rounded,
        title: platform.deployTargetLabel,
        accent: platform.accent,
        detail: 'In progress',
        condensedLabel: platform.deployTargetLabel,
        statusLabel: ongoing.status.pillLabel,
        statusTone: ongoing.status.statusTone,
        live: true,
        onActivated: onOpenOngoingDeploy,
      );
    }

    final DateTime? lastDeployedAt = project.lastDeployedAt[platform];
    final DeployJob? waitingDeploy = _waitingDeployFor(platform);
    final DeploySourceStatus sourceStatus = project.sourceStatusFor(platform);
    return EActionClusterCell(
      icon: Icons.rocket_launch_rounded,
      title: platform.deployTargetLabel,
      accent: platform.accent,
      detail: lastDeployedAt?.relativeTimeAgo() ?? 'Never',
      condensedLabel: platform.deployTargetLabel,
      statusLabel: waitingDeploy != null ? 'Queued' : sourceStatus.chipLabel,
      statusTone: waitingDeploy != null
          ? waitingDeploy.status.statusTone
          : sourceStatus.chipTone,
      onActivated: () => onDeploy(platform),
    );
  }

  EActionClusterCell _unavailableLine(DeployPlatform platform) {
    return EActionClusterCell(
      icon: Icons.rocket_launch_rounded,
      title: platform.deployTargetLabel,
      accent: EColors.textMuted,
      detail: 'No ${platform.label} target',
      condensedLabel: platform.deployTargetLabel,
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
