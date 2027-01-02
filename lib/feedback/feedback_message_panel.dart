import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'edit_message_dialog.dart';
import 'feedback_message.dart';
import 'folded_text.dart';
import 'follow_up_composer.dart';
import 'inbox_style.dart';
import 'received_feedback.dart';

/// What feedback says, when it was sent and what became of it, with the way to
/// edit it until a session starts and to read what it said before.
class const FeedbackMessagePanel({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,
}) extends StatefulWidget {
  @override
  State<FeedbackMessagePanel> createState() => _FeedbackMessagePanelState();
}

class _FeedbackMessagePanelState() extends State<FeedbackMessagePanel> {
  /// As an edit made here left it, until a poll has it too.
  ReceivedFeedback? _edited;
  bool _showsEarlier = false;

  ReceivedFeedback get _feedback => _edited ?? widget.feedback;

  @override
  void didUpdateWidget(FeedbackMessagePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_edited case final edited?
        when widget.feedback.earlierMessages.length >=
            edited.earlierMessages.length) {
      _edited = null;
    }
  }

  Future<void> _editMessage(FeedbackOutbox outbox) async {
    final MessageEditOutcome? outcome = await context
        .showDraftDialog<MessageEditOutcome>(
          builder: (_) =>
              EditMessageDialog(feedback: _feedback, service: widget.service),
        );
    if (!mounted) return;
    switch (outcome) {
      case null:
        return;
      case MessageEdited(:final feedback):
        setState(() => _edited = feedback);
      case MessageKeptAsFollowUp(:final feedback, :final text):
        await context.showDraftDialog<void>(
          builder: (_) => FollowUpComposer(
            feedback: feedback,
            outbox: outbox,
            initialText: text,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Words that come too late for an edit go here, so none is offered without.
    final FeedbackOutbox? outbox = SendFeedbackAnywhere.outboxOf(context);
    return InboxPanel(
      padding: const EdgeInsets.all(ELayout.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_feedback.message.isNotEmpty) ...[
            FoldedText(_feedback.message, style: InboxText.message),
            ELayout.vSpace.sm,
          ],
          Row(
            children: [
              Expanded(child: Text(_timesCaption, style: InboxText.meta)),
              if (_feedback.canEdit && outbox != null) ...[
                ELayout.hSpace.sm,
                TextButton(
                  style: inboxLinkStyle(),
                  onPressed: () => _editMessage(outbox),
                  child: const Text('Edit'),
                ),
              ],
            ],
          ),
          if (_feedback.earlierMessages.isNotEmpty) ..._earlierMessages(),
        ],
      ),
    );
  }

  String get _timesCaption => [
    _reached('Sent', _feedback.sentAt),
    if (_feedback.startedAt case final startedAt?)
      _reached('Started', startedAt),
    if (_feedback.resolvedAt case final resolvedAt?)
      _reached('Resolved', resolvedAt),
  ].join(' · ');

  /// The day is said for sending, and again only for a step on another day.
  String _reached(String step, DateTime moment) {
    final bool isDaySaid =
        step != 'Sent' &&
        moment.relativeDayOrDate == _feedback.sentAt.relativeDayOrDate;
    final String day = isDaySaid ? '' : ' · ${moment.relativeDayOrDate}';
    return '$step ${moment.clockTime()}$day';
  }

  String _editorOf(EarlierMessage version) =>
      version.replacedBy == FeedbackAuthor.user ? 'you' : 'an agent';

  /// Who edited it last and when, and under it, once asked for, what it said
  /// before each edit, the latest first.
  List<Widget> _earlierMessages() {
    final List<EarlierMessage> earlier = _feedback.earlierMessages;
    return [
      Row(
        children: [
          Expanded(
            child: Text(
              _reached(
                'Edited by ${_editorOf(earlier.last)}',
                earlier.last.replacedAt,
              ),
              style: InboxText.meta,
            ),
          ),
          ELayout.hSpace.sm,
          TextButton(
            style: inboxLinkStyle(),
            onPressed: () => setState(() => _showsEarlier = !_showsEarlier),
            child: Text(
              _showsEarlier
                  ? 'Hide earlier'
                  : earlier.length == 1
                  ? 'Earlier version'
                  : '${earlier.length} earlier versions',
            ),
          ),
        ],
      ),
      if (_showsEarlier)
        for (final (index, version) in earlier.indexed.toList().reversed) ...[
          const Divider(height: ELayout.spaceLg, color: EColors.border),
          Text(
            [
              index == 0 ? 'As sent' : 'Version ${index + 1}',
              _reached('replaced by ${_editorOf(version)}', version.replacedAt),
            ].join(' · '),
            style: InboxText.meta,
          ),
          ELayout.vSpace.xs,
          FoldedText(
            version.text.isEmpty ? 'No words, only pictures' : version.text,
            key: ValueKey(('earlier', index)),
            style: InboxText.detail,
          ),
        ],
    ];
  }
}
