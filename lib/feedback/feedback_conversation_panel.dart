import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'unsend_follow_up_button.dart';
import 'feedback_message.dart';
import 'follow_up_composer.dart';
import 'inbox_style.dart';
import 'message_number.dart';
import 'question_picture.dart';
import 'received_feedback.dart';
import 'screenshot_thumbnail.dart';
import 'unread_follow_up_wait.dart';

/// What the user and Claude said about feedback since it was sent, and where
/// the user adds to it.
class const FeedbackConversationPanel({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,

  /// Under a question, where writing here does not answer it: said by the
  /// link, and nothing else is shown until something was said.
  final bool isBesideQuestion = false,
}) extends StatefulWidget {
  @override
  State<FeedbackConversationPanel> createState() =>
      _FeedbackConversationPanelState();
}

class _FeedbackConversationPanelState()
    extends State<FeedbackConversationPanel> {
  /// By message, fetched once though the panel rebuilds on every poll.
  final Map<String, List<QuestionPictureShown>> _pictures = {};

  List<QuestionPictureShown> _picturesOf(FeedbackMessage message) =>
      _pictures[message.id] ??= [
        for (final picture in message.pictures)
          QuestionPictureShown.ofAttached(
            widget.feedback.id,
            picture,
            widget.service,
          ),
      ];

  @override
  Widget build(BuildContext context) {
    final FeedbackOutbox? outbox = SendFeedbackAnywhere.outboxOf(context);
    final List<FeedbackMessage> conversation = widget.feedback.conversation;
    if (conversation.isEmpty && outbox == null) return const SizedBox.shrink();
    final FeedbackMessage? latestUnread = conversation
        .where((message) => message.isUnread)
        .lastOrNull;
    final Widget? writeLink = outbox == null
        ? null
        : TextButton(
            style: TextButton.styleFrom(
              foregroundColor: EColors.accentGlow,
              textStyle: InboxText.meta,
              minimumSize: Size.zero,
              padding: const EdgeInsets.symmetric(
                horizontal: ELayout.spaceXs,
                vertical: ELayout.spaceXs,
              ),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () => context.showDraftDialog<void>(
              builder: (_) =>
                  FollowUpComposer(feedback: widget.feedback, outbox: outbox),
            ),
            child: Text(
              widget.isBesideQuestion
                  ? 'Add a note without answering'
                  : 'Follow up',
            ),
          );
    final Widget said = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ELayout.spaceSm,
      children: [
        for (final message in conversation)
          _FeedbackMessageBubble(
            key: ValueKey(message.id),
            message: message,
            number: widget.feedback.messageNumbers[message.id],
            pictures: _picturesOf(message),
            // One wait for all that is unread, told under the latest.
            isWaitedOn:
                widget.feedback.status.isAtWork &&
                message.id == latestUnread?.id,
            feedback: widget.feedback,
            service: widget.service,
          ),
      ],
    );
    final Widget? card = widget.isBesideQuestion && conversation.isEmpty
        ? null
        : InboxPanel(
            heading: 'Conversation',
            padding: const EdgeInsets.symmetric(
              horizontal: ELayout.spaceMd,
              vertical: ELayout.spaceSm,
            ),
            child: conversation.isNotEmpty
                ? said
                : Row(
                    children: [
                      Expanded(
                        child: Text('No follow-ups yet', style: InboxText.meta),
                      ),
                      ?writeLink,
                    ],
                  ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ELayout.spaceXs,
      children: [
        ?card,
        // Inside the card while there is nothing said to put it under.
        if (writeLink != null &&
            (widget.isBesideQuestion || conversation.isNotEmpty))
          Align(alignment: Alignment.centerRight, child: writeLink),
      ],
    );
  }
}

/// The user's words to the right and tinted, Claude's to the left. A long one
/// starts folded.
class const _FeedbackMessageBubble({
  super.key,
  required final FeedbackMessage message,

  /// What the diary calls it; null for Claude's.
  required final int? number,
  required final List<QuestionPictureShown> pictures,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,

  /// Whether to say under this unread follow-up what it is waiting for, with
  /// the way to cut that short.
  required final bool isWaitedOn,
}) extends StatefulWidget {
  @override
  State<_FeedbackMessageBubble> createState() => _FeedbackMessageBubbleState();
}

class _FeedbackMessageBubbleState() extends State<_FeedbackMessageBubble> {
  static const _foldedLines = 6;

  /// Leaves a margin on the other speaker's side.
  static const _widthShare = 0.88;

  bool _isUnfolded = false;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Align(
      alignment: widget.message.isFromUser
          ? Alignment.centerRight
          : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: constraints.maxWidth * _widthShare,
        ),
        child: _bubble(),
      ),
    ),
  );

  Widget _bubble() => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: ELayout.spaceMd,
      vertical: ELayout.spaceSm,
    ),
    decoration: BoxDecoration(
      color: widget.message.isFromUser
          ? EColors.accentSoft
          : EColors.surfaceRaised,
      borderRadius: const BorderRadius.all(Radius.circular(8)),
      border: widget.isWaitedOn
          ? Border.all(color: EColors.warning.withValues(alpha: 0.6))
          : null,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            text: widget.message.isFromUser ? 'You' : 'Claude',
            style: InboxText.rowTitle,
            children: [
              if (widget.number case final int number)
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: const EdgeInsets.only(left: ELayout.spaceSm),
                    child: MessageNumber(
                      number: number,
                      isAwaitingPickUp: widget.message.isAwaitingPickUp,
                    ),
                  ),
                ),
              TextSpan(
                text:
                    '  ${widget.message.at.relativeTimeAgo()}'
                    '${_pickUpCaption()}',
                style: InboxText.meta,
              ),
            ],
          ),
        ),
        _words(),
        if (widget.pictures.isNotEmpty) ...[
          ELayout.vSpace.sm,
          Wrap(
            spacing: ELayout.spaceSm,
            runSpacing: ELayout.spaceSm,
            children: [
              for (var index = 0; index < widget.pictures.length; index++)
                ScreenshotThumbnail(pictures: widget.pictures, index: index),
            ],
          ),
        ],
        if (widget.message.isUnread) ...[ELayout.vSpace.sm, _unreadActions()],
      ],
    ),
  );

  Widget _unreadActions() {
    final unsendButton = UnsendFollowUpButton(
      feedbackId: widget.feedback.id,
      messageId: widget.message.id,
      service: widget.service,
    );
    if (!widget.isWaitedOn) return unsendButton;
    return UnreadFollowUpWait(
      feedback: widget.feedback,
      service: widget.service,
      unsendButton: unsendButton,
    );
  }

  String _pickUpCaption() {
    if (widget.message.wasPickedUpLater) {
      return ' · picked up ${widget.message.pickedUpAt!.clockTime()}';
    }
    // The wait under the latest unread one says it at more length.
    if (widget.message.isAwaitingPickUp && !widget.isWaitedOn) {
      return ' · Claude has not read this yet';
    }
    return '';
  }

  Widget _words() => LayoutBuilder(
    builder: (context, constraints) {
      // Replies are Markdown; their emphasis marks would only be noise here.
      final String words = widget.message.text.replaceAll('**', '');
      final measured = TextPainter(
        text: TextSpan(text: words, style: InboxText.detail),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: _foldedLines,
      )..layout(maxWidth: constraints.maxWidth);
      final bool isLong = measured.didExceedMaxLines;
      measured.dispose();
      if (!isLong) return SelectableText(words, style: InboxText.detail);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_isUnfolded)
            SelectableText(words, style: InboxText.detail)
          else
            Text(
              words,
              maxLines: _foldedLines,
              overflow: TextOverflow.ellipsis,
              style: InboxText.detail,
            ),
          InkWell(
            onTap: () => setState(() => _isUnfolded = !_isUnfolded),
            child: Text(
              _isUnfolded ? 'Show less' : 'Show all',
              style: InboxText.rowTitle.copyWith(color: EColors.accentGlow),
            ),
          ),
        ],
      );
    },
  );
}
