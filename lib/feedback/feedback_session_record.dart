import 'package:clock/clock.dart';
import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'feedback_reading.dart';
import 'feedback_timeline.dart';
import 'how_it_went_panel.dart';
import 'inbox_style.dart';
import 'received_feedback.dart';
import 'session_progress.dart';
import 'shipping_progress.dart';

/// [HowItWentPanel] for a piece of feedback, with its earlier sessions fetched.
class const FeedbackSessionRecord({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,
  final ShippingReading? shippingReading,
  final VoidCallback? onReleaseTrainSelected,
}) extends StatefulWidget {
  @override
  State<FeedbackSessionRecord> createState() => _FeedbackSessionRecordState();
}

class _FeedbackSessionRecordState() extends State<FeedbackSessionRecord> {
  /// Fetched once, though the detail rebuilds on every poll.
  late Future<List<PastSession>> _pastSessions = _fetchPastSessions();

  Future<List<PastSession>> _fetchPastSessions() async =>
      widget.feedback.pastSessionCount == 0
      ? const []
      : await widget.service.fetchWorkRecord(widget.feedback.id);

  @override
  void didUpdateWidget(FeedbackSessionRecord oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A session that has ended since adds to the record.
    if (oldWidget.feedback.pastSessionCount !=
        widget.feedback.pastSessionCount) {
      _pastSessions = _fetchPastSessions()..ignore();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _pastSessions,
    builder: (context, fetch) {
      // A change sent back is told where its progress is, with what to do.
      final ShippingProgress? shipping = widget.feedback.isWithFactory
          ? ShippingProgress.of(widget.feedback, widget.shippingReading)
          : null;
      final List<PastSession>? pastSessions = fetch.data;
      final timeline = FeedbackTimeline(
        feedback: widget.feedback,
        // Without them it would be a record with holes in it.
        pastSessions: pastSessions ?? const [],
        reading: widget.shippingReading,
        now: clock.now(),
      );
      final bool isFetched = pastSessions != null;
      final bool hasCard =
          shipping != null || (isFetched && timeline.hasSessionRecord);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasCard)
            HowItWentPanel(
              timeline: timeline,
              shipping: shipping,
              onReleaseTrainSelected: widget.onReleaseTrainSelected,
            ),
          if (!isFetched && fetch.connectionState == ConnectionState.done)
            _couldNotLoad(),
        ],
      );
    },
  );

  Widget _couldNotLoad() => Row(
    children: [
      Expanded(
        child: Text(
          'Could not load how earlier sessions went.',
          style: InboxText.meta,
        ),
      ),
      ELayout.hSpace.sm,
      TextButton(
        onPressed: () => setState(() {
          _pastSessions = _fetchPastSessions()..ignore();
        }),
        style: inboxButtonStyle(),
        child: const Text('Try again'),
      ),
    ],
  );
}
