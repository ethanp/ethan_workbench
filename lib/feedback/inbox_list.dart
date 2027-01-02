import 'dart:math';
import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../session_bays/answer_wait.dart';
import '../hand_over/held_checkout.dart';
import '../projects/project_app_icon_tile.dart';
import 'changed_lines_button.dart';
import 'feedback_before_after.dart';
import 'feedback_changes.dart';
import 'feedback_status.dart';
import 'feedback_status_appearance.dart';
import '../factory/factory_pipeline.dart';
import '../factory/factory_style.dart';
import 'feedback_deploy_evidence.dart';
import 'feedback_status_chip.dart';
import 'inbox_style.dart';
import 'open_question.dart';
import 'received_feedback.dart';
import 'shipping_progress.dart';
import 'shipping_steps.dart';
import 'urgent_feedback_button.dart';

/// One thing in the inbox: a session's question, a checkout that holds the
/// release train or a piece of feedback.
class const InboxEntry({
  required final String id,
  required final String title,
  required final String summary,
  required final DateTime moment,
  required final Uint8List? appIcon,

  /// Why only the user can move the feedback on. Anywhere else the section it is
  /// listed in says where it stands, and this is null.
  final FeedbackStatusChip? chip,
  final bool isResolved = false,

  /// Of the stage of the section it is listed in; null outside a stage section.
  final Color? stageColor,

  /// A session waits on the user's answer to it.
  final bool isAwaitingAnswer = false,

  /// A checkout whose uncommitted files the release train waits on.
  final bool isHoldingTrain = false,
  final bool isUrgent = false,

  /// What its session is doing now.
  final String? currentStep,

  /// Where it is once its session has handed it to the factory, which then
  /// stands in place of [currentStep].
  final ShippingProgress? shipping,

  /// The last thing said about it since it was sent, and by whom.
  final String? lastSaid,
  final FeedbackChangeCounts? changeCounts,
  final FeedbackBeforeAfter? beforeAfter,

  /// The entries of the items worked as one under this one.
  final List<InboxEntry> joined = const [],
}) {
  static const _summaryLength = 400;

  factory ofQuestion(
    OpenQuestion question, {
    required ReceivedFeedback? about,
    required Uint8List? appIcon,
  }) {
    final QuestionPrompt? prompt = question.prompts.firstOrNull;
    // Placing an item is decided by its words; its pictures are not the point.
    final int pictureCount = prompt?.asksWhereToRoute ?? false
        ? 0
        : question.pictures.length +
              ((about?.hasScreenshot ?? false) ? 1 : 0) +
              (about?.pictures.length ?? 0);
    final String? requestToAllow = prompt?.requestToAllow;
    // Only its start fits the row, and a request can be of any length.
    final String asked = requestToAllow != null
        ? '${prompt!.header} · ${requestToAllow.substring(0, min(_summaryLength, requestToAllow.length))}'
        : prompt?.askedSentence ?? '';
    return InboxEntry(
      id: question.id,
      title: about?.app ?? question.sessionTitle,
      summary: pictureCount == 0
          ? asked
          : '$asked · $pictureCount ${pictureCount == 1 ? 'picture' : 'pictures'}',
      moment: question.askedAt,
      appIcon: appIcon,
      // One step or none is the usual case, and explains no one's place.
      currentStep: question.stepsHeldUp > 1
          ? '${question.stepsHeldUp} steps held up'
          : null,
      isAwaitingAnswer: true,
    );
  }

  factory ofHeldCheckout(
    HeldCheckout checkout, {
    required Uint8List? appIcon,
  }) => InboxEntry(
    id: checkout.entryId,
    title: checkout.repoName,
    summary:
        '${checkout.title}: '
        '${checkout.files.map((file) => file.file.split('/').last).join(', ')}',
    moment: checkout.waitingSince,
    appIcon: appIcon,
    isHoldingTrain: true,
    currentStep: checkout.isBeingWritten
        ? 'Still being written · ${checkout.writersCaption}'
        : checkout.writersCaption,
  );

  factory ofFeedback(
    ReceivedFeedback feedback, {
    required PipelineStage? stage,
    required Uint8List? appIcon,

    /// The item blocking this one, when one does.
    ReceivedFeedback? blocker,

    /// The other item of the session that has this one, when they share it.
    ReceivedFeedback? sessionmate,
    Iterable<FeedbackDeployEvidence> deployEvidence = const [],
    FeedbackBeforeAfter? beforeAfter,
    ShippingProgress? shipping,
  }) => InboxEntry(
    id: feedback.id,
    title: feedback.app,
    summary: feedback.headline,
    moment: feedback.resolvedAt ?? feedback.sentAt,
    appIcon: appIcon,
    isUrgent: feedback.isUrgent,
    isResolved: feedback.status == FeedbackStatus.resolved,
    chip: feedback.waitsOnUser || feedback.answerWait != null
        ? FeedbackStatusChip(
            status: feedback.status,
            stage: stage,
            isFactoryStuck: feedback.stuckShipment != null,
            answerWait: feedback.answerWait,
          )
        : null,
    stageColor:
        feedback.waitsOnUser || feedback.status == FeedbackStatus.blocked
        ? null
        : stage?.color,
    // Why it is stuck takes the place of where it is.
    shipping: feedback.stuckShipment == null ? shipping : null,
    currentStep: feedback.stuckShipment != null
        ? feedback.stuckShipment!.reason.split('\n').first
        : shipping != null
        ? null
        : feedback.joint != null && feedback.status != FeedbackStatus.resolved
        ? 'Joined at ${DateFormat.jm().format(feedback.joint!.at.toLocal())}'
        : feedback.block != null
        ? 'Blocked on${feedback.block!.isAwaitingReview ? ' your review of' : ''}'
              '${feedback.block!.openRecordedIds.length > 1 ? ' ${feedback.block!.openRecordedIds.length} items' : ''}: '
              '${blocker?.headline ?? 'other feedback'}'
        : feedback.stoppedByUserAt != null
        ? 'You stopped it'
        : feedback.takenBackAt != null
        ? 'You took it back'
        : feedback.answerWait == AnswerWait.bay
        ? feedback.answerWait!.caption
        : feedback.stoppedForFeedbackId != null
        ? 'Stopped for an urgent item · goes on first'
        : feedback.status.isAtWork && deployEvidence.isNotEmpty
        ? deployEvidence
              .map(
                (item) =>
                    '${item.stage.label} on ${item.platform.deployTargetLabel}',
              )
              .toSet()
              .join(' · ')
        : feedback.isUnreadBySession
        ? 'Given to the session on: '
              '${sessionmate?.headline ?? 'other feedback'}'
        : feedback.progress == null
        ? null
        : [
            ?feedback.designFirstStep?.nameAsCapitalizedWords,
            // A stopped session's plan step is no longer what is happening.
            feedback.status == FeedbackStatus.stopped
                ? feedback.progress!.step
                : feedback.progress!.currentPlanStep?.title ??
                      feedback.progress!.step,
          ].join(' · '),
    lastSaid: switch (feedback.conversation.lastOrNull) {
      null => null,
      final said =>
        '${said.author.label}: '
            '${said.text.split('\n').first.replaceAll('**', '')}',
    },
    changeCounts: feedback.changeCounts,
    beforeAfter: beforeAfter,
  );

  /// This entry as the head of the [entries] worked as one with it.
  InboxEntry withJoined(List<InboxEntry> entries) => InboxEntry(
    id: id,
    title: title,
    summary: summary,
    moment: moment,
    appIcon: appIcon,
    isUrgent: isUrgent,
    chip: chip,
    isResolved: isResolved,
    stageColor: stageColor,
    isAwaitingAnswer: isAwaitingAnswer,
    isHoldingTrain: isHoldingTrain,
    currentStep: currentStep,
    shipping: shipping,
    lastSaid: lastSaid,
    changeCounts: changeCounts,
    beforeAfter: beforeAfter,
    joined: entries,
  );
}

/// The entries of one section of the inbox.
class const InboxSection({
  required final String title,
  required final List<InboxEntry> entries,

  /// Set on the section of a Factory stage, whose heading it marks out.
  final Color? headingColor,
});

/// Everything, in the order it is worth acting on.
class const InboxList({
  super.key,
  required final List<InboxSection> sections,
  required final ValueChanged<String> onEntrySelected,

  /// Given the id of the entry whose diff or pictures were selected.
  required final ValueChanged<String> onChangesSelected,
  required final ValueChanged<String> onBeforeAfterSelected,

  /// The one shown beside the list, which is highlighted. Null where selecting
  /// opens a page.
  final String? selectedId,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: ELayout.spaceMd,
    children: [
      for (final section in sections)
        if (section.entries.isNotEmpty)
          InboxPanel(
            heading: section.title,
            headingColor: section.headingColor,
            child: InboxRows(
              rows: [
                for (final entry in section.entries)
                  entry.joined.isEmpty ? _row(entry) : _jointWork(entry),
              ],
            ),
          ),
    ],
  );

  /// The items of one work, bracketed, with how it stands said once.
  Widget _jointWork(InboxEntry lead) {
    final bool isSelected = [
      lead,
      ...lead.joined,
    ].any((entry) => entry.id == selectedId);
    return Container(
      margin: const EdgeInsets.all(ELayout.spaceXs),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        border: Border.all(
          color: EColors.accentGlow.withValues(alpha: isSelected ? 1 : 0.5),
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Material(
        color: isSelected ? EColors.accentSoft : Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _jointWorkHeader(lead),
            _row(lead, isInJointWork: true),
            for (final entry in lead.joined) _row(entry, isInJointWork: true),
          ],
        ),
      ),
    );
  }

  Widget _jointWorkHeader(InboxEntry lead) => Padding(
    padding: const EdgeInsets.fromLTRB(
      ELayout.spaceMd,
      ELayout.spaceSm,
      ELayout.spaceMd,
      0,
    ),
    child: Row(
      children: [
        Icon(
          Icons.link_rounded,
          size: ELayout.typeSize(16),
          color: EColors.accentGlow,
        ),
        ELayout.hSpace.xs,
        Expanded(
          child: Text(
            'One piece of work · ${lead.joined.length + 1} items',
            style: InboxText.meta.copyWith(color: EColors.accentGlow),
          ),
        ),
        ?lead.chip,
      ],
    ),
  );

  Widget _row(InboxEntry entry, {bool isInJointWork = false}) {
    return Material(
      color: !isInJointWork && entry.id == selectedId
          ? EColors.accentSoft
          : Colors.transparent,
      child: InkWell(
        onTap: () => onEntrySelected(entry.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ELayout.spaceMd,
            vertical: ELayout.spaceSm,
          ),
          child: Row(
            children: [
              ProjectAppIconTile(
                iconPngBytes: entry.appIcon,
                size: ELayout.typeSize(24),
              ),
              ELayout.hSpace.sm,
              Expanded(
                child: _headlineAndStanding(
                  entry,
                  isInJointWork: isInJointWork,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Why it waits on the user, or a check once it is resolved. Null where its
  /// section says how it stands.
  Widget? _stateMark(InboxEntry entry) {
    if (entry.isAwaitingAnswer) {
      return const InboxStatusChip(
        label: 'Your answer',
        color: EColors.warning,
        isFilled: true,
      );
    }
    // Its headline says what it is, and the file names need the width.
    if (entry.isHoldingTrain) return const SizedBox.shrink();
    if (!entry.isResolved) return entry.chip;
    return Icon(
      Icons.check,
      size: ELayout.typeSize(16),
      color: EColors.textMuted,
    );
  }

  /// The chip sits beside the headline alone, which leaves the lines under it
  /// the whole width.
  Widget _headlineAndStanding(InboxEntry entry, {required bool isInJointWork}) {
    final String? currentStep = entry.currentStep;
    final Widget? stateMark = _stateMark(entry);
    final String when = entry.isAwaitingAnswer
        ? 'asked ${entry.moment.relativeTimeAgo()}'
        : entry.moment.relativeTimeAgo();
    final Widget? changes = switch (entry.changeCounts) {
      null => null,
      final changeCounts => ChangedLinesButton(
        changeCounts: changeCounts,
        onSelected: () => onChangesSelected(entry.id),
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) => Row(
            spacing: ELayout.spaceSm,
            children: [
              Expanded(
                child: Text(
                  entry.summary,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: InboxText.rowTitle,
                ),
              ),
              // Its header says how a joint work stands.
              if (!isInJointWork && stateMark != null)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.4,
                  ),
                  child: stateMark,
                ),
            ],
          ),
        ),
        Row(
          spacing: ELayout.spaceSm,
          children: [
            Flexible(
              child: Text.rich(
                TextSpan(
                  children: [
                    if (entry.isUrgent)
                      TextSpan(
                        text: 'Urgent · ',
                        style: InboxText.meta.copyWith(
                          color: UrgentFeedbackButton.color,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    TextSpan(text: '${entry.title} · $when'),
                  ],
                ),
                style: InboxText.meta,
              ),
            ),
            if (entry.beforeAfter case final beforeAfter?)
              FeedbackBeforeAfterThumbnails(
                beforeAfter: beforeAfter,
                onSelected: () => onBeforeAfterSelected(entry.id),
              ),
            // With a step to tell of, it goes beside that instead.
            if (currentStep == null && entry.shipping == null) ?changes,
          ],
        ),
        if (currentStep != null)
          Row(
            spacing: ELayout.spaceSm,
            children: [
              Flexible(
                child: Text(
                  currentStep,
                  // It can name another item, which is the point of the line.
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: InboxText.meta.copyWith(
                    color: entry.stageColor ?? EColors.accentGlow,
                  ),
                ),
              ),
              ?changes,
            ],
          ),
        if (entry.shipping case final shipping?)
          ShippingLine(shipping: shipping, trailing: changes),
        if (entry.lastSaid != null)
          Text(
            entry.lastSaid!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: InboxText.meta,
          ),
      ],
    );
  }
}
