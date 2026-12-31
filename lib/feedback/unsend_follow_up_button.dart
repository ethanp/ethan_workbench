import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'feedback_reading.dart';
import 'inbox_style.dart';

/// Unsends a follow-up no session has read. It reads "Unsending" until a
/// poll no longer lists the message.
class const UnsendFollowUpButton({
  super.key,
  required final String feedbackId,
  required final String messageId,
  required final FeedbackService service,
}) extends StatefulWidget {
  @override
  State<UnsendFollowUpButton> createState() => _UnsendFollowUpButtonState();
}

class _UnsendFollowUpButtonState() extends State<UnsendFollowUpButton> {
  bool _isUnsending = false;
  String? _failure;

  Future<void> _unsend() async {
    setState(() {
      _isUnsending = true;
      _failure = null;
    });
    try {
      await widget.service.unsendFollowUp(widget.feedbackId, widget.messageId);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isUnsending = false;
        _failure = switch (error) {
          FeedbackServiceUnreachable() => 'The server did not answer.',
          FeedbackRefused() => 'Too late to unsend: Claude has read it.',
          _ => '$error',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      TextButton(
        style: inboxButtonStyle(),
        onPressed: _isUnsending ? null : _unsend,
        child: Text(_isUnsending ? 'Unsending' : 'Unsend'),
      ),
      if (_failure != null) Text(_failure!, style: EText.error),
    ],
  );
}
