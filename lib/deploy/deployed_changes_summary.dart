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
          for (final session in changes.sessions)
            for (final (index, sentence) in session.whatChanged.indexed)
              _ChangeBullet(
                sentence,
                // Counted once a session, not once a commit of it.
                fileCount: index == 0 ? session.fileCount : null,
                hadUncommittedEdits: session.hadUncommittedEdits,
              ),
          for (final commit in changes.otherCommits)
            _ChangeBullet(commit.subject, fileCount: commit.fileCount),
          if (changes.otherFileCount > 0)
            _ChangeBullet(
              'No known session',
              fileCount: changes.otherFileCount,
            ),
        ],
      ],
    );
  }
}

/// Under an app in a batch: what is new in it.
class const DeployedChangeSentences._({
  /// Whether each change went out with uncommitted edits behind it.
  required final Map<String, bool> _uncommittedBySentence,
}) extends StatelessWidget {
  /// Null when no change is known by a sentence. A change in the deploys of
  /// both platforms is listed once, tagged if it was in either.
  static DeployedChangeSentences? of(Iterable<DeployedChanges> changes) {
    final uncommittedBySentence = <String, bool>{};
    for (final deployed in changes) {
      for (final sentence in deployed.whatChanged) {
        uncommittedBySentence.putIfAbsent(sentence, () => false);
      }
      for (final session in deployed.sessions) {
        if (!session.hadUncommittedEdits) continue;
        for (final sentence in session.whatChanged) {
          uncommittedBySentence[sentence] = true;
        }
      }
    }
    return uncommittedBySentence.isEmpty
        ? null
        : DeployedChangeSentences._(
            uncommittedBySentence: uncommittedBySentence,
          );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final MapEntry(key: sentence, value: hadUncommittedEdits)
          in _uncommittedBySentence.entries)
        _ChangeBullet(sentence, hadUncommittedEdits: hadUncommittedEdits),
    ],
  );
}

/// One change as a gray bullet, tagged when it may have gone out half done.
class const _ChangeBullet(
  final String sentence, {

  /// Null where files are not counted.
  final int? fileCount,
  final bool hadUncommittedEdits = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final TextStyle style = EText.body.small.muted.copyWith(height: 1.4);
    return Padding(
      padding: const EdgeInsets.only(top: ELayout.spaceXs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('\u2022', style: style),
          ELayout.hSpace.sm,
          Expanded(
            child: Text.rich(
              TextSpan(
                text: sentence,
                children: [
                  if (fileCount case final count?)
                    TextSpan(
                      text: count == 1 ? '  1 file' : '  $count files',
                      style: TextStyle(
                        color: EColors.textMuted.withValues(alpha: 0.65),
                      ),
                    ),
                  if (hadUncommittedEdits) ...const [
                    TextSpan(text: '  '),
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: _UncommittedEditsTag(),
                    ),
                  ],
                ],
              ),
              style: style,
            ),
          ),
        ],
      ),
    );
  }
}

/// Smaller and flatter than a status chip, so it stays inside its sentence.
class const _UncommittedEditsTag() extends StatelessWidget {
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: EColors.warningSoft,
      borderRadius: BorderRadius.all(Radius.circular(4)),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      child: Text(
        'uncommitted edits',
        style: EText.body.small.copyWith(
          color: EColors.warning,
          fontSize: EText.body.small.fontSize! * 0.84,
          height: 1.35,
        ),
      ),
    ),
  );
}
