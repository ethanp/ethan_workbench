import 'dart:async';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/workbench_action_accents.dart';
import 'commit_message_writer.dart';
import 'repo_commit_draft.dart';
import 'repo_commit_draft_card.dart';

/// Every changed repo with a drafted commit message to edit, then one button
/// that commits them all and pushes those with a remote. Closes itself once
/// every ticked repo is through; a failure keeps it open for a retry.
class const CommitAllDialog({
  required final List<String> gitRoots,
  required final CommitMessageWriter messageWriter,
}) extends StatefulWidget {
  static Future<void> show(
    BuildContext context, {
    required List<String> gitRoots,
    required CommitMessageWriter messageWriter,
  }) => showDialog<void>(
    context: context,
    // A stray click outside must not throw away edited messages.
    barrierDismissible: false,
    builder: (context) =>
        CommitAllDialog(gitRoots: gitRoots, messageWriter: messageWriter),
  );

  @override
  State<CommitAllDialog> createState() => _CommitAllDialogState();
}

class _CommitAllDialogState() extends State<CommitAllDialog> {
  late final List<RepoCommitDraft> _drafts = widget.gitRoots.mapL(
    (gitRoot) =>
        RepoCommitDraft(gitRoot: gitRoot, messageWriter: widget.messageWriter),
  );
  late final Listenable _anyDraftChanged = Listenable.merge([
    ..._drafts,
    ..._drafts.map((draft) => draft.messageController),
  ]);

  @override
  void initState() {
    super.initState();
    for (final draft in _drafts) {
      unawaited(draft.writeMessage());
    }
  }

  @override
  void dispose() {
    for (final draft in _drafts) {
      draft.dispose();
    }
    super.dispose();
  }

  /// Ticked repos that still have something to commit or push.
  List<RepoCommitDraft> get _remaining => _drafts.whereL(
    (draft) => draft.included && draft.phase != RepoCommitPhase.finished,
  );

  bool get _running =>
      _drafts.any((draft) => draft.phase == RepoCommitPhase.running);

  Future<void> _commitAll() async {
    await Future.wait(
      _remaining.map((draft) => draft.commitAndPushWhereRemote()),
    );
    if (!mounted || _remaining.isNotEmpty) return;
    // Still mounted while Close animates out; popping then would close the
    // screen underneath.
    if (ModalRoute.of(context)?.isCurrent ?? false) {
      Navigator.of(context).pop();
    }
  }

  String get _commitLabel {
    final List<RepoCommitDraft> remaining = _remaining;
    if (remaining.isNotEmpty &&
        remaining.every((draft) => draft.awaitsPushOnly)) {
      return 'Push all';
    }
    final int pushCount = remaining
        .where((draft) => draft.hasPushRemote)
        .length;
    if (pushCount == 0) return 'Commit all';
    if (pushCount == remaining.length) return 'Commit & push all';
    return 'Commit all, push $pushCount';
  }

  String get _statusCaption {
    if (_running) return 'Committing';
    final int writingCount = _drafts
        .where((draft) => draft.phase == RepoCommitPhase.writingMessage)
        .length;
    if (writingCount > 0) {
      return 'Writing ${_drafts.length - writingCount + 1} of ${_drafts.length}';
    }
    final int missingCount = _remaining
        .where((draft) => !draft.isReadyToCommit)
        .length;
    if (missingCount > 0) {
      return '$missingCount without a message: write one or untick';
    }
    return '${_remaining.length} of ${_drafts.length} repos';
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: EColors.backgroundLift,
      insetPadding: const EdgeInsets.all(ELayout.spaceLg),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Padding(
          padding: const EdgeInsets.all(ELayout.spaceLg),
          child: ListenableBuilder(
            listenable: _anyDraftChanged,
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _title(),
                ELayout.vSpace.md,
                Flexible(child: _draftCards()),
                ELayout.vSpace.md,
                _statusAndActions(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _title() => Row(
    children: [
      const Icon(
        Icons.auto_awesome_rounded,
        size: 18,
        color: WorkbenchActionAccents.commit,
      ),
      ELayout.hSpace.sm,
      Text('Commit all', style: EText.title),
    ],
  );

  Widget _draftCards() => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, draft) in _drafts.indexed) ...[
          if (index > 0) ELayout.vSpace.sm,
          RepoCommitDraftCard(draft: draft),
        ],
      ],
    ),
  );

  Widget _statusAndActions() {
    final List<RepoCommitDraft> remaining = _remaining;
    final bool canCommit =
        remaining.isNotEmpty &&
        remaining.every((draft) => draft.isReadyToCommit);
    return Row(
      children: [
        Expanded(
          child: Text(
            _statusCaption,
            style: EText.body.small.copyWith(color: EColors.textMuted),
          ),
        ),
        ELayout.hSpace.sm,
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        ELayout.hSpace.sm,
        FilledButton(
          onPressed: canCommit ? () => unawaited(_commitAll()) : null,
          child: Text(_commitLabel),
        ),
      ],
    );
  }
}
