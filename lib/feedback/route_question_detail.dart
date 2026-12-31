import 'dart:async';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_style.dart';
import 'open_question.dart';
import 'question_picture.dart';
import 'received_feedback.dart';
import 'screenshot_thumbnail.dart';

/// Where a new item should go, asked when that is unsure: a session of its own,
/// or one already at work. One tap answers. Unanswered, the service gives it its
/// own session at [OpenQuestion.defaultsAt].
class const RouteQuestionDetail({
  super.key,
  required final OpenQuestion question,
  required final FeedbackService service,

  /// The item being placed.
  required final ReceivedFeedback? about,
  required final Uint8List? appIcon,

  /// Completes once the answer is with the server; throws when it was not taken.
  required final Future<void> Function(Map<String, String> answers) onAnswered,
}) extends StatefulWidget {
  @override
  State<RouteQuestionDetail> createState() => _RouteQuestionDetailState();
}

class _RouteQuestionDetailState() extends State<RouteQuestionDetail> {
  /// Enough to recognize the message by; the item itself has all of it.
  static const _quotedLines = 6;

  late final List<QuestionPictureShown> _sentPictures = widget.about == null
      ? const []
      : QuestionPictureShown.sentWith(widget.about!, widget.service);
  String? _chosen;
  String? _failure;

  Future<void> _choose(String option) async {
    if (_chosen != null) return;
    setState(() {
      _chosen = option;
      _failure = null;
    });
    try {
      await widget.onAnswered({
        widget.question.prompts.single.question: option,
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _chosen = null;
        _failure = error is FeedbackServiceUnreachable
            ? 'The server did not answer.'
            : '$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ReceivedFeedback? about = widget.about;
    final DateTime sentAt = about?.sentAt ?? widget.question.askedAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InboxDetailHeading(
          appIcon: widget.appIcon,
          title: 'Where should this go?',
          subtitle:
              '${about?.app ?? widget.question.sessionTitle} · '
              'sent ${sentAt.relativeTimeAgo()}',
        ),
        ELayout.vSpace.lg,
        if (about != null) ...[_sent(about), ELayout.vSpace.md],
        Text(widget.question.context, style: InboxText.detail),
        ELayout.vSpace.md,
        InboxPanel(
          child: InboxRows(
            rows: [
              for (final (index, option)
                  in widget.question.prompts.single.options.indexed)
                // The first is what silence gets.
                _option(option, isDefault: index == 0),
            ],
          ),
        ),
        ELayout.vSpace.sm,
        _whatSilenceGets(),
        if (_failure != null) ...[
          ELayout.vSpace.sm,
          Text(_failure!, style: InboxText.error),
        ],
      ],
    );
  }

  /// The message being placed, and what was attached to it.
  Widget _sent(ReceivedFeedback about) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: about.message.isEmpty
            ? Text('Sent as a picture only.', style: InboxText.meta)
            : Text(
                '"${about.message}"',
                maxLines: _quotedLines,
                overflow: TextOverflow.ellipsis,
                style: InboxText.asked,
              ),
      ),
      if (_sentPictures.isNotEmpty) ...[
        ELayout.hSpace.md,
        ScreenshotThumbnail(pictures: _sentPictures),
      ],
    ],
  );

  Widget _option(QuestionOption option, {required bool isDefault}) => Material(
    color: _chosen == option.label ? EColors.accentSoft : Colors.transparent,
    child: InkWell(
      onTap: _chosen == null ? () => unawaited(_choose(option.label)) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: ELayout.spaceMd,
          vertical: ELayout.spaceSm,
        ),
        child: Row(
          spacing: ELayout.spaceSm,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(
                      text: option.name,
                      style: InboxText.rowTitle,
                      children: [
                        if (isDefault)
                          TextSpan(
                            text: '  default',
                            style: InboxText.meta.copyWith(
                              color: EColors.accentGlow,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (option.description.isNotEmpty)
                    Text(option.description, style: InboxText.meta),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right,
              size: ELayout.typeSize(18),
              color: EColors.textMuted,
            ),
          ],
        ),
      ),
    ),
  );

  /// Counts down to when the service stops waiting.
  Widget _whatSilenceGets() => StreamBuilder(
    stream: Stream<void>.periodic(const Duration(seconds: 1)),
    builder: (context, _) {
      final Duration left = widget.question.defaultsAt!.difference(
        clock.now(),
      );
      final int seconds = left.isNegative ? 0 : left.inSeconds;
      return Text(
        'Unanswered in ${seconds ~/ 60}:'
        '${(seconds % 60).toString().padLeft(2, '0')}, it gets its own '
        'session. Sure cases are never asked.',
        style: InboxText.meta,
      );
    },
  );
}
