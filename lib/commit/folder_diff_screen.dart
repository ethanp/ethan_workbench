import 'dart:async';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/workbench_action_accents.dart';
import 'commit_diff_pane.dart';
import 'diff_file_expansion.dart';
import 'repo_working_tree.dart';
import 'uncommitted_changes.dart';

/// Uncommitted diff of one app's folder inside a shared repo, or of one
/// session's changes, which may have been committed since they were listed. Read only: the repo group's Commit commits the whole repo.
class const FolderDiffScreen({
  required final UncommittedDiff folderDiff,

  /// The one file to open with; null opens as many as the diff's size suggests.
  final String? openedFilePath,
}) extends StatefulWidget {
  @override
  State<FolderDiffScreen> createState() => _FolderDiffScreenState();
}

class _FolderDiffScreenState() extends State<FolderDiffScreen> {
  late final DiffFileExpansion _diffFileExpansion;
  UncommittedChanges? _changes;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.openedFilePath case final openedFilePath?) {
      _diffFileExpansion = DiffFileExpansion.startingCollapsed()
        ..expand(openedFilePath);
    } else {
      _diffFileExpansion = DiffFileExpansion();
    }
    unawaited(_loadFolderDiff());
  }

  Future<void> _loadFolderDiff() async {
    setState(() => _errorMessage = null);
    try {
      final UncommittedChanges changes = await widget.folderDiff.readChanges();
      if (!mounted) return;
      setState(() => _changes = changes);
    } catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.toString());
    }
  }

  @override
  void dispose() {
    _diffFileExpansion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return EScaffoldShell(
      contentMaxWidth: double.infinity,
      appBar: EAppHeader(
        eyebrow: 'DIFF',
        title: widget.folderDiff.name,
        subtitle: _changes?.counts.caption ?? 'Loading diffs…',
        accent: WorkbenchActionAccents.commit,
        actions: [
          IconButton(
            tooltip: 'Read the changes again',
            onPressed: () => unawaited(_loadFolderDiff()),
            icon: const Icon(Icons.refresh_rounded),
          ),
          if (_changes case final changes? when changes.files.isNotEmpty)
            ExpandAllDiffsAction(
              files: changes.files,
              expansion: _diffFileExpansion,
            ),
        ],
      ),
      body: _body(),
    );
  }

  Widget _body() {
    final String? errorMessage = _errorMessage;
    if (errorMessage != null) {
      return EEmptyState(
        icon: Icons.error_outline_rounded,
        title: 'Could not read changes',
        message: errorMessage,
        action: FilledButton(
          onPressed: () => unawaited(_loadFolderDiff()),
          child: const Text('Retry'),
        ),
      );
    }
    final UncommittedChanges? changes = _changes;
    if (changes == null) {
      return const ELoadingState(message: 'Reading changes…');
    }
    if (changes.files.isEmpty) {
      return const EEmptyState(
        icon: Icons.check_circle_outline_rounded,
        title: 'Nothing left uncommitted',
        message: 'Changes listed here earlier have since been committed.',
      );
    }
    return CommitDiffPane(
      diff: widget.folderDiff,
      files: changes.files,
      expansion: _diffFileExpansion,
      contractTypes: changes.contractTypes,
    );
  }
}
