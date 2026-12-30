import 'dart:typed_data';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'diary_lanes.dart';
import 'feedback_reading.dart';
import 'feedback_review.dart';
import 'inbox_style.dart';
import 'lane_diary.dart';
import 'message_number.dart';
import 'question_picture.dart';
import 'received_feedback.dart';
import 'screenshot_thumbnail.dart';
import 'session_activity_color.dart';
import 'session_progress.dart';

/// One piece of feedback's diary, across all its sessions: the user's messages
/// and Claude's work side by side in time.
class const FeedbackDiaryPanel({
  super.key,
  required final ReceivedFeedback feedback,
  required final List<PastSession> pastSessions,
  required final FeedbackService service,
}) extends StatefulWidget {
  @override
  State<FeedbackDiaryPanel> createState() => _FeedbackDiaryPanelState();
}

class _FeedbackDiaryPanelState() extends State<FeedbackDiaryPanel> {
  bool _showsEverySentence = false;

  /// By the service's name for it, fetched once though the panel rebuilds on
  /// every poll.
  final Map<String, Future<Uint8List>> _pictures = {};

  @override
  Widget build(BuildContext context) {
    final diary = LaneDiary(
      feedback: widget.feedback,
      pastSessions: widget.pastSessions,
      now: DateTime.now(),
    );
    if (!diary.hasSessionRecord) return const SizedBox.shrink();
    final List<SessionSentence> turningSentences = diary.turningSentences;
    final int hiddenCount = diary.sentences.length - turningSentences.length;
    return Padding(
      padding: const EdgeInsets.only(top: ELayout.spaceMd),
      child: InboxPanel(
        padding: const EdgeInsets.all(ELayout.spaceMd),
        child: SelectionArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('DIARY', style: InboxText.sectionLabel),
              ELayout.vSpace.xs,
              _legend(diary.totals),
              ELayout.vSpace.md,
              DiaryLanes(
                diary: diary,
                entries: [
                  for (final review in diary.reviews) _handedOver(review),
                  for (final entry in diary.messages) _message(entry),
                  ..._pickUps(diary),
                  for (final sentence
                      in _showsEverySentence
                          ? diary.sentences
                          : turningSentences)
                    _sentence(sentence),
                  ?_present(diary),
                ],
              ),
              if (hiddenCount > 0)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => setState(
                      () => _showsEverySentence = !_showsEverySentence,
                    ),
                    style: inboxButtonStyle(),
                    child: Text(
                      _showsEverySentence
                          ? 'Show less'
                          : 'Show $hiddenCount more Claude said',
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _legend(Map<SessionActivity, Duration> totals) => Wrap(
    spacing: ELayout.spaceMd,
    children: [
      for (final MapEntry(key: activity, value: total) in totals.entries)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 8, height: 8, color: activity.color),
            ELayout.hSpace.xs,
            Text(
              '${activity.legendLabel} '
              '${total.inMinutes < 1 ? '${total.inSeconds}s' : '${total.inMinutes}m'}',
              style: InboxText.meta,
            ),
          ],
        ),
    ],
  );

  DiaryEntry _handedOver(FeedbackReview review) {
    final List<ReviewPicture> shown = widget.feedback.picturesShownAt(review);
    final List<QuestionPictureShown> pictures = [
      for (final picture in shown)
        QuestionPictureShown(
          label: picture.design ?? picture.label,
          png: _pictures[picture.file] ??= widget.service.fetchKeptPicture(
            widget.feedback.id,
            picture.file,
          )..ignore(),
        ),
    ];
    return DiaryEntry(
      key: ValueKey(('review', review.id)),
      lane: DiaryLane.you,
      at: review.askedAt,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            review.kind == FeedbackReviewKind.design
                ? '${review.designs.length} designs'
                : 'Build to review',
            style: InboxText.detail.copyWith(
              color: SessionActivity.waiting.color,
            ),
          ),
          if (pictures.isNotEmpty) ...[
            ELayout.vSpace.xs,
            Wrap(
              spacing: ELayout.spaceXs,
              runSpacing: ELayout.spaceXs,
              alignment: WrapAlignment.end,
              children: [
                for (var index = 0; index < pictures.length; index++)
                  ScreenshotThumbnail(
                    pictures: pictures,
                    index: index,
                    isSmall: true,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  DiaryEntry _message(DiaryMessage entry) => DiaryEntry(
    key: ValueKey(('message', entry.message.id)),
    lane: DiaryLane.you,
    at: entry.message.at,
    lead: ELayout.typeSize(16),
    messageNumber: entry.number,
    child: Container(
      padding: const EdgeInsets.symmetric(
        horizontal: ELayout.spaceMd,
        vertical: ELayout.spaceSm,
      ),
      decoration: const BoxDecoration(
        color: EColors.accentSoft,
        borderRadius: BorderRadius.all(Radius.circular(8)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MessageNumber(
            number: entry.number,
            isAwaitingPickUp: entry.message.isAwaitingPickUp,
          ),
          ELayout.hSpace.sm,
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.message.text.replaceAll('**', ''),
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: InboxText.detail,
                ),
                if (entry.message.pickedUpAt == null &&
                    !entry.message.isAwaitingPickUp)
                  Text('Pick-up time not recorded', style: InboxText.meta),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  /// One line for all that was picked up at the same moment. What was said
  /// straight to the session needs none.
  List<DiaryEntry> _pickUps(LaneDiary diary) {
    final Map<DateTime, List<int>> numbersAt = {};
    for (final entry in diary.messages) {
      if (!entry.message.wasPickedUpLater) continue;
      numbersAt
          .putIfAbsent(entry.message.pickedUpAt!, () => [])
          .add(entry.number);
    }
    return [
      for (final MapEntry(key: pickedUpAt, value: numbers) in numbersAt.entries)
        DiaryEntry(
          key: ValueKey(('pickUp', pickedUpAt)),
          lane: DiaryLane.claude,
          at: pickedUpAt,
          lead: ELayout.typeSize(8),
          child: Text(
            '${numbers.join(', ')} picked up ${pickedUpAt.clockTime()}',
            style: InboxText.detail,
          ),
        ),
    ];
  }

  DiaryEntry _sentence(SessionSentence sentence) => DiaryEntry(
    key: ValueKey(('sentence', sentence.at, sentence.text)),
    lane: DiaryLane.claude,
    at: sentence.at,
    child: Text(
      sentence.text,
      maxLines: _showsEverySentence ? null : 4,
      overflow: _showsEverySentence ? null : TextOverflow.ellipsis,
      style: InboxText.meta,
    ),
  );

  /// What is still open now, under everything else.
  DiaryEntry? _present(LaneDiary diary) {
    final List<int> waiting = [
      for (final entry in diary.awaitingPickUp) entry.number,
    ];
    if (waiting.isEmpty && !diary.isWaitingForUser) return null;
    final String open = waiting.isEmpty
        ? 'waiting for you'
        : '${waiting.join(', ')} ${waiting.length == 1 ? 'is' : 'are'} still waiting';
    return DiaryEntry(
      key: const ValueKey('present'),
      lane: DiaryLane.you,
      at: diary.end,
      child: Text(
        'now ${diary.end.clockTime()} · $open',
        style: InboxText.detail.copyWith(
          color: waiting.isEmpty
              ? SessionActivity.waiting.color
              : EColors.warning,
        ),
      ),
    );
  }
}
