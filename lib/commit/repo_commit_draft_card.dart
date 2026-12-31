import 'dart:async';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../agents/unfinished_agents_note.dart';
import 'file_diff_card.dart';
import 'git_commit_notice.dart';
import 'repo_commit_draft.dart';
import 'uncommitted_changes.dart';
import 'git_commit_notice_colors.dart';

/// One repo in the Commit all dialog: a tick to include it, its change
/// counts and whether it pushes, its message, the changes behind the message,
/// and how its commit is going.
class const RepoCommitDraftCard({required final RepoCommitDraft draft})
    extends StatelessWidget {
  static const _controlSize = 24.0;

  bool get _reviewing => draft.phase == RepoCommitPhase.reviewing;

  bool get _messageEditable =>
      _reviewing && draft.included && !draft.awaitsPushOnly;

  @override
  Widget build(BuildContext context) {
    final GitCommitNotice? notice = draft.notice;
    final UncommittedChanges? changes = draft.changes;
    return Opacity(
      opacity: draft.included ? 1 : 0.5,
      child: ESurface(
        kind: ESurfaceKind.panel,
        padding: const EdgeInsets.all(ELayout.spaceSm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _repoAndControls(compact: EWidthClass.of(context).isCompact),
            if (draft.workingTree.unfinishedAgents.isNotEmpty) ...[
              ELayout.vSpace.xs,
              UnfinishedAgentsWarning(
                unfinishedAgents: draft.workingTree.unfinishedAgents,
              ),
            ],
            ELayout.vSpace.xs,
            _messageField(),
            // Once committed, these files are no longer uncommitted.
            if (changes != null &&
                changes.files.isNotEmpty &&
                !draft.awaitsPushOnly &&
                draft.phase != RepoCommitPhase.finished) ...[
              ELayout.vSpace.xs,
              _changesToggle(changes),
              if (draft.changesShown) ..._changedFiles(changes),
            ],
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

  Widget _changesToggle(UncommittedChanges changes) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      onPressed: draft.toggleChangesShown,
      icon: Icon(
        draft.changesShown
            ? Icons.expand_more_rounded
            : Icons.chevron_right_rounded,
        size: 18,
      ),
      label: Text(
        '${draft.changesShown ? 'Hide' : 'Show'} changes · '
        '${changes.files.length} '
        '${changes.files.length == 1 ? 'file' : 'files'}',
      ),
    ),
  );

  List<Widget> _changedFiles(UncommittedChanges changes) => [
    for (final file in changes.files) ...[
      ELayout.vSpace.xs,
      FileDiffCard(
        readWholeFile: draft.workingTree.readWholeFile,
        file: file,
        fileCount: changes.files.length,
        expansion: draft.fileExpansion,
        contractTypes: changes.contractTypes,
      ),
    ],
  ];

  Widget _repoAndControls({required bool compact}) => Row(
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
            text: draft.workingTree.name,
            style: EText.body.medium.copyWith(fontWeight: FontWeight.w600),
            children: [
              if (draft.changes case final changes?)
                TextSpan(
                  text:
                      '${compact ? '\n' : '   '}${changes.counts.caption} · '
                      '${changes.hasPushRemote ? 'pushes' : 'no remote, commit only'}',
                  style: EText.body.small.copyWith(color: EColors.textMuted),
                ),
            ],
          ),
          maxLines: compact ? 2 : 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      ELayout.hSpace.sm,
      SizedBox.square(dimension: _controlSize, child: _rewriteOrProgress()),
    ],
  );

  Widget _rewriteOrProgress() => switch (draft.phase) {
    RepoCommitPhase.writingMessage || RepoCommitPhase.running => const Icon(
      Icons.hourglass_empty_rounded,
      size: 18,
      color: EColors.textMuted,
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
