import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'deployed_changes.dart';

/// On one deploy: who asked for it, and whose changes are new in it.
class const DeployedChangesSummary({
  super.key,
  required final String requestedBy,

  /// Null when not known.
  required final DeployedChanges? changes,
}) extends StatelessWidget {
  static TextStyle get _style => EText.body.small.copyWith(height: 1.4);

  @override
  Widget build(BuildContext context) {
    final DeployedChanges? changes = this.changes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Asked for by $requestedBy', style: _style),
        if (changes != null && !changes.isEmpty) ...[
          ELayout.vSpace.xs,
          Text('New since the installed version', style: _style.muted),
          for (final session in changes.sessions)
            _line(
              session.name,
              session.fileCount,
              doubt: session.wasUnfinished ? 'not finished then' : null,
            ),
          if (changes.otherFileCount > 0)
            _line('No known session', changes.otherFileCount),
        ],
      ],
    );
  }

  Widget _line(String who, int fileCount, {String? doubt}) => Text.rich(
    TextSpan(
      text: who,
      children: [
        TextSpan(
          text: fileCount == 1 ? '  1 file' : '  $fileCount files',
          style: _style.muted,
        ),
        if (doubt != null)
          TextSpan(
            text: '  $doubt',
            style: const TextStyle(color: EColors.warning),
          ),
      ],
    ),
    style: _style,
  );
}

/// Under an app in a batch: the sessions whose changes are new in it.
class const DeployedSessionNames._({
  required final List<SessionChanges> _sessions,
}) extends StatelessWidget {
  /// Null when no session is known to have changed anything. A session in the
  /// deploys of both platforms is named once, as unfinished if it was in
  /// either.
  static DeployedSessionNames? of(Iterable<DeployedChanges> changes) {
    final sessionsById = <String, SessionChanges>{};
    for (final session in changes.expand((changes) => changes.sessions)) {
      if (sessionsById[session.sessionId]?.wasUnfinished ?? false) continue;
      sessionsById[session.sessionId] = session;
    }
    return sessionsById.isEmpty
        ? null
        : DeployedSessionNames._(sessions: sessionsById.values.toList());
  }

  @override
  Widget build(BuildContext context) {
    final TextStyle style = EText.body.small.muted.copyWith(height: 1.3);
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          for (final (index, session) in _sessions.indexed) ...[
            if (index > 0) const TextSpan(text: ' · '),
            TextSpan(
              text: session.nameAndDoubt,
              style: session.wasUnfinished
                  ? const TextStyle(color: EColors.warning)
                  : null,
            ),
          ],
        ],
      ),
    );
  }
}
