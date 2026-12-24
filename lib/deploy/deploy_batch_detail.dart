import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';
import '../ui/workbench_domain_appearance.dart';
import 'deploy_batch.dart';
import 'deploy_failure.dart';
import 'deploy_platform.dart';
import 'deploy_run_record.dart';

/// One batch of deploys: whether it succeeded, what failed and how to do it
/// again, then every app's result on each platform.
class const DeployBatchDetail({
  super.key,
  required final DeployBatch batch,
  required final Map<String, Uint8List> iconsByProjectId,
  required final ValueChanged<DeployRunRecord> onRunSelected,
  required final ValueChanged<DeployRunRecord> onDeployAgainRequested,

  /// Whether the run's app has been deployed to its platform again since, so
  /// doing it again from here would be stale.
  required final bool Function(DeployRunRecord run) isDeployedAgainSince,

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
        _verdict(),
        for (final failedRun in batch.failedRuns) ...[
          ELayout.vSpace.sm,
          _failureCard(failedRun),
        ],
        ELayout.vSpace.md,
        _tableHeader(),
        for (final appName in batch.appNames) _appRow(appName),
      ],
    );
  }

  Widget _verdict() {
    final EStatusTone tone = batch.outcome.statusTone;
    final double markSize = ELayout.typeSize(36);
    return Row(
      children: [
        Container(
          width: markSize,
          height: markSize,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: tone.background,
            border: Border.all(color: tone.foreground.withValues(alpha: 0.38)),
          ),
          child: Icon(
            batch.outcome.icon,
            size: markSize * 0.55,
            color: tone.foreground,
          ),
        ),
        ELayout.hSpace.md,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                batch.verdict,
                style: EText.headline.medium.copyWith(height: 1.15),
              ),
              Text(_whenCaption, style: EText.caption),
            ],
          ),
        ),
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
    return Material(
      color: EColors.dangerSoft,
      shape: RoundedRectangleBorder(
        borderRadius: ELayout.borderRadiusSm,
        side: BorderSide(color: EColors.danger.withValues(alpha: 0.5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onRunSelected(run),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              ProjectAppIconTile(
                iconPngBytes: iconsByProjectId[run.projectId],
                size: ELayout.typeSize(26),
              ),
              ELayout.hSpace.sm,
              Expanded(child: _whatFailedAndWhy(run)),
              if (!isDeployedAgainSince(run)) ...[
                ELayout.hSpace.sm,
                _deployAgainButton(run),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _whatFailedAndWhy(DeployRunRecord run) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            style: EText.body.small.copyWith(height: 1.3),
            children: [
              TextSpan(
                text: run.appName,
                style: const TextStyle(
                  fontWeight: EText.emphasisWeight,
                  color: EColors.textPrimary,
                ),
              ),
              TextSpan(text: ' ${run.platform.deployTargetLabel} '),
              TextSpan(
                // Wraps as a unit, never between "Install" and "failed".
                text: (run.failure?.step.failedLabel ?? run.outcome.label)
                    .replaceAll(' ', '\u00A0'),
                style: const TextStyle(
                  fontWeight: EText.emphasisWeight,
                  color: EColors.danger,
                ),
              ),
            ],
          ),
        ),
        if (run.failure != null)
          Text(
            run.failure!.reason,
            style: EText.caption.copyWith(height: 1.3),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        if (isDeployedAgainSince(run))
          Text(
            'Deployed again since',
            style: EText.caption.muted.copyWith(height: 1.3),
          ),
      ],
    );
  }

  Widget _deployAgainButton(DeployRunRecord run) {
    return FilledButton(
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
    final Uint8List? iconPngBytes = batch.runs
        .where((run) => run.appName == appName)
        .map((run) => iconsByProjectId[run.projectId])
        .nonNulls
        .firstOrNull;
    return _tableRow(
      app: Row(
        children: [
          ProjectAppIconTile(iconPngBytes: iconPngBytes, size: _tableIcon),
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
  }) {
    return Container(
      constraints: BoxConstraints(minHeight: _tableRowHeight),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: EColors.border)),
      ),
      child: Row(
        children: [
          Expanded(flex: 5, child: app),
          for (final platform in const [
            DeployPlatform.ios,
            DeployPlatform.macos,
          ])
            Expanded(flex: 3, child: cellFor(platform)),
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
    DeployOutcome.unchanged => null,
    DeployOutcome.cancelled => null,
  };
}
