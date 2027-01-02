import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'block_feedback_button.dart';
import 'design_first_steps.dart';
import 'feedback_status.dart';
import 'feedback_status_appearance.dart';
import 'inbox_style.dart';
import 'joint_work.dart';
import 'received_feedback.dart';
import 'resume_session_button.dart';
import 'session_progress.dart';
import 'session_progress_sections.dart';
import 'shipping_progress.dart';
import 'shipping_steps.dart';
import 'stop_session_button.dart';
import 'update_turn.dart';
import 'design_first_step.dart';

/// What is being waited for on feedback: what its session is doing now, with a
/// way to stop it or to resume it, then what it plans and what it has
/// used. Design-first feedback keeps its steps, and what was seen at each, after
/// it is resolved.
class const FeedbackProgressPanel({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,

  /// The item blocking this one, when one does.
  final ReceivedFeedback? blocker,

  /// The items [feedback] was recorded to wait for that the app has, by id.
  final Map<String, ReceivedFeedback> recordedBlockers = const {},

  /// The unresolved items this one could be blocked on.
  final List<ReceivedFeedback> blockCandidates = const [],

  /// The other item of the session that has this one, when they share it.
  final ReceivedFeedback? sessionmate,
  required final ValueChanged<String> onFeedbackSelected,

  /// Set when [feedback] leads work of several items, whose plan this is.
  final JointWork? jointWork,

  /// What the Mac says of its release train and deploys, for a change the
  /// factory has; without it no times are given.
  final ShippingReading? shippingReading,
  final VoidCallback? onReleaseTrainSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final FeedbackOutbox? outbox = SendFeedbackAnywhere.outboxOf(context);
    final FeedbackProgress? progress = feedback.hasSessionSoFar
        ? feedback.progress
        : null;
    // The steps and what they open take the whole width: five designs sit in
    // one row beside the list.
    if (feedback.designFirstStep != null) {
      return DesignFirstSteps(
        feedback: feedback,
        service: service,
        status:
            feedback.status == FeedbackStatus.resolved || feedback.isWithFactory
            ? null
            : _panel(_whereItStands(outbox)),
        sessionSoFar: progress == null
            ? null
            : _panel([_sessionSoFar(progress)]),
      );
    }
    return _panel([
      ..._whereItStands(outbox),
      if (progress != null) ...[
        if (!feedback.isWithFactory)
          const Divider(height: ELayout.spaceXl, color: EColors.border),
        _sessionSoFar(progress),
      ],
    ], heading: 'Progress');
  }

  /// What a session does or did, under the factory's steps when it sent the
  /// change back. One the factory still has is told by `HowItWentPanel`.
  List<Widget> _whereItStands(FeedbackOutbox? outbox) {
    if (feedback.isWithFactory) return const [];
    return [
      if (ShippingProgress.of(feedback, shippingReading)
          case final shipping?) ...[
        ShippingSteps(
          shipping: shipping,
          onReleaseTrainSelected: onReleaseTrainSelected,
        ),
        ELayout.vSpace.md,
      ],
      _statusBand(outbox),
    ];
  }

  Widget _panel(List<Widget> children, {String? heading}) => InboxPanel(
    heading: heading,
    padding: const EdgeInsets.all(ELayout.spaceMd),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  Widget _sessionSoFar(FeedbackProgress progress) => SessionSections(
    key: ValueKey(('sections', feedback.id)),
    progress: progress,
    isStopped: feedback.status == FeedbackStatus.stopped,
    jointWork: jointWork,
  );

  Widget _statusBand(FeedbackOutbox? outbox) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: feedback.block != null
        ? _blocked(feedback.block!)
        : [
            Row(
              children: [
                Expanded(
                  child: feedback.isUnreadBySession
                      ? _givenToSessionAtWork()
                      : _currentAction(),
                ),
                if (feedback.status == FeedbackStatus.stopped &&
                    outbox != null) ...[
                  ELayout.hSpace.sm,
                  ResumeSessionButton(
                    key: ValueKey(('resume', feedback.id)),
                    feedback: feedback,
                    outbox: outbox,
                  ),
                ],
                if (feedback.canStop || feedback.stopRequestedAt != null) ...[
                  ELayout.hSpace.sm,
                  StopSessionButton(feedback: feedback, service: service),
                ],
              ],
            ),
            if (_canBlock) ...[
              ELayout.vSpace.xs,
              Align(alignment: Alignment.centerRight, child: _blockButton()),
            ],
          ],
  );

  /// Only what no session is on: one at work would go on, unaware.
  bool get _canBlock =>
      // An answered item waits with its session, which can be stopped.
      (!feedback.canStop &&
              const [
                FeedbackStatus.waiting,
                FeedbackStatus.stopped,
              ].contains(feedback.status) ||
          (feedback.block?.recorded.isNotEmpty ?? false)) &&
      feedback.joint == null &&
      jointWork == null &&
      blockCandidates.isNotEmpty;

  Widget _blockButton() => BlockFeedbackButton(
    key: ValueKey(('block', feedback.id)),
    feedback: feedback,
    candidates: blockCandidates,
    service: service,
  );

  Widget _currentAction() {
    final FeedbackProgress? progress = feedback.progress;
    final bool isStopped = feedback.status == FeedbackStatus.stopped;
    final DateTime? stoppedByUserAt = feedback.stoppedByUserAt;
    final DateTime? takenBackAt = feedback.takenBackAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          stoppedByUserAt != null
              ? 'You stopped it'
              : takenBackAt != null
              ? 'You took it back'
              : feedback.answerWait?.caption ??
                    progress?.step ??
                    _whatItWaitsFor,
          style: isStopped
              ? InboxText.rowTitle.copyWith(color: EColors.warning)
              : InboxText.rowTitle,
        ),
        if (stoppedByUserAt != null)
          Text(
            '${stoppedByUserAt.relativeTimeAgo().capitalize}. '
            'Its work is kept.',
            style: InboxText.meta,
          )
        else if (takenBackAt != null)
          Text(
            '${takenBackAt.relativeTimeAgo().capitalize}. '
            'No session has it until you start one.',
            style: InboxText.meta,
          )
        else if (progress != null)
          Text(
            isStopped
                ? '${progress.updatedAt.relativeTimeAgo().capitalize}.'
                : 'Updated ${progress.updatedAt.relativeTimeAgo()}',
            style: InboxText.meta,
          )
        else if (_turnToShow case final turn?)
          Text(turn.reason, style: InboxText.detail),
        if (feedback.stopRequestedAt != null) _stopIsOnItsWay(),
        if (feedback.sharedSession != null) ...[
          ELayout.vSpace.sm,
          Text('Same session as', style: InboxText.meta),
          _feedbackLink(feedback.sharedSession!.feedbackId, sessionmate),
          if (feedback.sharedSession!.reason case final reason?)
            Text(reason, style: InboxText.meta),
        ],
      ],
    );
  }

  /// Until the session reads this one, the item it is on says more than the
  /// step the service reports.
  Widget _givenToSessionAtWork() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Given to the session on', style: InboxText.rowTitle),
      _feedbackLink(feedback.sharedSession!.feedbackId, sessionmate),
      if (feedback.sharedSession!.reason case final reason?)
        Text(reason, style: InboxText.detail),
      Text(
        'It reads this one next. '
        'Given ${feedback.progress!.updatedAt.relativeTimeAgo()}.',
        style: InboxText.meta,
      ),
    ],
  );

  Widget _stopIsOnItsWay() => Text(
    'Your Mac stops it as soon as it is reached.',
    style: InboxText.meta,
  );

  List<Widget> _blocked(FeedbackBlock block) {
    if (block.recorded.isNotEmpty) return _blockedOnRecorded(block);
    return [
      _blockedHeading(
        block.isAwaitingReview ? 'Blocked on your review of' : 'Blocked on',
      ),
      _feedbackLink(block.blockerId, blocker),
      Text(
        [
          block.isAwaitingReview
              ? 'This one starts by itself once that has shipped.'
              : 'That one works in the shared code, so this one starts by '
                    'itself when it is done or waits for you.',
          if (block.aheadCount > 0) '${block.aheadCount} more will go first.',
        ].join(' '),
        style: InboxText.meta,
      ),
    ];
  }

  Widget _blockedHeading(String heading) =>
      Text(heading, style: InboxText.rowTitle.copyWith(color: EColors.warning));

  List<Widget> _blockedOnRecorded(FeedbackBlock block) {
    final int openCount = block.openRecordedIds.length;
    return [
      _blockedHeading(
        openCount == block.recorded.length
            ? openCount == 1
                  ? 'Blocked on'
                  : 'Blocked on $openCount items'
            : 'Blocked on $openCount of ${block.recorded.length} items',
      ),
      for (final recorded in block.recorded)
        _recordedBlocker(recorded, canRemove: openCount > 1),
      ELayout.vSpace.xs,
      Text(
        openCount > 1
            ? 'This one starts by itself once all of them are resolved.'
            : 'This one starts by itself once that is resolved.',
        style: InboxText.meta,
      ),
      ELayout.vSpace.sm,
      Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: ELayout.spaceSm,
        children: [
          if (_canBlock) _blockButton(),
          UnblockFeedbackButton(
            key: ValueKey(('unblock', feedback.id)),
            feedback: feedback,
            service: service,
            label: openCount > 1 ? 'Unblock all' : 'Unblock',
          ),
        ],
      ),
    ];
  }

  Widget _recordedBlocker(
    RecordedBlocker recorded, {
    required bool canRemove,
  }) => Padding(
    padding: const EdgeInsets.only(top: ELayout.spaceSm),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _feedbackLink(
                recorded.feedbackId,
                recordedBlockers[recorded.feedbackId],
                isSettled: !recorded.isOpen,
              ),
              Text(
                recorded.isOpen ? recorded.reason : 'Resolved',
                style: recorded.isOpen ? InboxText.detail : InboxText.meta,
              ),
            ],
          ),
        ),
        if (recorded.isOpen && canRemove)
          UnblockFeedbackButton(
            key: ValueKey(('unblock', feedback.id, recorded.feedbackId)),
            feedback: feedback,
            service: service,
            blockerId: recorded.feedbackId,
          ),
      ],
    ),
  );

  /// [linked] is null when the app has not got that item.
  Widget _feedbackLink(
    String feedbackId,
    ReceivedFeedback? linked, {
    bool isSettled = false,
  }) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton(
      onPressed: () => onFeedbackSelected(feedbackId),
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        alignment: Alignment.centerLeft,
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(
        linked?.headline ?? 'Other feedback',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: InboxText.detail.copyWith(
          color: isSettled ? EColors.textMuted : EColors.accentGlow,
          decoration: TextDecoration.underline,
          decorationColor: isSettled ? EColors.textMuted : EColors.accentGlow,
        ),
      ),
    ),
  );

  /// The turn of an update that nothing else is to be said of.
  UpdateTurn? get _turnToShow =>
      feedback.status == FeedbackStatus.waiting &&
          feedback.answerWait == null &&
          feedback.stoppedForFeedbackId == null
      ? feedback.updateTurn
      : null;

  String get _whatItWaitsFor => switch (feedback.status) {
    FeedbackStatus.review =>
      feedback.designFirstStep == DesignFirstStep.pick
          ? 'Pick a design under Needs you.'
          : 'Review what was built under Needs you.',
    FeedbackStatus.working ||
    FeedbackStatus.shipping => 'A session has it, and has not reported a step.',
    FeedbackStatus.stopped => 'No session could begin on it.',
    _ when feedback.stoppedForFeedbackId != null =>
      'Stopped for an urgent item. Its session goes on when a slot frees.',
    _ =>
      _turnToShow?.caption ?? 'Waiting for your Mac to start a Claude session.',
  };
}
