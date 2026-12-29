import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'feedback_reading.dart';
import 'inbox_style.dart';
import 'received_feedback.dart';

/// Stops the session on feedback. The Mac does the stopping, so it reads
/// "Stopping" until it has.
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

  String get _stopLabel => switch (widget.feedback.designFirstStep) {
    DesignFirstStep.design => 'Stop designing',
    DesignFirstStep.build => 'Stop the build',
    DesignFirstStep.ship => 'Stop shipping',
    DesignFirstStep.pick || DesignFirstStep.review || null => 'Stop',
  };

  @override
  Widget build(BuildContext context) {
    final bool isStopping =
        _isRequested || widget.feedback.stopRequestedAt != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        OutlinedButton.icon(
          onPressed: isStopping ? null : _stop,
          style: inboxButtonStyle().copyWith(
            backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
            foregroundColor: WidgetStatePropertyAll(
              isStopping ? EColors.textMuted : EColors.danger,
            ),
            side: WidgetStatePropertyAll(
              BorderSide(
                color: isStopping
                    ? EColors.border
                    : EColors.danger.withValues(alpha: 0.5),
              ),
            ),
          ),
          icon: Icon(Icons.stop_rounded, size: ELayout.typeSize(16)),
          label: Text(isStopping ? 'Stopping' : _stopLabel),
        ),
        if (_failure != null) Text(_failure!, style: EText.error),
      ],
    );
  }
}
