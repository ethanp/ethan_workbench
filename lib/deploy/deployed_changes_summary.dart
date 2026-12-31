import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'deployed_changes.dart';

/// On one deploy: who asked for it, and what is new in it.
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
          for (final session in changes.sessions) ...[
            ELayout.vSpace.xs,
            _line(
              session.whatChanged.join('\n'),
              session.fileCount,
              doubt: session.wasUnfinished ? 'not finished then' : null,
            ),
          ],
          for (final commit in changes.otherCommits) ...[
            ELayout.vSpace.xs,
            _line(commit.subject, commit.fileCount),
          ],
          if (changes.otherFileCount > 0) ...[
            ELayout.vSpace.xs,
            _line('No known session', changes.otherFileCount),
          ],
        ],
      ],
    );
  }

  Widget _line(String what, int fileCount, {String? doubt}) => Text.rich(
    TextSpan(
      text: what,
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

/// Under an app in a batch: what is new in it.
class const DeployedChangeSentences._({
  /// Whether each change may have gone out half finished.
  required final Map<String, bool> _unfinishedBySentence,
}) extends StatelessWidget {
  /// Null when no change is known by a sentence. A change in the deploys of
  /// both platforms is listed once, as unfinished if it was in either.
  static DeployedChangeSentences? of(Iterable<DeployedChanges> changes) {
    final unfinishedBySentence = <String, bool>{};
    for (final deployed in changes) {
      for (final sentence in deployed.whatChanged) {
        unfinishedBySentence.putIfAbsent(sentence, () => false);
      }
      for (final session in deployed.sessions) {
        if (!session.wasUnfinished) continue;
        for (final sentence in session.whatChanged) {
          unfinishedBySentence[sentence] = true;
        }
      }
    }
    return unfinishedBySentence.isEmpty
        ? null
        : DeployedChangeSentences._(unfinishedBySentence: unfinishedBySentence);
  }

  @override
  Widget build(BuildContext context) {
    final TextStyle style = EText.body.small.muted.copyWith(height: 1.3);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final MapEntry(key: sentence, value: wasUnfinished)
            in _unfinishedBySentence.entries)
          Text(
            wasUnfinished ? '$sentence (not finished)' : sentence,
            style: wasUnfinished
                ? style.copyWith(color: EColors.warning)
                : style,
          ),
      ],
    );
  }
}
