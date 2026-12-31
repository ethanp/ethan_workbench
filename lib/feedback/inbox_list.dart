import 'dart:math';
import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';
import 'changed_lines_button.dart';
import 'feedback_before_after.dart';
import 'feedback_changes.dart';
import 'feedback_status.dart';
import 'feedback_status_appearance.dart';
import '../factory/factory_pipeline.dart';
import 'feedback_deploy_evidence.dart';
import 'feedback_status_chip.dart';
import 'inbox_style.dart';
import 'open_question.dart';
import 'received_feedback.dart';

/// One thing in the inbox: a session's question or a piece of feedback.
class const InboxEntry({
  required final String id,
  required final String title,
  required final String summary,
  required final DateTime moment,
  required final Uint8List? appIcon,

  /// Set only where the section heading does not already say how it stands.
  final String? stateLabel,

  /// Where the feedback stands; null on a question and once resolved.
  final FeedbackStatusChip? chip,

  /// What its session is doing now.
  final String? currentStep,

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
        : prompt?.textWithoutPictures ?? '';
    return InboxEntry(
      id: question.id,
      title: about?.app ?? question.sessionTitle,
      summary: pictureCount == 0
          ? asked
          : '$asked · $pictureCount ${pictureCount == 1 ? 'picture' : 'pictures'}',
      moment: question.askedAt,
      appIcon: appIcon,
      // One step or none is the usual case, and explains no one's place.
      stateLabel: question.stepsHeldUp > 1
          ? '${question.stepsHeldUp} steps held up'
          : null,
    );
  }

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
  }) => InboxEntry(
    id: feedback.id,
    title: feedback.app,
    summary: feedback.headline,
    moment: feedback.resolvedAt ?? feedback.sentAt,
    appIcon: appIcon,
    chip: feedback.status == FeedbackStatus.resolved
        ? null
        : FeedbackStatusChip(status: feedback.status, stage: stage),
    currentStep:
        feedback.joint != null && feedback.status != FeedbackStatus.resolved
        ? 'Joined at ${DateFormat.jm().format(feedback.joint!.at.toLocal())}'
        : feedback.block != null
        ? 'Blocked on${feedback.block!.isAwaitingReview ? ' your review of' : ''}: '
              '${blocker?.headline ?? 'other feedback'}'
        : feedback.stoppedByUserAt != null
        ? 'You stopped it'
        : feedback.takenBackAt != null
        ? 'You took it back'
        : feedback.status.isAtWork && deployEvidence.isNotEmpty
        ? deployEvidence
              .map(
                (item) =>
                    '${item.stage.label} on ${item.platform.deployTargetLabel}',
              )
              .toSet()
              .join(' · ')
        // The last step of a session that is gone is no longer happening.
        : stage?.isWithFactory ?? false
        ? null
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
        '${said.isFromUser ? 'You' : 'Claude'}: '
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
    stateLabel: stateLabel,
    chip: chip,
    currentStep: currentStep,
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
  Widget build(BuildContext context) {
    return InboxPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final section in sections.where(
            (section) => section.entries.isNotEmpty,
          )) ...[
            _sectionHeader(section),
            for (final entry in section.entries)
              entry.joined.isEmpty ? _row(entry) : _jointWork(entry),
          ],
        ],
      ),
    );
  }

  Widget _sectionHeader(InboxSection section) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: ELayout.spaceMd,
      vertical: 6,
    ),
    decoration: const BoxDecoration(
      color: EColors.surface,
      border: Border(bottom: BorderSide(color: EColors.border)),
    ),
    child: Text(section.title.toUpperCase(), style: InboxText.sectionLabel),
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
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: ELayout.spaceMd,
            vertical: ELayout.spaceSm,
          ),
          decoration: isInJointWork
              ? null
              : const BoxDecoration(
                  border: Border(bottom: BorderSide(color: EColors.border)),
                ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ProjectAppIconTile(
                iconPngBytes: entry.appIcon,
                size: ELayout.typeSize(24),
              ),
              ELayout.hSpace.sm,
              Expanded(
                child: _titleAndSummary(entry, isInJointWork: isInJointWork),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _titleAndSummary(InboxEntry entry, {required bool isInJointWork}) {
    // Its header says how a joint work stands.
    final FeedbackStatusChip? chip = isInJointWork ? null : entry.chip;
    final String? currentStep = entry.currentStep;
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
        Row(
          children: [
            Expanded(
              child: Row(
                spacing: ELayout.spaceSm,
                children: [
                  Flexible(
                    child: Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: InboxText.rowTitle,
                    ),
                  ),
                  if (entry.beforeAfter case final beforeAfter?)
                    FeedbackBeforeAfterThumbnails(
                      beforeAfter: beforeAfter,
                      onSelected: () => onBeforeAfterSelected(entry.id),
                    ),
                  // With a step to tell of, it goes beside that instead.
                  if (currentStep == null) ?changes,
                ],
              ),
            ),
            if (chip != null) ...[ELayout.hSpace.sm, chip],
            if (entry.stateLabel case final stateLabel?) ...[
              ELayout.hSpace.sm,
              Text(
                stateLabel,
                style: InboxText.meta.copyWith(
                  color: EColors.textMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            ELayout.hSpace.sm,
            Text(entry.moment.relativeTimeAgo(), style: InboxText.meta),
          ],
        ),
        Text(
          entry.summary,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: InboxText.detail,
        ),
        if (currentStep != null)
          Row(
            spacing: ELayout.spaceSm,
            children: [
              Flexible(
                child: Text(
                  currentStep,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: InboxText.meta.copyWith(color: EColors.accentGlow),
                ),
              ),
              ?changes,
            ],
          ),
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
