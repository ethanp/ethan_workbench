import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../phone/mac_presence.dart';
import '../projects/project_app_icon_tile.dart';
import '../ui/failure_card.dart';
import '../ui/verdict_header.dart';
import '../ui/workbench_domain_appearance.dart';
import 'deploy_batch.dart';
import 'deploy_failure.dart';
import 'deploy_platform.dart';
import 'deploy_run_record.dart';
import 'deployed_changes_summary.dart';

/// One batch of deploys: whether it succeeded, what failed and how to do it
/// again, then every app's result on each platform.
class const DeployBatchDetail({
  super.key,
  required final DeployBatch batch,
  required final Map<String, Uint8List> iconsByProjectId,
  required final ValueChanged<DeployRunRecord> onRunSelected,
  required final ValueChanged<DeployRunRecord> onDeployAgainRequested,

  /// The newest deploy of the run's app to its platform since the run, so that
  /// doing it again from here would be stale; null when there is none.
  required final DeployRunRecord? Function(DeployRunRecord run) laterDeployOf,

  /// The failed run being started again right now.
  required final String? startingAgainRunId,
}) extends StatelessWidget {
  static double get _tableIcon => ELayout.typeSize(20);
  static double get _tableRowHeight => ELayout.typeSize(28);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VerdictHeader(
          icon: batch.outcome.icon,
          tone: batch.outcome.statusTone,
          verdict: batch.verdict,
          caption: _whenCaption,
        ),
        for (final failedRun in batch.failedRuns) ...[
          ELayout.vSpace.sm,
          _failureCard(failedRun),
        ],
        for (final retriedRun in batch.retriedRuns) ...[
          ELayout.vSpace.sm,
          _retriedLine(retriedRun),
        ],
        ELayout.vSpace.md,
        _tableHeader(),
        for (final appName in batch.appNames) _appRow(appName),
      ],
    );
  }

  /// `Today, 8:03 to 8:20 PM · finished 10m ago`.
  String get _whenCaption {
    final String day = batch.startedAt.relativeDayOrDate;
    final String start = batch.startedAt.clockTime();
    final DateTime? finishedAt = batch.finishedAt;
    if (finishedAt == null) return '$day, since $start';
    final String finish = finishedAt.clockTime();
    final String finishedAgo = 'finished ${finishedAt.relativeTimeAgo()}';
    if (start == finish) return '$day, $start · $finishedAgo';
    final bool sameHalfOfDay =
        start.substring(start.length - 2) ==
        finish.substring(finish.length - 2);
    final String startCaption = sameHalfOfDay
        ? start.substring(0, start.length - 3)
        : start;
    return '$day, $startCaption to $finish · $finishedAgo';
  }

  Widget _failureCard(DeployRunRecord run) {
    final DeployRunRecord? laterDeploy = laterDeployOf(run);
    return FailureCard(
      icon: ProjectAppIconTile(
        iconPngBytes: iconsByProjectId[run.projectId],
        size: ELayout.typeSize(26),
      ),
      appName: run.appName,
      qualifier: run.platform.deployTargetLabel,
      whatFailed: run.failure?.step.failedLabel ?? run.outcome.label,
      why: run.failure?.reason,
      note: laterDeploy == null ? null : 'Deployed again since',
      action: laterDeploy == null ? _deployAgainButton(run) : null,
      onSelected: () => onRunSelected(laterDeploy ?? run),
    );
  }

  /// A failure the batch got past: quiet, as nothing is left to do about it.
  Widget _retriedLine(DeployRunRecord run) => InkWell(
    onTap: () => onRunSelected(run),
    child: Text(
      [
        '${run.appName} ${run.platform.deployTargetLabel} succeeded on retry',
        ?run.failure?.reason,
      ].join('. First try: '),
      style: EText.caption.muted.copyWith(height: 1.3),
    ),
  );

  Widget _deployAgainButton(DeployRunRecord run) {
    return NeedsMac(
      child: FilledButton(
        onPressed: startingAgainRunId == null
            ? () => onDeployAgainRequested(run)
            : null,
        style: FilledButton.styleFrom(
          backgroundColor: EColors.accentDeep,
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          textStyle: EText.label.medium,
        ),
        child: Text(
          startingAgainRunId == run.runId
              ? 'Starting'
              : run.failure?.step == DeployFailureStep.install
              ? 'Install again'
              : 'Deploy again',
        ),
      ),
    );
  }

  Widget _tableHeader() {
    return _tableRow(
      app: Text('App', style: EText.label.small.muted),
      cellFor: (platform) => Padding(
        padding: const EdgeInsets.only(left: _BatchRunCell.inset),
        child: Text(platform.deployTargetLabel, style: EText.label.small.muted),
      ),
    );
  }

  Widget _appRow(String appName) {
    return _tableRow(
      underRow: DeployedChangeSentences.of(batch.changesIn(appName)),
      app: Row(
        children: [
          ProjectAppIconTile(
            iconPngBytes: batch.iconOf(appName, iconsByProjectId),
            size: _tableIcon,
          ),
          ELayout.hSpace.sm,
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(appName, style: EText.label.medium),
            ),
          ),
          ELayout.hSpace.sm,
        ],
      ),
      cellFor: (platform) {
        final DeployRunRecord? run = batch.latestRunOf(appName, platform);
        if (run == null) return const SizedBox.shrink();
        return _BatchRunCell(run: run, onSelected: () => onRunSelected(run));
      },
    );
  }

  Widget _tableRow({
    required Widget app,
    required Widget Function(DeployPlatform platform) cellFor,
    Widget? underRow,
  }) {
    final cells = Row(
      children: [
        Expanded(flex: 5, child: app),
        for (final platform in const [DeployPlatform.ios, DeployPlatform.macos])
          Expanded(flex: 3, child: cellFor(platform)),
      ],
    );
    return Container(
      constraints: BoxConstraints(minHeight: _tableRowHeight),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: EColors.border)),
      ),
      alignment: Alignment.centerLeft,
      child: underRow == null
          ? cells
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(minHeight: _tableRowHeight),
                  child: cells,
                ),
                Padding(
                  padding: EdgeInsets.only(
                    left: _tableIcon + ELayout.spaceSm,
                    bottom: ELayout.spaceXs,
                  ),
                  child: underRow,
                ),
              ],
            ),
    );
  }
}

/// One app's result on one platform. Opens the deploy's log.
class const _BatchRunCell({
  required final DeployRunRecord run,
  required final VoidCallback onSelected,
}) extends StatelessWidget {
  /// Space around the plate's content; the column headers share it.
  static const inset = 6.0;

  @override
  Widget build(BuildContext context) {
    final bool failed = run.outcome == DeployOutcome.failed;
    return Align(
      alignment: Alignment.centerLeft,
      child: Tooltip(
        message:
            '${run.appName} on ${run.platform.deployTargetLabel}: '
            '${run.failure?.step.failedLabel ?? run.outcome.label}, '
            '${run.elapsed.formattedElapsed}. Open the log',
        child: Material(
          color: failed ? EColors.dangerSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onSelected,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: inset,
                vertical: 2,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    run.outcome.icon,
                    size: ELayout.typeSize(14),
                    color: run.outcome.statusTone.foreground,
                  ),
                  if (_caption != null) ...[
                    ELayout.hSpace.xs,
                    Text(
                      _caption!,
                      style: failed
                          ? EText.label.medium.danger
                          : EText.body.small.tertiary.copyWith(height: 1.4),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// How long it took, or what failed. Null when the mark says it all.
  String? get _caption => switch (run.outcome) {
    DeployOutcome.ongoing => run.elapsed.formattedElapsed,
    DeployOutcome.succeeded => run.elapsed.formattedElapsed,
    DeployOutcome.failed =>
      run.failure?.step.nameAsCapitalizedWords ?? run.outcome.label,
    DeployOutcome.notOnPhone => 'Away',
    DeployOutcome.unchanged => null,
    DeployOutcome.cancelled => null,
    DeployOutcome.unknown => run.outcome.label,
  };
}
