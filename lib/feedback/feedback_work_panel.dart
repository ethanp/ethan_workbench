import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'feedback_reading.dart';
import 'inbox_style.dart';
import 'received_feedback.dart';
import 'session_progress.dart';
import 'session_progress_sections.dart';

/// The work record: what each earlier session on feedback planned, proved and
/// said, where its time went and the tokens it used. It stays after the feedback is resolved, so
/// that slow or wasteful sessions can be found and the next ones improved.
class const FeedbackWorkPanel({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,
}) extends StatefulWidget {
  @override
  State<FeedbackWorkPanel> createState() => _FeedbackWorkPanelState();
}

class _FeedbackWorkPanelState() extends State<FeedbackWorkPanel> {
  bool _isOpen = true;

  /// Fetched once, though the detail rebuilds on every poll.
  late Future<List<PastSession>> _sessions = _fetchSessions();

  Future<List<PastSession>> _fetchSessions() =>
      widget.service.fetchWorkRecord(widget.feedback.id)..ignore();

  @override
  Widget build(BuildContext context) => InboxPanel(
    child: FutureBuilder(
      future: _sessions,
      builder: (context, fetch) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(fetch.data),
          if (_isOpen)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                ELayout.spaceMd,
                0,
                ELayout.spaceMd,
                ELayout.spaceMd,
              ),
              child: _record(fetch),
            ),
        ],
      ),
    ),
  );

  /// Opens and closes the record, and says its size while it is closed.
  Widget _heading(List<PastSession>? sessions) {
    final int count = widget.feedback.pastSessionCount;
    final String size = [
      count == 1 ? '1 session' : '$count sessions',
      if (sessions != null) ...[
        _spelled(
          sessions.fold(Duration.zero, (sum, session) => sum + session.length),
        ),
        ?_tokensAcross(sessions),
      ],
    ].join(' · ');
    return Semantics(
      expanded: _isOpen,
      child: InkWell(
        onTap: () => setState(() => _isOpen = !_isOpen),
        child: Padding(
          padding: const EdgeInsets.all(ELayout.spaceMd),
          child: Row(
            children: [
              Text('WORK RECORD', style: InboxText.sectionLabel),
              ELayout.hSpace.md,
              Expanded(child: Text(size, style: InboxText.meta)),
              Icon(
                _isOpen ? Icons.expand_less : Icons.expand_more,
                size: ELayout.typeSize(18),
                color: EColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The tokens of the sessions that counted theirs, saying how many did when
  /// not all. Null when none did.
  String? _tokensAcross(List<PastSession> sessions) {
    final List<TokenCounts> counted = [
      for (final session in sessions) ?session.progress.tokens,
    ];
    if (counted.isEmpty) return null;
    final String total = counted
        .reduce((sum, tokens) => sum + tokens)
        .totalCaption;
    if (counted.length == sessions.length) return total;
    return '$total in ${counted.length} of them';
  }

  Widget _record(AsyncSnapshot<List<PastSession>> fetch) {
    if (fetch.connectionState != ConnectionState.done) {
      return Text('Loading', style: InboxText.meta);
    }
    final List<PastSession>? sessions = fetch.data;
    if (sessions == null) return _couldNotLoad();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, session) in sessions.indexed) ...[
          if (index > 0)
            const Divider(height: ELayout.spaceXl * 2, color: EColors.border),
          if (sessions.length > 1) ...[
            Text(
              'Session ${index + 1} · ${session.startedAt.relativeTimeAgo()} · '
              '${_spelled(session.length)}',
              style: InboxText.rowTitle,
            ),
            ELayout.vSpace.sm,
          ],
          SessionSections(progress: session.progress, isOver: true),
        ],
      ],
    );
  }

  Widget _couldNotLoad() => Row(
    children: [
      Expanded(child: Text('Could not load it.', style: InboxText.meta)),
      TextButton(
        onPressed: () => setState(() {
          _sessions = _fetchSessions();
        }),
        style: inboxButtonStyle(),
        child: const Text('Try again'),
      ),
    ],
  );

  String _spelled(Duration length) {
    if (length.inMinutes < 1) return '<1 min';
    if (length.inHours < 1) return '${length.inMinutes} min';
    return '${length.inHours}h ${length.inMinutes % 60}m';
  }
}
