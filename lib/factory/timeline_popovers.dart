import 'package:clock/clock.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../commit/file_diff_card.dart';
import '../feedback/feedback_before_after.dart';
import '../feedback/feedback_status.dart';
import '../feedback/feedback_status_chip.dart';
import '../feedback/received_feedback.dart';
import '../projects/project_app_icon_tile.dart';
import 'factory_pipeline.dart';
import 'factory_style.dart';
import 'factory_timeline.dart';
import 'labeled_before_after.dart';

/// What a popover on the session bays chart can read and open.
class const TimelinePopoverLinks({
  required final Color Function(String app) tintOf,

  /// Null once the item is resolved.
  required final PipelineStage? Function(String feedbackId) stageOf,
  required final FeedbackBeforeAfter? Function(ReceivedFeedback item)
  beforeAfterOf,
  required final ValueChanged<ReceivedFeedback> onFeedbackSelected,
  required final ValueChanged<ReceivedFeedback> onChangesSelected,
  required final ValueChanged<FeedbackBeforeAfter> onPicturesSelected,
  required final VoidCallback onReleaseTrainSelected,
});

extension DeployStatusColor on DeployJobStatus {
  Color get markColor => switch (this) {
    DeployJobStatus.succeeded => EColors.success,
    DeployJobStatus.waiting ||
    DeployJobStatus.queued ||
    DeployJobStatus.running => EColors.warning,
    DeployJobStatus.failed || DeployJobStatus.notOnPhone => EColors.danger,
    DeployJobStatus.cancelled || DeployJobStatus.unknown => EColors.textMuted,
  };
}

extension DeployPlatformIcon on DeployPlatform {
  IconData get deviceIcon => switch (this) {
    DeployPlatform.ios => Icons.smartphone,
    DeployPlatform.macos => Icons.laptop_mac,
  };
}

/// The card a popover is drawn on; it scrolls what does not fit the window.
class const _TimelinePopoverCard({
  required final Color outline,
  required final List<Widget> children,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xFF34365A),
    elevation: 12,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: outline.withValues(alpha: 0.7)),
    ),
    child: ESelectionArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 9,
          children: children,
        ),
      ),
    ),
  );
}

/// A session's items, each as its Feedback page in small.
class const SessionPopover({
  super.key,
  required final TimelineBar session,
  required final TimelinePopoverLinks links,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final bool isOfOneItem = session.items.length == 1;
    return _TimelinePopoverCard(
      outline: session.items.isEmpty
          ? EColors.textMuted
          : links.tintOf(session.items.first.app),
      children: [
        if (session.items.isEmpty)
          Text('What this session had is not known.', style: FactoryText.note),
        if (!isOfOneItem) _timeSpent(),
        for (final (index, item) in session.items.indexed) ...[
          if (index > 0) const Divider(height: 8),
          _ItemSummary(
            item: item,
            links: links,
            timeSpent: isOfOneItem ? _timeSpent() : null,
          ),
        ],
      ],
    );
  }

  /// The stretch in the bay, the part of it spent testing shaded.
  Widget _timeSpent() {
    final Color tint = session.items.isEmpty
        ? EColors.textMuted
        : links.tintOf(session.items.first.app);
    final int testedSeconds = session.tested.inSeconds;
    final int otherSeconds = session.length.inSeconds - testedSeconds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 5,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 7,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (otherSeconds > 0)
                  Expanded(
                    flex: otherSeconds,
                    child: ColoredBox(color: tint),
                  ),
                if (testedSeconds > 0)
                  Expanded(
                    flex: testedSeconds,
                    child: ColoredBox(color: tint.withValues(alpha: 0.4)),
                  ),
              ],
            ),
          ),
        ),
        Text(
          [
            '${FactoryPipeline.dayAndClock(session.startedAt, now: clock.now())} – '
                '${session.isOngoing ? 'now' : FactoryPipeline.clock(session.until)}',
            FactoryPipeline.lengthCaption(session.length),
            testedSeconds == 0
                ? 'no test run timed'
                : '${FactoryPipeline.lengthCaption(session.tested)} of it testing',
          ].join(' · '),
          style: FactoryText.note,
        ),
        if (session.expectedBy != null)
          Text(
            'Should be resolved ~${FactoryPipeline.clock(session.expectedBy!)}',
            style: FactoryText.note,
          ),
      ],
    );
  }
}

class const _ItemSummary({
  required final TimelineItem item,
  required final TimelinePopoverLinks links,
  required final Widget? timeSpent,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ReceivedFeedback feedback = item.feedback;
    final Color tint = links.tintOf(item.app);
    final String? told = feedback.summary;
    final FeedbackBeforeAfter? beforeAfter = links.beforeAfterOf(feedback);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 9,
      children: [
        _heading(tint),
        if (told != null && told != item.title)
          Text(
            told,
            style: FactoryText.summary.copyWith(color: EColors.textPrimary),
          ),
        if (feedback.resolution != null)
          Text(
            feedback.resolution!,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: FactoryText.note,
          ),
        ?timeSpent,
        if (beforeAfter != null)
          LabeledBeforeAfter(
            beforeAfter: beforeAfter,
            afterOutline: tint,
            pictureHeight: 76,
            onSelected: () => links.onPicturesSelected(beforeAfter),
          ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: ELayout.spaceSm,
          children: [
            if (feedback.changeCounts case final changeCounts?)
              OutlinedButton.icon(
                style: _buttonStyle(EColors.textPrimary),
                onPressed: () => links.onChangesSelected(feedback),
                icon: const Icon(Icons.difference_outlined, size: 14),
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: ELayout.spaceSm,
                  children: [
                    const Text('Changes'),
                    ChangedLineCounts(
                      added: changeCounts.added,
                      removed: changeCounts.removed,
                      style: FactoryText.note,
                    ),
                  ],
                ),
              ),
            TextButton(
              onPressed: () => links.onFeedbackSelected(feedback),
              style: _buttonStyle(tint),
              child: const Text('Open in Feedback ›'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _heading(Color tint) => Row(
    spacing: ELayout.spaceSm,
    children: [
      ProjectAppIconTile(iconPngBytes: item.iconPngBytes, size: 26),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.title, style: FactoryText.cardTitle),
            Text(
              item.app.capitalize,
              style: FactoryText.note.copyWith(color: tint),
            ),
          ],
        ),
      ),
      _statusPill(),
    ],
  );

  /// Says what the Feedback tab's chip does, at this popover's size.
  Widget _statusPill() {
    final chip = FeedbackStatusChip(
      status: item.feedback.status,
      stage: links.stageOf(item.feedback.id),
      answerWait: item.feedback.answerWait,
    );
    final bool isResolved = item.feedback.status == FeedbackStatus.resolved;
    final Color tone = isResolved ? EColors.success : chip.color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        // An item the line shows on no card has no stage to be named by.
        !isResolved &&
                chip.stage == null &&
                !item.feedback.status.needsUser &&
                item.feedback.answerWait == null
            ? item.feedback.status.name.capitalize
            : chip.label,
        style: FactoryText.note.copyWith(color: tone),
      ),
    );
  }

  static ButtonStyle _buttonStyle(Color foreground) => TextButton.styleFrom(
    foregroundColor: foreground,
    textStyle: FactoryText.changeTitle,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    minimumSize: const Size(0, 30),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: VisualDensity.compact,
  );
}

/// A release train: what was aboard and where each app of it was installed.
class const TrainPopover({
  super.key,
  required final TimelineBar train,
  required final List<TimelineDeploy> deploys,
  required final TimelinePopoverLinks links,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final Set<String> appsAboard = {for (final item in train.items) item.app};
    final List<TimelineDeploy> otherApps = [
      for (final deploy in deploys)
        if (!appsAboard.contains(deploy.app)) deploy,
    ];
    return _TimelinePopoverCard(
      outline: EColors.textMuted,
      children: [
        Row(
          spacing: ELayout.spaceSm,
          children: [
            const Icon(Icons.train, size: 20),
            Expanded(
              child: Text(
                '${FactoryPipeline.dayAndClock(train.startedAt, now: clock.now())} train',
                style: FactoryText.cardTitle,
              ),
            ),
            Text(
              [
                train.isOngoing
                    ? 'running ${FactoryPipeline.lengthCaption(train.length)}'
                    : FactoryPipeline.lengthCaption(train.length),
                if (train.items.isNotEmpty) '${train.items.length} aboard',
              ].join(' · '),
              style: FactoryText.note,
            ),
          ],
        ),
        if (train.items.isEmpty)
          Text('What it carried was not recorded.', style: FactoryText.note),
        for (final item in train.items) _cargo(item),
        if (otherApps.isNotEmpty) ...[
          Text('Also installed', style: FactoryText.note),
          Wrap(
            spacing: ELayout.spaceXs,
            runSpacing: ELayout.spaceXs,
            children: [
              for (final deploy in otherApps)
                _deviceChip(deploy, label: deploy.app.capitalize),
            ],
          ),
        ],
        if (train.isOngoing)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: links.onReleaseTrainSelected,
              style: TextButton.styleFrom(textStyle: FactoryText.changeTitle),
              child: const Text('Open release train ›'),
            ),
          ),
      ],
    );
  }

  Widget _cargo(TimelineItem item) {
    final Color tint = links.tintOf(item.app);
    return Material(
      color: tint.withValues(alpha: 0.13),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => links.onFeedbackSelected(item.feedback),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            spacing: ELayout.spaceSm,
            children: [
              ProjectAppIconTile(iconPngBytes: item.iconPngBytes, size: 22),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title, style: FactoryText.changeTitle),
                    if (item.feedback.changeCounts case final changeCounts?)
                      InkWell(
                        onTap: () => links.onChangesSelected(item.feedback),
                        child: ChangedLineCounts(
                          added: changeCounts.added,
                          removed: changeCounts.removed,
                          style: FactoryText.note,
                        ),
                      ),
                  ],
                ),
              ),
              for (final deploy in deploys)
                if (deploy.app == item.app)
                  _deviceChip(deploy, label: deploy.platform.deployTargetLabel),
            ],
          ),
        ),
      ),
    );
  }

  Widget _deviceChip(TimelineDeploy deploy, {required String label}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: deploy.status.markColor.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 3,
          children: [
            Icon(
              deploy.platform.deviceIcon,
              size: 12,
              color: deploy.status.markColor,
            ),
            Text(
              label,
              style: FactoryText.note.copyWith(color: deploy.status.markColor),
            ),
          ],
        ),
      );
}

/// Installs on one device too close together to stand apart on the chart, the
/// latest first.
class const InstallsPopover({
  super.key,
  required final List<TimelineDeploy> installs,
  required final ValueChanged<TimelineDeploy> onInstallSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => _TimelinePopoverCard(
    outline: EColors.textMuted,
    children: [
      Text(
        '${installs.length} installs on '
        '${installs.first.platform.deployTargetLabel}',
        style: FactoryText.cardTitle,
      ),
      for (final install in installs)
        InkWell(
          onTap: () => onInstallSelected(install),
          child: Row(
            spacing: ELayout.spaceSm,
            children: [
              ProjectAppIconTile(iconPngBytes: install.iconPngBytes, size: 22),
              Expanded(
                child: Text(
                  install.app.capitalize,
                  style: FactoryText.changeTitle,
                ),
              ),
              Text(
                install.status.pillLabel,
                style: FactoryText.note.copyWith(
                  color: install.status.markColor,
                ),
              ),
              Text(
                FactoryPipeline.dayAndClock(
                  install.startedAt,
                  now: clock.now(),
                ),
                style: FactoryText.note,
              ),
              const Icon(
                Icons.chevron_right,
                size: 16,
                color: EColors.textMuted,
              ),
            ],
          ),
        ),
    ],
  );
}
