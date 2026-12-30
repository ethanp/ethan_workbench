import 'dart:async';
import 'dart:math' as math;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/workbench_action_accents.dart';
import '../code/dart_contract_types.dart';
import 'commit_composer.dart';
import 'commit_diff_pane.dart';
import 'diff_file_expansion.dart';
import 'git_commit_notice.dart';
import 'repo_working_tree.dart';
import 'uncommitted_change_counts.dart';
import 'uncommitted_changes.dart';
import 'uncommitted_file_diff.dart';

/// One repo's uncommitted diff over a message to commit it with. Closes
/// itself once the commit, and its push where there is a remote, are through.
class const CommitScreen({required final RepoWorkingTree workingTree})
    extends StatefulWidget {
  @override
  State<CommitScreen> createState() => _CommitScreenState();
}

class _CommitScreenState() extends State<CommitScreen> {
  final _messageController = TextEditingController();
  final _diffFileExpansion = DiffFileExpansion();
  final _notices = <GitCommitNotice>[];

  /// Null until first read.
  UncommittedChanges? _changes;
  var _loading = true;
  var _running = false;
  var _commitCompleted = false;
  String? _errorMessage;

  bool get _hasPushRemote => _changes?.hasPushRemote ?? false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadWorkingTree());
  }

  @override
  void dispose() {
    _diffFileExpansion.dispose();
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _loadWorkingTree() async {
    setState(() {
      _loading = true;
      _errorMessage = null;
    });
    try {
      final UncommittedChanges changes = await widget.workingTree.readChanges();
      if (!mounted) return;
      setState(() {
        _changes = changes;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _submit() async {
    final UncommittedChanges? reviewed = _changes;
    if (_running || reviewed == null) return;
    setState(() => _running = true);
    try {
      if (_commitCompleted) {
        await widget.workingTree.pushCommitted(onNotice: _appendNotice);
      } else {
        await widget.workingTree.commitAll(
          message: _messageController.text,
          reviewed: reviewed,
          onNotice: _appendNotice,
        );
      }
      if (!mounted) return;
      // Still mounted while a manual back animates out; popping then would
      // close the screen underneath.
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.of(context).pop();
      }
    } on RepoCommitFailed catch (error) {
      if (!mounted) return;
      _appendNotice(GitCommitNotice.danger(error.message));
      switch (error.kind) {
        case RepoCommitFailureKind.nothingCommitted:
          break;
        case RepoCommitFailureKind.committedNotPushed:
          _commitCompleted = true;
        case RepoCommitFailureKind.reviewOutdated ||
            RepoCommitFailureKind.outcomeUnknown:
          await _loadWorkingTree();
      }
      if (!mounted) return;
      setState(() => _running = false);
    } catch (error) {
      if (!mounted) return;
      _appendNotice(GitCommitNotice.danger(error.toString()));
      setState(() => _running = false);
    }
  }

  void _appendNotice(GitCommitNotice notice) {
    if (!mounted) return;
    setState(() => _notices.add(notice));
  }

  String get _actionLabel {
    if (_running) {
      if (_commitCompleted) return 'Pushing';
      return _hasPushRemote ? 'Commit & push' : 'Commit';
    }
    if (_commitCompleted && _hasPushRemote) return 'Push';
    return _hasPushRemote ? 'Commit & push' : 'Commit';
  }

  bool get _actionEnabled {
    if (_running) return false;
    if (_commitCompleted && _hasPushRemote) return true;
    if (_loading || (_changes?.counts.isClean ?? true)) return false;
    return _messageController.text.trim().isNotEmpty;
  }

  bool get _messageEnabled => !_running && !_commitCompleted;

  String get _headerSubtitle {
    if (_loading) return 'Loading diffs…';
    if (_commitCompleted) return UncommittedChangeCounts.clean.caption;
    return _changes?.counts.caption ?? 'Could not read changes';
  }

  /// None once committed: only the push is left.
  List<UncommittedFileDiff> get _files =>
      _commitCompleted ? const [] : _changes?.files ?? const [];

  @override
  Widget build(BuildContext context) {
    return EScaffoldShell(
      contentMaxWidth: double.infinity,
      appBar: EAppHeader(
        eyebrow: 'COMMIT',
        title: widget.workingTree.name,
        subtitle: _headerSubtitle,
        accent: WorkbenchActionAccents.commit,
        actions: [
          if (_files.isNotEmpty)
            ExpandAllDiffsAction(files: _files, expansion: _diffFileExpansion),
        ],
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading && _changes == null) {
      return const ELoadingState(message: 'Reading uncommitted changes…');
    }
    if (_errorMessage != null) {
      return EEmptyState(
        icon: Icons.error_outline_rounded,
        title: 'Could not read changes',
        message: _errorMessage!,
        action: FilledButton(
          onPressed: () => unawaited(_loadWorkingTree()),
          child: const Text('Retry'),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: CommitDiffPane(
                diff: widget.workingTree,
                files: _files,
                expansion: _diffFileExpansion,
                contractTypes:
                    _changes?.contractTypes ?? const DartContractTypes(),
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: _composerMaxHeight(constraints.maxHeight),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  ELayout.spaceLg,
                  0,
                  ELayout.spaceLg,
                  ELayout.spaceLg,
                ),
                child: _composer(),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _composer() {
    return CommitComposer(
      unfinishedAgents: widget.workingTree.unfinishedAgents,
      messageController: _messageController,
      notices: _notices,
      actionLabel: _actionLabel,
      actionEnabled: _actionEnabled,
      messageEnabled: _messageEnabled,
      running: _running,
      onSubmit: _actionEnabled ? () => unawaited(_submit()) : null,
      onMessageChanged: (_) => setState(() {}),
    );
  }

  double _composerMaxHeight(double bodyHeight) {
    final double pinnedComposer = _messageEnabled
        ? _WorkingTreeConfirmationRoom.draftComposerHeight
        : _WorkingTreeConfirmationRoom.committedComposerHeight;
    final double confirmationRoom = bodyHeight - pinnedComposer;
    if (confirmationRoom > _WorkingTreeConfirmationRoom.preferredHeight) {
      return bodyHeight - _WorkingTreeConfirmationRoom.preferredHeight;
    }
    return math.min(
      bodyHeight,
      math.max(
        pinnedComposer,
        bodyHeight - _WorkingTreeConfirmationRoom.heightWhenTheBodyIsShort,
      ),
    );
  }
}

abstract final class _WorkingTreeConfirmationRoom() {
  static const preferredHeight = 280.0;
  static const heightWhenTheBodyIsShort = 160.0;
  static const committedComposerHeight = 220.0;
  static const draftComposerHeight = 280.0;
}
