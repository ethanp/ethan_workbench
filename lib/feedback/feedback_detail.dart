import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../factory/factory_pipeline.dart';

import '../projects/source_repos.dart';
import '../projects/workbench_project.dart';
import 'annotated_picture.dart';
import 'feedback_before_after.dart';
import 'feedback_conversation_panel.dart';
import 'feedback_deploy_evidence.dart';
import 'feedback_progress_panel.dart';
import 'feedback_result_panel.dart';
import 'feedback_session_record.dart';
import 'feedback_status.dart';
import 'feedback_status_chip.dart';
import 'folded_text.dart';
import 'inbox_style.dart';
import 'joint_work.dart';
import 'joint_work_panel.dart';
import 'open_session_button.dart';
import 'question_picture.dart';
import 'received_feedback.dart';
import 'screenshot_thumbnail.dart';
import 'shipping_progress.dart';
import 'urgent_feedback_button.dart';

/// One piece of feedback in full, with its screenshot and what became of it.
class const FeedbackDetail({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,
  required final SourceRepos sourceRepos,
  required final Future<List<WorkbenchProject>> Function() listProjects,
  required final Uint8List? appIcon,

  /// The Factory stage the work is in; null once resolved.
  required final PipelineStage? stage,

  /// The item blocking this one, when one does.
  final ReceivedFeedback? blocker,
  final Map<String, ReceivedFeedback> recordedBlockers = const {},
  final List<ReceivedFeedback> blockCandidates = const [],

  /// The other item of the session that has this one, when they share it.
  final ReceivedFeedback? sessionmate,

  /// Set when [feedback] is worked as one with others: the page is then of
  /// that work, with [feedback]'s own message and conversation below it.
  final JointWork? jointWork,
  required final ValueChanged<String> onFeedbackSelected,
  final Iterable<FeedbackDeployEvidence> deployEvidence = const [],
  final ValueChanged<String>? onDeploySelected,
  final FeedbackBeforeAfter? beforeAfter,

  /// What the Mac says of its release train and deploys; null while nothing
  /// needs it or the Mac does not answer.
  final ShippingReading? shippingReading,
  final VoidCallback? onReleaseTrainSelected,
}) extends StatelessWidget {
  /// The one whose session does the work, and so whose progress is shown.
  ReceivedFeedback get _worked => jointWork?.lead ?? feedback;

  /// Null until its session has said what the Claude apps know it by.
  Uri? get _sessionLink => defaultTargetPlatform == TargetPlatform.iOS
      ? _worked.claudeAppSession?.iosAppLink
      : _worked.claudeAppSession?.macAppLink;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InboxDetailHeading(
          appIcon: appIcon,
          title: jointWork == null ? feedback.app : 'One piece of work',
          subtitle: jointWork == null
              ? feedback.platformName
              : '${jointWork!.items.length} items',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: ELayout.spaceSm,
            children: [
              if (_sessionLink case final sessionLink?)
                OpenSessionButton(sessionLink: sessionLink),
              FeedbackStatusChip(
                status: _worked.status,
                stage: stage,
                isFactoryStuck: _worked.stuckShipment != null,
              ),
            ],
          ),
          actions: [
            if (feedback.status != FeedbackStatus.resolved)
              UrgentFeedbackButton(
                key: ValueKey(('urgent', feedback.id)),
                feedback: feedback,
                service: service,
              ),
            FeedbackFixButtons(
              feedback: feedback,
              service: service,
              beforeAfter: beforeAfter,
              sourceRepos: sourceRepos,
              listProjects: listProjects,
            ),
          ],
        ),
        ELayout.vSpace.md,
        if (_worked.stuckShipment case final stuck?) ...[
          _stuckShipmentCard(stuck),
          ELayout.vSpace.md,
        ],
        if (jointWork case final jointWork?) ...[
          JointItemCards(
            jointWork: jointWork,
            shownId: feedback.id,
            onItemSelected: onFeedbackSelected,
          ),
          ELayout.vSpace.md,
          if (_worked.hasProgressToShow) ...[_progress(), ELayout.vSpace.md],
          SplitJointWork(
            key: ValueKey(('split', jointWork.lead.id)),
            jointWork: jointWork,
            service: service,
          ),
          ELayout.vSpace.lg,
        ],
        if (deployEvidence.isNotEmpty) ...[
          for (final item in deployEvidence)
            if (item.jobId != null && onDeploySelected != null)
              TextButton(
                style: inboxButtonStyle(),
                onPressed: () => onDeploySelected!(item.jobId!),
                child: Text(_deployCaption(item)),
              )
            else
              Text(_deployCaption(item), style: InboxText.detail),
          ELayout.vSpace.md,
        ],
        _messageAndTimes(),
        ELayout.vSpace.md,
        if (feedback.hasScreenshot || feedback.pictures.isNotEmpty) ...[
          InboxPanel(
            padding: const EdgeInsets.all(ELayout.spaceSm),
            child: _SentPictures(
              key: ValueKey(feedback.id),
              feedback: feedback,
              service: service,
            ),
          ),
          ELayout.vSpace.md,
        ],
        // Above the session's plan while the factory has it: where it is now is
        // what is being waited for.
        if (feedback.isWithFactory) ...[_record(), ELayout.vSpace.md],
        // Where design-first work stands, and what was decided, stays after
        // it is resolved.
        if (jointWork == null &&
            (feedback.designFirstStep != null ||
                (feedback.status != FeedbackStatus.resolved &&
                    feedback.hasProgressToShow))) ...[
          _progress(),
          ELayout.vSpace.md,
        ],
        if (feedback.status == FeedbackStatus.resolved) ...[
          FeedbackResultPanel(feedback: feedback),
          ELayout.vSpace.md,
        ],
        if (!feedback.isWithFactory) ...[_record(), ELayout.vSpace.md],
        FeedbackConversationPanel(
          key: ValueKey(('conversation', feedback.id)),
          feedback: feedback,
          service: service,
        ),
      ],
    );
  }

  Widget _stuckShipmentCard(StuckShipment stuck) => InboxPanel(
    padding: const EdgeInsets.all(ELayout.spaceMd),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'The factory cannot finish this',
          style: InboxText.message.copyWith(color: EColors.danger),
        ),
        ELayout.vSpace.sm,
        Text(
          'It has been failing since ${stuck.since.toLocal().clockTime()} '
          '(${stuck.since.relativeTimeAgo()}), not because of the change. It '
          'keeps trying.\n\n${stuck.reason}',
          style: InboxText.detail,
        ),
      ],
    ),
  );

  String _deployCaption(FeedbackDeployEvidence item) =>
      '${item.projectName} · ${item.stage.label} on ${item.platform.deployTargetLabel}';

  Widget _record() => FeedbackSessionRecord(
    key: ValueKey(('record', feedback.id)),
    feedback: feedback,
    service: service,
    shippingReading: shippingReading,
    onReleaseTrainSelected: onReleaseTrainSelected,
  );

  Widget _progress() => FeedbackProgressPanel(
    key: ValueKey(('progress', _worked.id)),
    feedback: _worked,
    jointWork: jointWork,
    service: service,
    blocker: blocker,
    recordedBlockers: recordedBlockers,
    blockCandidates: blockCandidates,
    sessionmate: sessionmate,
    onFeedbackSelected: onFeedbackSelected,
    shippingReading: shippingReading,
    onReleaseTrainSelected: onReleaseTrainSelected,
  );

  Widget _messageAndTimes() => InboxPanel(
    padding: const EdgeInsets.all(ELayout.spaceMd),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (feedback.message.isNotEmpty) ...[
          FoldedText(
            feedback.message,
            key: ValueKey(('message', feedback.id)),
            style: InboxText.message,
          ),
          ELayout.vSpace.sm,
        ],
        Text(
          [
            _reached('Sent', feedback.sentAt),
            if (feedback.startedAt case final startedAt?)
              _reached('Started', startedAt),
            if (feedback.resolvedAt case final resolvedAt?)
              _reached('Resolved', resolvedAt),
          ].join(' · '),
          style: InboxText.meta,
        ),
      ],
    ),
  );

  /// The day is said for sending, and again only for a step on another day.
  String _reached(String step, DateTime moment) {
    final bool isDaySaid =
        step != 'Sent' &&
        moment.relativeDayOrDate == feedback.sentAt.relativeDayOrDate;
    final String day = isDaySaid ? '' : ' · ${moment.relativeDayOrDate}';
    return '$step ${moment.clockTime()}$day';
  }
}

/// The screenshot and the attached pictures the user marked, whole with their
/// notes; the other attached pictures as tiles. Fetched once, though the detail
/// rebuilds on every poll.
class const _SentPictures({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,
}) extends StatefulWidget {
  @override
  State<_SentPictures> createState() => _SentPicturesState();
}

class _SentPicturesState() extends State<_SentPictures> {
  late final _pictures = QuestionPictureShown.sentWith(
    widget.feedback,
    widget.service,
  );

  bool _isShownWhole(int index) =>
      (index == 0 && widget.feedback.hasScreenshot) ||
      _pictures[index].marks.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final tiled = [
      for (var index = 0; index < _pictures.length; index++)
        if (!_isShownWhole(index))
          ScreenshotThumbnail(pictures: _pictures, index: index),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ELayout.spaceSm,
      children: [
        for (var index = 0; index < _pictures.length; index++)
          if (_isShownWhole(index))
            AnnotatedPicture(pictures: _pictures, index: index),
        if (tiled.isNotEmpty)
          Wrap(
            spacing: ELayout.spaceSm,
            runSpacing: ELayout.spaceSm,
            children: tiled,
          ),
      ],
    );
  }
}
