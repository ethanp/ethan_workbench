import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_style.dart';
import 'received_feedback.dart';

/// Has stopped feedback gone on, by sending "Resume." as its follow-up. It reads
/// "Resuming" from then until the feedback is no longer stopped. Feedback the
/// user took back before a session read it is started instead.
class const ResumeSessionButton({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackOutbox outbox,
}) extends StatefulWidget {
  @override
  State<ResumeSessionButton> createState() => _ResumeSessionButtonState();
}

class _ResumeSessionButtonState() extends State<ResumeSessionButton> {
  /// Keeps a refusal or a wait on the server from crowding out what stopped.
  static const _noteWidth = 200.0;

  bool _isSent = false;

  /// Why it has not arrived, when it has not.
  String? _sendingNote;

  bool get _isTakenBack => widget.feedback.takenBackAt != null;

  String get _label => _isTakenBack
      ? (_isSent ? 'Starting' : 'Start')
      : (_isSent ? 'Resuming' : 'Resume');

  Future<void> _resume() async {
    setState(() {
      _isSent = true;
      _sendingNote = null;
    });
    try {
      final FeedbackDelivery delivery = await widget.outbox.send(
        FeedbackFollowUp.now(
          followUpTo: widget.feedback.id,
          text: _isTakenBack ? 'Start.' : 'Resume.',
          isInterrupting: false,
          pictures: const [],
        ),
      );
      if (!mounted || delivery == FeedbackDelivery.delivered) return;
      setState(
        () => _sendingNote =
            'The server did not answer. This sends once it does.',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSent = false;
        _sendingNote = error is FeedbackRefused ? error.message : '$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    mainAxisSize: MainAxisSize.min,
    children: [
      TextButton.icon(
        style: inboxButtonStyle(isPrimary: true),
        onPressed: _isSent ? null : _resume,
        icon: Icon(Icons.play_arrow_rounded, size: ELayout.typeSize(16)),
        label: Text(_label),
      ),
      if (_sendingNote != null)
        SizedBox(
          width: _noteWidth,
          child: Text(
            _sendingNote!,
            textAlign: TextAlign.end,
            style: InboxText.error,
          ),
        ),
    ],
  );
}
