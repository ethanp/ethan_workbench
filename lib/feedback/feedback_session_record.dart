import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'feedback_diary_panel.dart';
import 'feedback_reading.dart';
import 'feedback_work_panel.dart';
import 'received_feedback.dart';
import 'session_progress.dart';

/// What feedback's sessions did: the diary across all of them, and under it
/// the work record of those that are over. Both read one fetch of those.
class const FeedbackSessionRecord({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,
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
    builder: (context, fetch) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Without the earlier sessions it would be a diary with holes in it.
        if (fetch.data case final List<PastSession> pastSessions)
          FeedbackDiaryPanel(
            feedback: widget.feedback,
            pastSessions: pastSessions,
            service: widget.service,
          ),
        if (widget.feedback.pastSessionCount > 0) ...[
          ELayout.vSpace.md,
          FeedbackWorkPanel(
            feedback: widget.feedback,
            fetch: fetch,
            onRetried: () => setState(() {
              _pastSessions = _fetchPastSessions()..ignore();
            }),
          ),
        ],
      ],
    ),
  );
}
