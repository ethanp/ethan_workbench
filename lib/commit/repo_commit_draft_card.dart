import 'dart:async';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'git_commit_notice.dart';
import 'repo_commit_draft.dart';

/// One repo in the Commit all dialog: a tick to include it, its change
/// counts and whether it pushes, its message, and how its commit is going.
class const RepoCommitDraftCard({required final RepoCommitDraft draft})
    extends StatelessWidget {
  static const _controlSize = 24.0;

  bool get _reviewing => draft.phase == RepoCommitPhase.reviewing;

  bool get _messageEditable =>
      _reviewing && draft.included && !draft.awaitsPushOnly;

  @override
  Widget build(BuildContext context) {
    final GitCommitNotice? notice = draft.notice;
    return Opacity(
      opacity: draft.included ? 1 : 0.5,
      child: ESurface(
        kind: ESurfaceKind.panel,
        padding: const EdgeInsets.all(ELayout.spaceSm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _repoAndControls(),
            ELayout.vSpace.xs,
            _messageField(),
            if (notice != null) ...[
              ELayout.vSpace.xs,
              SelectableText(
                notice.text,
                style: EText.body.small.copyWith(color: notice.tone.foreground),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _repoAndControls() => Row(
    children: [
      SizedBox.square(
        dimension: _controlSize,
        child: Checkbox(
          value: draft.included,
          onChanged: _reviewing || draft.phase == RepoCommitPhase.writingMessage
              ? (included) => draft.setIncluded(included ?? false)
              : null,
        ),
      ),
      ELayout.hSpace.sm,
      Expanded(
        child: Text.rich(
          TextSpan(
            text: draft.repoName,
            style: EText.body.medium.copyWith(fontWeight: FontWeight.w600),
            children: [
              if (draft.counts case final counts?)
                TextSpan(
                  text:
                      '   ${counts.caption} · '
                      '${draft.hasPushRemote ? 'pushes' : 'no remote, commit only'}',
                  style: EText.body.small.copyWith(color: EColors.textMuted),
                ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      ELayout.hSpace.sm,
      SizedBox.square(dimension: _controlSize, child: _rewriteOrProgress()),
    ],
  );

  Widget _rewriteOrProgress() => switch (draft.phase) {
    RepoCommitPhase.writingMessage || RepoCommitPhase.running => const Padding(
      padding: EdgeInsets.all(5),
      child: CircularProgressIndicator(strokeWidth: 2),
    ),
    RepoCommitPhase.finished => const Icon(
      Icons.check_rounded,
      size: 18,
      color: EColors.success,
    ),
    RepoCommitPhase.reviewing =>
      draft.awaitsPushOnly
          ? const SizedBox.shrink()
          : IconButton(
              tooltip: 'Write the message again',
              padding: EdgeInsets.zero,
              iconSize: 16,
              onPressed: draft.included
                  ? () => unawaited(draft.writeMessage())
                  : null,
              icon: const Icon(Icons.auto_awesome_rounded),
            ),
  };

  Widget _messageField() => TextField(
    controller: draft.messageController,
    enabled: _messageEditable,
    minLines: 1,
    maxLines: 8,
    textCapitalization: TextCapitalization.sentences,
    style: EText.body.medium,
    decoration: EInput.filled(
      hintText: draft.phase == RepoCommitPhase.writingMessage
          ? 'Writing a message'
          : 'Commit message',
      fillColor: EColors.surfaceInset,
    ),
  );
}
