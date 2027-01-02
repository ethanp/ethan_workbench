import 'dart:async';

import 'package:clock/clock.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../phone/mac_presence.dart';
import '../ui/workbench_domain_appearance.dart';
import 'workbench_project.dart';
import 'workbench_row_cell.dart';
import 'workbench_row_detail.dart';
import 'workbench_row_layout.dart';

/// DEPLOY: a cell per preferred platform, stacked in the same order in
/// every row: the platform, the age of its last deploy (an ongoing
/// deploy's time left in its place), and its status word at the trailing
/// edge. Changed, queued and deploying cells are tinted; a current one
/// stays plain.
class const WorkbenchRowDeployColumn({
  required final WorkbenchProject project,

  /// Supported install targets in the list's preferred order.
  required final List<DeployPlatform> platforms,
  required final DeployJob? ongoingDeploy,

  /// Time left on [ongoingDeploy] as of now; null without an estimate. Read
  /// every second while the deploy runs, so the countdown stays live.
  required final Duration? Function() ongoingDeployRemaining,
  required final List<DeployJob> waitingDeploys,
  required final ValueChanged<DeployPlatform> onDeploy,
  required final VoidCallback onOpenOngoingDeploy,
}) {
  /// The column at [details], from every platform name, age and status
  /// word a cell can show, so no cell ever truncates or resizes as its
  /// state changes.
  static WorkbenchColumnWidths measure(
    List<DeployPlatform> platforms, {
    required WorkbenchRowDetails details,
    required TextScaler textScaler,
  }) {
    final List<String> titles =
        details.shows(WorkbenchRowDetail.deployTargetNames)
        ? platforms.mapL((platform) => platform.deployTargetLabel)
        : const [];
    return WorkbenchColumnWidths(
      width: WorkbenchRowCell.widthFor(
        textScaler: textScaler,
        titles: titles,
        values: [
          if (details.shows(WorkbenchRowDetail.deployAges)) ..._everyAgeCaption,
          _failedWord,
          if (!details.shows(WorkbenchRowDetail.deployStatusWords)) ...[
            _queuedWord,
            // An ongoing deploy with no estimate shows its step instead, and
            // a cell with no age still says Changed.
            for (final DeployJobStatus jobStatus in DeployJobStatus.values)
              if (!jobStatus.isTerminal) jobStatus.pillLabel,
            if (!details.shows(WorkbenchRowDetail.deployAges))
              ?DeploySourceStatus.changed.chipLabel,
          ],
        ],
        statusWords: details.shows(WorkbenchRowDetail.deployStatusWords)
            ? _everyStatusWord
            : const [],
      ),
      titleWidth: WorkbenchRowCell.titleWidthFor(
        titles,
        textScaler: textScaler,
      ),
    );
  }

  /// The widest of each unit `relativeTimeAgo` steps through, `Never`, and
  /// an ongoing deploy's compact time left.
  static Iterable<String> get _everyAgeCaption {
    final DateTime now = clock.now();
    return [
      'Never',
      for (final Duration age in const [
        Duration.zero,
        Duration(minutes: 59),
        Duration(hours: 23),
        Duration(days: 6),
        Duration(days: 29),
        Duration(days: 364),
        Duration(days: 3650),
      ])
        now.subtract(age).relativeTimeAgo(),
      for (final Duration remaining in const [
        Duration.zero,
        Duration(seconds: 59),
        Duration(minutes: 59),
        Duration(hours: 23, minutes: 59),
      ])
        ?DeployJob.compactTimeLeftCaption(remaining),
    ];
  }

  static Iterable<String> get _everyStatusWord => [
    for (final DeploySourceStatus sourceStatus in DeploySourceStatus.values)
      ?sourceStatus.chipLabel,
    for (final DeployJobStatus jobStatus in DeployJobStatus.values)
      if (!jobStatus.isTerminal) jobStatus.pillLabel,
    _queuedWord,
    _heldWord,
    _failedWord,
  ];

  /// A deploy of this project waiting behind another, by any job status.
  static const _queuedWord = 'Queued';

  /// The last deploy to this platform failed and none has succeeded since.
  static const _failedWord = 'Failed';

  /// One that waits for other sessions to finish.
  static const _heldWord = 'Held';

  List<Widget> cells(WorkbenchRowLayout layout) => platforms.mapL(
    (platform) => cellFor(
      platform,
      details: layout.details,
      titleWidth: layout.titleWidthIn(WorkbenchColumn.deploy),
    ),
  );

  static String? _titleOf(
    DeployPlatform platform,
    WorkbenchRowDetails details,
  ) => details.shows(WorkbenchRowDetail.deployTargetNames)
      ? platform.deployTargetLabel
      : null;

  Widget cellFor(
    DeployPlatform platform, {
    required WorkbenchRowDetails details,
    double? titleWidth,
  }) {
    final DeployJob? ongoing = ongoingDeploy;
    if (ongoing != null &&
        !ongoing.status.isTerminal &&
        ongoing.platform == platform) {
      return _OngoingDeployCell(
        job: ongoing,
        details: details,
        titleWidth: titleWidth,
        remaining: ongoingDeployRemaining,
        onActivated: onOpenOngoingDeploy,
      );
    }

    final String age =
        project.lastDeployedAt[platform]?.relativeTimeAgo() ?? 'Never';
    final DeployJob? waitingDeploy = _waitingDeployTo(platform);
    final DeploySourceStatus sourceStatus = project.sourceStatusFor(platform);
    final String? waitingWord = switch (waitingDeploy?.isHeld) {
      null => null,
      true => _heldWord,
      false => _queuedWord,
    };
    // A retry that is waiting says more than the failure it is retrying.
    final bool failed =
        waitingDeploy == null && project.failedDeploys.contains(platform);
    final String? statusWord = failed
        ? _failedWord
        : waitingWord ?? sourceStatus.chipLabel;
    final EStatusTone? statusTone = failed
        ? EStatusTone.danger
        : waitingDeploy?.status.statusTone ?? sourceStatus.chipTone;
    final bool showsStatus = details.shows(
      WorkbenchRowDetail.deployStatusWords,
    );
    final String? caption = failed && !showsStatus
        ? _failedWord
        : waitingWord != null && !showsStatus
        ? waitingWord
        : details.shows(WorkbenchRowDetail.deployAges)
        ? age
        : sourceStatus == DeploySourceStatus.changed
        ? statusWord
        : null;
    return WorkbenchRowCell(
      icon: platform.icon,
      accent: platform.accent,
      title: _titleOf(platform, details),
      titleWidth: titleWidth,
      tooltip: [
        'Deploy to ${platform.deployTargetLabel}',
        age,
        ?waitingDeploy?.hold?.caption ?? statusWord,
      ].join(' · '),
      value: caption == null ? null : TextSpan(text: caption),
      statusWord: showsStatus ? statusWord : null,
      statusTone: statusTone,
      tint:
          failed ||
              waitingDeploy != null ||
              sourceStatus == DeploySourceStatus.changed
          ? statusTone
          : null,
      onActivated: () => onDeploy(platform),
      needsMac: true,
    );
  }

  DeployJob? _waitingDeployTo(DeployPlatform platform) {
    for (final DeployJob job in waitingDeploys) {
      if (job.projectId == project.projectId && job.platform == platform) {
        return job;
      }
    }
    return null;
  }
}

/// The cell of the platform a deploy is running on: its time left, counted
/// down every second while there is an estimate.
class const _OngoingDeployCell({
  required final DeployJob job,
  required final WorkbenchRowDetails details,
  required final double? titleWidth,
  required final Duration? Function() remaining,
  required final VoidCallback onActivated,
}) extends StatefulWidget {
  @override
  State<_OngoingDeployCell> createState() => _OngoingDeployCellState();
}

class _OngoingDeployCellState() extends State<_OngoingDeployCell> {
  late final Timer _timeLeftTicker;

  @override
  void initState() {
    super.initState();
    _timeLeftTicker = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _timeLeftTicker.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final DeployJob job = widget.job;
    if (MacPresence.isAway(context)) return _asLastKnown(job);
    final Duration? remaining = widget.remaining();
    final String? timeLeft = DeployJob.compactTimeLeftCaption(remaining);
    final bool showsStatus = widget.details.shows(
      WorkbenchRowDetail.deployStatusWords,
    );
    final String? estimate = widget.details.shows(WorkbenchRowDetail.deployAges)
        ? timeLeft
        : null;
    final String? caption =
        estimate ?? (showsStatus ? null : job.status.pillLabel);
    return WorkbenchRowCell(
      icon: job.platform.icon,
      accent: job.platform.accent,
      title: WorkbenchRowDeployColumn._titleOf(job.platform, widget.details),
      titleWidth: widget.titleWidth,
      tooltip: [
        'Deploy to ${job.platform.deployTargetLabel}',
        job.status.pillLabel,
        ?job.timeLeftCaption(remaining),
      ].join(' · '),
      value: caption == null ? null : TextSpan(text: caption),
      statusWord: showsStatus ? job.status.pillLabel : null,
      statusTone: job.status.statusTone,
      tint: job.status.statusTone,
      onActivated: widget.onActivated,
    );
  }

  /// With the Mac away nobody knows whether it still runs. Opens its log as far
  /// as it was recorded.
  Widget _asLastKnown(DeployJob job) => WorkbenchRowCell(
    icon: job.platform.icon,
    accent: job.platform.accent,
    title: WorkbenchRowDeployColumn._titleOf(job.platform, widget.details),
    titleWidth: widget.titleWidth,
    tooltip:
        'Was deploying to ${job.platform.deployTargetLabel} when the Mac was '
        'last heard from',
    value: TextSpan(
      text: widget.details.shows(WorkbenchRowDetail.deployStatusWords)
          ? 'Was deploying'
          : 'Was running',
    ),
    onActivated: widget.onActivated,
  );
}
