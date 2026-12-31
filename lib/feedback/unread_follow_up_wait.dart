import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'cut_off_button.dart';
import 'feedback_reading.dart';
import 'inbox_style.dart';
import 'received_feedback.dart';
import 'session_progress.dart';

/// What a follow-up the session at work has not read is waiting for, with the
/// way to cut that short. The Mac does the interrupting, so it reads
/// "Interrupting" until it has.
class const UnreadFollowUpWait({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,

  /// Unsends the message instead, shown beside the interrupt.
  required final Widget unsendButton,
}) extends StatefulWidget {
  @override
  State<UnreadFollowUpWait> createState() => _UnreadFollowUpWaitState();
}

class _UnreadFollowUpWaitState() extends State<UnreadFollowUpWait> {
  /// Until a poll says so too.
  bool _isRequested = false;
  String? _failure;

  Future<void> _interrupt() async {
    setState(() {
      _isRequested = true;
      _failure = null;
    });
    try {
      await widget.service.interruptSession(widget.feedback.id);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isRequested = false;
        _failure = error is FeedbackServiceUnreachable
            ? 'The server did not answer.'
            : '$error';
      });
    }
  }

  bool get _isInterrupting =>
      _isRequested || widget.feedback.interruptRequestedAt != null;

  String get _waitingFor {
    final FeedbackProgress? progress = widget.feedback.progress;
    if (progress?.isInShippingCommand ?? false) {
      return 'Not read yet. Claude reads it once it is done shipping.';
    }
    if (_isInterrupting) {
      return 'Interrupting. Your Mac cuts off what is running, then Claude '
          'reads this.';
    }
    if (progress == null) {
      return 'Not read yet. Claude reads it at its next step.';
    }
    return 'Not read yet. Claude reads it after: ${progress.step} '
        '(begun ${progress.updatedAt.relativeTimeAgo()})';
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(_waitingFor, style: InboxText.meta.copyWith(color: EColors.warning)),
      ELayout.vSpace.sm,
      Wrap(
        spacing: ELayout.spaceSm,
        runSpacing: ELayout.spaceSm,
        children: [
          if (widget.feedback.canInterrupt && !_isInterrupting)
            CutOffButton(
              icon: Icons.bolt_rounded,
              label: 'Interrupt now',
              onPressed: _interrupt,
            ),
          widget.unsendButton,
        ],
      ),
      if (_failure != null) Text(_failure!, style: InboxText.error),
    ],
  );
}
