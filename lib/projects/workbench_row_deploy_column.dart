import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../ui/widgets/workbench_action_cluster.dart';
import '../ui/workbench_domain_appearance.dart';
import 'workbench_project.dart';
import 'workbench_row_detail.dart';
import 'workbench_row_layout.dart';

/// DEPLOY column: a line per preferred platform, named by its icon, with
/// its status shown by tinting the line. Shows the row's
/// [WorkbenchRowDetails]: status words, then ages, drop as it narrows.
class const WorkbenchRowDeployColumn({
  required final WorkbenchProject project,
  required final List<DeployPlatform> platforms,
  required final DeployJob? ongoingDeploy,
  required final List<DeployJob> waitingDeploys,
  required final ValueChanged<DeployPlatform> onDeploy,
  required final VoidCallback onOpenOngoingDeploy,
}) extends StatelessWidget {
  /// `No target` / `12mo ago`, the widest age.
  static const _ageTextWidth = 64.0;

  /// `Changed` / `Running` after the age, the widest deploy status words.
  static const _statusWordTextWidth = 64.0;

  /// The column's width at [details]: age and status word, either one, or
  /// icons alone.
  static double widthShowing(
    WorkbenchRowDetails details, {
    required double textScale,
  }) {
    final double textWidth =
        (details.shows(WorkbenchRowDetail.deployAges) ? _ageTextWidth : 0) +
        (details.shows(WorkbenchRowDetail.statusWords)
            ? _statusWordTextWidth
            : 0);
    if (textWidth == 0) return WorkbenchActionCluster.iconOnlyWidth;
    return WorkbenchActionCluster.widthForText(
      WorkbenchRowLayout.textWidth(textWidth, textScale),
    ).ceilToDouble();
  }

  @override
  Widget build(BuildContext context) {
    final WorkbenchRowDetails details = WorkbenchRowDetails.of(context);
    return WorkbenchActionCluster(
      cells: platforms.mapL(
        (platform) => project.supports(platform)
            ? _deployLine(platform, details: details)
            : _unavailableLine(platform, details: details),
      ),
    );
  }

  WorkbenchActionClusterCell _deployLine(
    DeployPlatform platform, {
    required WorkbenchRowDetails details,
  }) {
    final bool showsStatusWord = details.shows(WorkbenchRowDetail.statusWords);
    final String deployTo = 'Deploy to ${platform.deployTargetLabel}';
    final DeployJob? ongoing = ongoingDeploy;
    if (ongoing != null &&
        !ongoing.status.isTerminal &&
        ongoing.platform == platform) {
      return WorkbenchActionClusterCell(
        icon: platform.icon,
        tooltip: '$deployTo · ${ongoing.status.pillLabel}',
        accent: platform.accent,
        statusLabel: showsStatusWord ? ongoing.status.pillLabel : null,
        statusTone: ongoing.status.statusTone,
        live: true,
        onActivated: onOpenOngoingDeploy,
      );
    }

    final String age =
        project.lastDeployedAt[platform]?.relativeTimeAgo() ?? 'Never';
    final DeployJob? waitingDeploy = _waitingDeployFor(platform);
    final DeploySourceStatus sourceStatus = project.sourceStatusFor(platform);
    final String? statusWord = waitingDeploy != null
        ? 'Queued'
        : sourceStatus.chipLabel;
    return WorkbenchActionClusterCell(
      icon: platform.icon,
      tooltip: [deployTo, age, ?statusWord].join(' · '),
      accent: platform.accent,
      detail: details.shows(WorkbenchRowDetail.deployAges) ? age : null,
      statusLabel: showsStatusWord ? statusWord : null,
      statusTone: waitingDeploy != null
          ? waitingDeploy.status.statusTone
          : sourceStatus.chipTone,
      onActivated: () => onDeploy(platform),
    );
  }

  WorkbenchActionClusterCell _unavailableLine(
    DeployPlatform platform, {
    required WorkbenchRowDetails details,
  }) {
    return WorkbenchActionClusterCell(
      icon: platform.icon,
      tooltip: '${platform.deployTargetLabel} · No target',
      accent: EColors.textMuted,
      detail: details.shows(WorkbenchRowDetail.deployAges) ? 'No target' : null,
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
