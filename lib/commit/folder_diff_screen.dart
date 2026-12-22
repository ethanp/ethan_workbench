import 'dart:async';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;

import '../ui/workbench_action_accents.dart';
import 'commit_diff_pane.dart';
import 'diff_file_expansion.dart';
import 'git_working_tree.dart';
import 'uncommitted_change_counts.dart';
import 'uncommitted_file_diff.dart';

/// Uncommitted diff of one app's folder inside a shared repo. Read only:
/// the repo group's Commit commits the whole repo.
class const FolderDiffScreen({
  required final String gitRoot,
  required final String folderPath,
  required final String appName,
}) extends StatefulWidget {
  @override
  State<FolderDiffScreen> createState() => _FolderDiffScreenState();
}

class _FolderDiffScreenState() extends State<FolderDiffScreen> {
  final _diffFileExpansion = DiffFileExpansion();
  List<UncommittedFileDiff>? _files;
  UncommittedChangeCounts? _counts;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    unawaited(_loadFolderDiff());
  }

  Future<void> _loadFolderDiff() async {
    setState(() => _errorMessage = null);
    final workingTree = GitWorkingTree.at(widget.gitRoot);
    final String withinFolder = path.relative(
      widget.folderPath,
      from: widget.gitRoot,
    );
    try {
      final List<UncommittedFileDiff> files = await workingTree.fileDiffs(
        withinFolder: withinFolder,
      );
      final UncommittedChangeCounts counts = await workingTree.changeCounts(
        withinFolder: withinFolder,
      );
      if (!mounted) return;
      setState(() {
        _files = files;
        _counts = counts;
      });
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
        title: widget.appName,
        subtitle: _counts?.caption ?? 'Loading diffs…',
        accent: WorkbenchActionAccents.commit,
        actions: [
          if (_files case final files? when files.isNotEmpty)
            ExpandAllDiffsAction(files: files, expansion: _diffFileExpansion),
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
    final List<UncommittedFileDiff>? files = _files;
    if (files == null) {
      return const ELoadingState(message: 'Reading uncommitted changes…');
    }
    return CommitDiffPane(files: files, expansion: _diffFileExpansion);
  }
}
