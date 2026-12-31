import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'feedback_reading.dart';
import 'inbox_style.dart';
import 'received_feedback.dart';

/// Marks feedback urgent, or takes the mark off. An urgent item takes a work
/// slot at once, stopping other work when all are held, and ships on a release
/// train of its own.
class const UrgentFeedbackButton({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,
}) extends StatefulWidget {
  static const color = EColors.danger;

  @override
  State<UrgentFeedbackButton> createState() => _UrgentFeedbackButtonState();
}

class _UrgentFeedbackButtonState() extends State<UrgentFeedbackButton> {
  /// What was asked for, until a poll says so too.
  bool? _requested;
  String? _failure;

  bool get _isUrgent => _requested ?? widget.feedback.isUrgent;

  @override
  void didUpdateWidget(UrgentFeedbackButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.feedback.isUrgent == _requested) _requested = null;
  }

  Future<void> _toggle() async {
    final bool wanted = !_isUrgent;
    setState(() {
      _requested = wanted;
      _failure = null;
    });
    try {
      await widget.service.setUrgent(widget.feedback.id, isUrgent: wanted);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _requested = null;
        _failure = error is FeedbackServiceUnreachable
            ? 'The server did not answer.'
            : '$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    mainAxisSize: MainAxisSize.min,
    children: [
      TextButton.icon(
        style: inboxButtonStyle(),
        onPressed: _toggle,
        icon: Icon(
          Icons.bolt_rounded,
          size: ELayout.typeSize(16),
          color: _isUrgent ? UrgentFeedbackButton.color : null,
        ),
        label: Text(
          _isUrgent ? 'Urgent · undo' : 'Make urgent',
          style: _isUrgent
              ? const TextStyle(color: UrgentFeedbackButton.color)
              : null,
        ),
      ),
      if (_failure != null) Text(_failure!, style: InboxText.error),
    ],
  );
}
