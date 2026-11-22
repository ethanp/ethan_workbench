import 'dart:math' as math;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../run/flutter_run_device.dart';
import '../run/local_run_state.dart';
import '../commit/uncommitted_change_counts.dart';
import 'workbench_project.dart';
import 'workbench_row_identity.dart';
import 'workbench_row_layout.dart';
import 'workbench_row_line_age_and_commit_cluster.dart';
import 'workbench_row_platform_cluster.dart';

/// One project in the workbench list: identity + Line age / Commit + Run/Deploy.
class const ProjectWorkbenchRow({
  super.key,
  required final WorkbenchProject project,
  required final List<DeployPlatform> platforms,
  required final LocalRunState Function(FlutterRunDevice device) runStateFor,
  required final bool canRunLocally,
  required final bool showLineAge,
  final String lineAgeSubtitle = '…',
  final bool showCommit = false,
  final UncommittedChangeCounts? uncommittedChanges,
  final DeployJob? ongoingDeploy,
  final List<DeployJob> waitingDeploys = const [],
  required final VoidCallback onLineAge,
  final VoidCallback? onCommit,
  required final ValueChanged<DeployPlatform> onDeploy,
  required final ValueChanged<FlutterRunDevice> onRun,
  required final ValueChanged<FlutterRunDevice> onStopRun,
  required final VoidCallback onOpenOngoingDeploy,
}) extends StatelessWidget {
  /// Width at which identity / Line age + Commit / clusters sit at maxima.
  /// Further width is unused blank inside the row (list padding is not included).
  static double saturatedWidth({
    required int platformCount,
    required bool showLineAgeAndCommit,
    required bool compact,
  }) {
    final rowPadH = compact
        ? WorkbenchRowLayout.compactRowPadH
        : WorkbenchRowLayout.rowPadH;
    final clusterGap = compact
        ? WorkbenchRowLayout.compactClusterGap
        : WorkbenchRowLayout.clusterGap;
    final clusterCount = math.max(0, platformCount);
    return rowPadH * 2 +
        WorkbenchRowSlotWidths(
          identity: compact
              ? WorkbenchRowLayout.compactIdentityMaxWidth
              : WorkbenchRowLayout.identityMaxWidth,
          lineAgeAndCommit: showLineAgeAndCommit
              ? WorkbenchRowLayout.lineAgeAndCommitWidth
              : 0,
          cluster: clusterCount > 0 ? WorkbenchRowLayout.clusterWidth : 0,
        ).occupied(clusterGap: clusterGap, platformCount: clusterCount);
  }

  @override
  Widget build(BuildContext context) {
    final compact = EWidthClass.of(context).isCompact;
    final rowPadH = compact
        ? WorkbenchRowLayout.compactRowPadH
        : WorkbenchRowLayout.rowPadH;
    return ESurface(
      kind: ESurfaceKind.row,
      attention:
          project.hasChangedSources ||
          FlutterRunDevice.all.any(
            (device) => _activeRunStatus(device) != null,
          ) ||
          ongoingDeploy != null,
      padding: EdgeInsets.fromLTRB(
        rowPadH,
        WorkbenchRowLayout.rowPadV,
        rowPadH,
        WorkbenchRowLayout.rowPadV,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) =>
            _identityBesideActions(constraints.maxWidth, compact: compact),
      ),
    );
  }

  /// Identity centers on the row's height; the clusters beside it
  /// top-align, since a three-cell cluster is taller than a two-cell one.
  Widget _identityBesideActions(double maxWidth, {required bool compact}) {
    final clusterGap = compact
        ? WorkbenchRowLayout.compactClusterGap
        : WorkbenchRowLayout.clusterGap;
    final widths = WorkbenchRowSlotWidths.allocate(
      maxWidth: maxWidth,
      platformCount: platforms.length,
      compact: compact,
      showLineAgeOrCommit: showLineAge || showCommit,
    );
    final List<Widget> actions = _actionSlots(widths, clusterGap: clusterGap);
    return Row(
      children: [
        if (widths.identity > 0)
          SizedBox(
            width: widths.identity,
            child: WorkbenchRowIdentity(project: project),
          ),
        if (widths.identity > 0 && actions.isNotEmpty)
          const SizedBox(width: ELayout.spaceMd),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: actions),
      ],
    );
  }

  List<Widget> _actionSlots(
    WorkbenchRowSlotWidths widths, {
    required double clusterGap,
  }) {
    final children = <Widget>[];
    void addSlot(double width, Widget child) {
      if (width <= 0) return;
      if (children.isNotEmpty) children.add(SizedBox(width: clusterGap));
      children.add(SizedBox(width: width, child: child));
    }

    addSlot(
      widths.lineAgeAndCommit,
      WorkbenchRowLineAgeAndCommitCluster(
        showLineAge: showLineAge,
        lineAgeSubtitle: lineAgeSubtitle,
        onLineAge: onLineAge,
        showCommit: showCommit,
        uncommittedChanges: uncommittedChanges,
        onCommit: onCommit,
      ),
    );
    for (final platform in platforms) {
      addSlot(
        widths.cluster,
        WorkbenchRowPlatformCluster(
          project: project,
          platform: platform,
          runStateFor: runStateFor,
          canRunLocally: canRunLocally,
          ongoingDeploy: ongoingDeploy,
          waitingDeploys: waitingDeploys,
          onDeploy: onDeploy,
          onRun: onRun,
          onStopRun: onStopRun,
          onOpenOngoingDeploy: onOpenOngoingDeploy,
        ),
      );
    }
    return children;
  }

  LocalRunStatus? _activeRunStatus(FlutterRunDevice device) {
    final runState = runStateFor(device);
    if (!runState.status.isActive) return null;
    return runState.status;
  }
}
