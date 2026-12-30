import 'dart:typed_data';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/source_repos.dart';
import '../projects/workbench_project.dart';
import 'feedback_before_after.dart';
import 'feedback_conversation_panel.dart';
import 'feedback_deploy_evidence.dart';
import 'feedback_progress_panel.dart';
import 'feedback_result_panel.dart';
import 'feedback_session_record.dart';
import 'feedback_status_appearance.dart';
import 'inbox_style.dart';
import 'question_picture.dart';
import 'received_feedback.dart';
import 'screenshot_thumbnail.dart';

/// One piece of feedback in full, with its screenshot and what became of it.
class const FeedbackDetail({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,
  required final SourceRepos sourceRepos,
  required final Future<List<WorkbenchProject>> Function() listProjects,
  required final Uint8List? appIcon,

  /// The item blocking this one, when one does.
  final ReceivedFeedback? blocker,

  /// The other item of the session that has this one, when they share it.
  final ReceivedFeedback? sessionmate,
  required final ValueChanged<String> onFeedbackSelected,
  final Iterable<FeedbackDeployEvidence> deployEvidence = const [],
  final ValueChanged<String>? onDeploySelected,
  final FeedbackBeforeAfter? beforeAfter,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InboxDetailHeading(
          appIcon: appIcon,
          title: feedback.app,
          subtitle: feedback.platformName,
          trailing: EStatusChip(
            label: feedback.status.label,
            tone: feedback.status.tone,
          ),
          actions: [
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
        if (deployEvidence.isNotEmpty) ...[
          for (final item in deployEvidence)
            if (item.jobId != null && onDeploySelected != null)
              TextButton(
                onPressed: () => onDeploySelected!(item.jobId!),
                child: Text(_deployCaption(item)),
              )
            else
              Text(_deployCaption(item), style: InboxText.detail),
          ELayout.vSpace.md,
        ],
        if (feedback.message.isNotEmpty) ...[
          Text(feedback.message, style: InboxText.detail),
          ELayout.vSpace.md,
        ],
        if (feedback.markNotes.isNotEmpty) ...[
          Text('MARKED ON THE SCREENSHOT', style: InboxText.sectionLabel),
          MarkNotes(notes: feedback.markNotes),
          ELayout.vSpace.md,
        ],
        // Where design-first work stands, and what was decided, comes first.
        if (feedback.designFirstStep != null) ...[
          _progress(),
          ELayout.vSpace.md,
        ],
        _screenshotAndTimes(),
        if (feedback.designFirstStep == null &&
            feedback.status != FeedbackStatus.resolved) ...[
          ELayout.vSpace.md,
          _progress(),
        ],
        if (feedback.status == FeedbackStatus.resolved) ...[
          ELayout.vSpace.md,
          FeedbackResultPanel(feedback: feedback),
        ],
        FeedbackSessionRecord(
          key: ValueKey(('record', feedback.id)),
          feedback: feedback,
          service: service,
        ),
        ELayout.vSpace.md,
        FeedbackConversationPanel(
          key: ValueKey(('conversation', feedback.id)),
          feedback: feedback,
          service: service,
        ),
      ],
    );
  }

  String _deployCaption(FeedbackDeployEvidence item) =>
      '${item.projectName} · ${item.stage.label} on ${item.platform.deployTargetLabel}';

  Widget _progress() => FeedbackProgressPanel(
    key: ValueKey(('progress', feedback.id)),
    feedback: feedback,
    service: service,
    blocker: blocker,
    sessionmate: sessionmate,
    onFeedbackSelected: onFeedbackSelected,
  );

  Widget _screenshotAndTimes() => InboxPanel(
    padding: const EdgeInsets.all(ELayout.spaceMd),
    child: Row(
      children: [
        if (feedback.hasScreenshot || feedback.pictures.isNotEmpty) ...[
          _SentPictures(
            key: ValueKey(feedback.id),
            feedback: feedback,
            service: service,
          ),
          ELayout.hSpace.lg,
        ],
        Flexible(
          child: EMilestoneStrip(
            milestones: [
              EMilestone(
                label: 'Sent',
                reachedAt: feedback.sentAt,
                tone: FeedbackStatus.waiting.tone,
              ),
              EMilestone(
                label: 'Started',
                reachedAt: feedback.startedAt,
                tone: FeedbackStatus.working.tone,
              ),
              EMilestone(
                label: 'Resolved',
                reachedAt: feedback.resolvedAt,
                tone: FeedbackStatus.resolved.tone,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Fetches what was sent once, though the detail rebuilds on every poll.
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

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: ELayout.spaceSm,
    runSpacing: ELayout.spaceSm,
    children: [
      for (var index = 0; index < _pictures.length; index++)
        ScreenshotThumbnail(pictures: _pictures, index: index),
    ],
  );
}
