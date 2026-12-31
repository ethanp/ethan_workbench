import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'cut_off_button.dart';
import 'feedback_reading.dart';
import 'received_feedback.dart';
import 'design_first_step.dart';

/// Stops the session on feedback. The Mac does the stopping, so it reads
/// "Stopping" until it has. From a session at work that has yet to read the
/// feedback it is only taken back, and that session goes on.
class const StopSessionButton({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,
}) extends StatefulWidget {
  @override
  State<StopSessionButton> createState() => _StopSessionButtonState();
}

class _StopSessionButtonState() extends State<StopSessionButton> {
  /// Until a poll says so too.
  bool _isRequested = false;
  String? _failure;

  Future<void> _stop() async {
    setState(() {
      _isRequested = true;
      _failure = null;
    });
    try {
      await widget.service.stopSession(widget.feedback.id);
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

  String get _label => widget.feedback.isUnreadBySession
      ? (_isStopping ? 'Taking back' : 'Take back')
      : (_isStopping ? 'Stopping' : _stopLabel);

  bool get _isStopping =>
      _isRequested || widget.feedback.stopRequestedAt != null;

  String get _stopLabel => switch (widget.feedback.designFirstStep) {
    DesignFirstStep.design => 'Stop designing',
    DesignFirstStep.build => 'Stop the build',
    DesignFirstStep.ship => 'Stop shipping',
    DesignFirstStep.pick || DesignFirstStep.review || null => 'Stop',
  };

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        CutOffButton(
          icon: Icons.stop_rounded,
          label: _label,
          onPressed: _isStopping ? null : _stop,
        ),
        if (_failure != null) Text(_failure!, style: EText.error),
      ],
    );
  }
}
