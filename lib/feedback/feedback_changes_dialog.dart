import 'dart:async';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../code/dart_contract_types.dart';
import '../commit/diff_file_expansion.dart';
import '../commit/file_diff.dart';
import '../commit/file_diff_card.dart';
import '../commit/landed_repo.dart';
import '../projects/source_repos.dart';
import '../projects/workbench_project.dart';
import 'changed_file_tree.dart';
import 'changed_folder.dart';
import 'changed_pictures_shelf.dart';
import 'feedback_changes.dart';
import 'feedback_reading.dart';
import 'inbox_style.dart';
import 'landed_commits_panel.dart';
import 'landed_header_button.dart';
import 'landed_repo_panel.dart';

/// The code of a piece of feedback: its changed pictures, then the diffs of the
/// other files, beside a tree of all of them by repo, or on a narrow screen
/// under a heading for each repo. The heading opens its commits and how each repo stands.
Future<void> showFeedbackChangesDialog(
  BuildContext context, {
  required String feedbackId,
  required FeedbackChangeCounts changeCounts,
  required FeedbackService service,
  required SourceRepos sourceRepos,
  required Future<List<WorkbenchProject>> Function() listProjects,
}) => showDialog<void>(
  context: context,
  builder: (_) => _FeedbackChangesDialog(
    feedbackId: feedbackId,
    changeCounts: changeCounts,
    service: service,
    sourceRepos: sourceRepos,
    listProjects: listProjects,
  ),
);

class const _FeedbackChangesDialog({
  required final String feedbackId,
  required final FeedbackChangeCounts changeCounts,
  required final FeedbackService service,
  required final SourceRepos sourceRepos,
  required final Future<List<WorkbenchProject>> Function() listProjects,
}) extends StatefulWidget {
  @override
  State<_FeedbackChangesDialog> createState() => _FeedbackChangesDialogState();
}

class _FeedbackChangesDialogState() extends State<_FeedbackChangesDialog> {
  late Future<FeedbackChanges> _changes = _fetchChanges();

  /// Asked once for each repo of [_changes], by repo name.
  Map<String, Future<LandedRepo>> _reposByName = const {};

  Future<FeedbackChanges> _fetchChanges() async {
    final FeedbackChanges changes = await widget.service.fetchChanges(
      widget.feedbackId,
    );
    _reposByName = {
      for (final repo in changes.repos)
        repo.name: widget.sourceRepos.landedRepo(repo.path, repo.runs)
          ..ignore(),
    };
    return changes;
  }

  @override
  Widget build(BuildContext context) {
    if (EWidthClass.of(context).isCompact) {
      return Dialog.fullscreen(
        backgroundColor: EColors.surface,
        child: SafeArea(child: _headingAndDiffs(compact: true)),
      );
    }
    return Dialog(
      backgroundColor: EColors.surface,
      insetPadding: const EdgeInsets.all(ELayout.spaceXl),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: ELayout.borderRadiusMd,
        side: const BorderSide(color: EColors.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1200),
        child: SizedBox.expand(child: _headingAndDiffs(compact: false)),
      ),
    );
  }

  Widget _headingAndDiffs({required bool compact}) => FutureBuilder(
    future: _changes,
    builder: (context, fetch) {
      final bool isFetched =
          fetch.connectionState == ConnectionState.done && !fetch.hasError;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(isFetched: isFetched),
          const Divider(height: 1, color: EColors.border),
          Expanded(
            child: switch (fetch) {
              AsyncSnapshot(hasError: true) => _fetchFailed(),
              AsyncSnapshot(data: final FeedbackChanges changes)
                  when isFetched =>
                _ChangedFiles(
                  changes: changes,
                  compact: compact,
                  sourceRepos: widget.sourceRepos,
                ),
              _ => const Center(child: CircularProgressIndicator()),
            },
          ),
        ],
      );
    },
  );

  Widget _heading({required bool isFetched}) => Padding(
    padding: const EdgeInsets.fromLTRB(
      ELayout.spaceLg,
      ELayout.spaceMd,
      ELayout.spaceSm,
      ELayout.spaceMd,
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: ELayout.spaceSm,
            children: [
              Text('Changes for this feedback', style: EText.sectionTitle),
              Wrap(
                spacing: ELayout.spaceSm,
                runSpacing: ELayout.spaceSm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (isFetched) ...[
                    if (widget.changeCounts.commitCount > 0)
                      _commitsButton()
                    else
                      Text('Not on main yet', style: InboxText.meta),
                    for (final repoName in _reposByName.keys)
                      _repoButton(repoName),
                  ],
                  ChangedLineCounts(
                    added: widget.changeCounts.added,
                    removed: widget.changeCounts.removed,
                  ),
                ],
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Close',
          visualDensity: VisualDensity.compact,
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close),
        ),
      ],
    ),
  );

  Widget _commitsButton() => LandedHeaderButton(
    icon: Icons.commit,
    label: widget.changeCounts.commitCount == 1
        ? '1 commit'
        : '${widget.changeCounts.commitCount} commits',
    panelWidth: 420,
    panel: LandedCommitsPanel(reposByName: _reposByName),
  );

  Widget _repoButton(String repoName) => LandedHeaderButton(
    icon: Icons.folder_special_outlined,
    label: repoName,
    panelWidth: 360,
    panel: LandedRepoPanel(
      repoName: repoName,
      repoRead: _reposByName[repoName]!,
      sourceRepos: widget.sourceRepos,
      listProjects: widget.listProjects,
    ),
  );

  Widget _fetchFailed() => EEmptyState(
    icon: Icons.cloud_off_rounded,
    title: 'The changes could not be read',
    message: 'The feedback service did not send them.',
    action: TextButton(
      style: inboxButtonStyle(),
      onPressed: () => setState(() {
        _changes = _fetchChanges();
      }),
      child: const Text('Retry'),
    ),
  );
}

class const _ChangedFiles({
  required final FeedbackChanges changes,
  required final bool compact,
  required final SourceRepos sourceRepos,
}) extends StatefulWidget {
  @override
  State<_ChangedFiles> createState() => _ChangedFilesState();
}

class _ChangedFilesState() extends State<_ChangedFiles> {
  /// Past this many lines a file is cut short until asked for, since every
  /// line of an open card is laid out at once.
  static const _linesShownAtFirst = 600;

  /// One per repo, since two repos can each have a file of the same path.
  late final Map<RepoFeedbackChanges, DiffFileExpansion> _expansions = {
    for (final repo in widget.changes.repos) repo: DiffFileExpansion(),
  };

  late final Map<RepoFeedbackChanges, ChangedFolder> _folders = {
    for (final repo in widget.changes.repos)
      repo: ChangedFolder.holding(repo.files),
  };

  /// In the order the tree lists them.
  late final Map<FileDiff, ChangedPicture> _pictures = {
    for (final repo in widget.changes.repos)
      for (final file in _folders[repo]!.filesInTreeOrder)
        if (file.imageChange != null)
          file: ChangedPicture(
            file: file,
            repoName: widget.changes.repos.length > 1 ? repo.name : null,
            readImage: (blobs) =>
                widget.sourceRepos.landedImage(repo.path, blobs),
          ),
  };

  /// The files shown as diffs, in the order the tree lists them.
  late final Map<RepoFeedbackChanges, List<FileDiff>> _diffedFiles = {
    for (final repo in widget.changes.repos)
      repo: [
        for (final file in _folders[repo]!.filesInTreeOrder)
          if (!_pictures.containsKey(file)) file,
      ],
  };

  late final Map<FileDiff, GlobalKey> _cardKeys = {
    for (final files in _diffedFiles.values)
      for (final file in files) file: GlobalKey(),
  };

  /// Made once: a card given a new file forgets that all of it was asked for.
  late final Map<FileDiff, FileDiff> _excerpts = {
    for (final file in _cardKeys.keys)
      file: file.excerpt(maxLines: _linesShownAtFirst, withImage: false),
  };

  late FileDiff? _selectedFile =
      _folders.values.firstOrNull?.filesInTreeOrder.firstOrNull;

  @override
  void dispose() {
    for (final expansion in _expansions.values) {
      expansion.dispose();
    }
    super.dispose();
  }

  void _showFile(RepoFeedbackChanges repo, FileDiff file) {
    setState(() => _selectedFile = file);
    if (_pictures[file] case final picture?) {
      unawaited(picture.showCompareDialog(context));
      return;
    }
    _expansions[repo]!.expand(file.path);
    // Once the opened card has its height.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final BuildContext? card = _cardKeys[file]!.currentContext;
      if (card == null || !card.mounted) return;
      Scrollable.ensureVisible(card, duration: Durations.medium1);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.compact) return _diffs(repoHeadings: true);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: ELayout.typeSize(290), child: _fileTree()),
        const VerticalDivider(width: 1, color: EColors.border),
        Expanded(child: _diffs(repoHeadings: false)),
      ],
    );
  }

  Widget _fileTree() => ListView(
    padding: const EdgeInsets.symmetric(vertical: ELayout.spaceSm),
    children: [
      for (final repo in widget.changes.repos) ...[
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ELayout.spaceMd,
            vertical: ELayout.spaceSm,
          ),
          child: _repoHeading(repo),
        ),
        ChangedFileTree(
          repoFolder: _folders[repo]!,
          selectedFile: _selectedFile,
          onFileSelected: (file) => _showFile(repo, file),
        ),
      ],
    ],
  );

  Widget _repoHeading(RepoFeedbackChanges repo) =>
      Text(repo.name, style: InboxText.sectionLabel);

  /// The cards are not a lazy list: a file picked in the tree must have one to
  /// scroll to. Nor are they in a [SliverMainAxisGroup], inside which
  /// [Scrollable.ensureVisible] does not find its way.
  Widget _diffs({required bool repoHeadings}) => CustomScrollView(
    slivers: [
      if (_pictures.isNotEmpty)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            ELayout.spaceMd,
            ELayout.spaceMd,
            ELayout.spaceMd,
            0,
          ),
          sliver: ChangedPicturesShelf(pictures: _pictures.values.toList()),
        ),
      SliverPadding(
        padding: const EdgeInsets.all(ELayout.spaceMd),
        sliver: SliverToBoxAdapter(
          child: _diffCards(repoHeadings: repoHeadings),
        ),
      ),
    ],
  );

  Widget _diffCards({required bool repoHeadings}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: ELayout.spaceSm,
    children: [
      if (_pictures.isNotEmpty && _cardKeys.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: ELayout.spaceSm),
          child: Text('Code', style: EText.sectionTitle),
        ),
      for (final repo in widget.changes.repos)
        if (_diffedFiles[repo]!.isNotEmpty) ...[
          if (repoHeadings) _repoHeading(repo),
          for (final file in _diffedFiles[repo]!) _diffCard(repo, file),
        ],
    ],
  );

  Widget _diffCard(RepoFeedbackChanges repo, FileDiff file) => FileDiffCard(
    key: _cardKeys[file],
    file: _excerpts[file]!,
    readWholeFile: (_) async => file,
    fileCount: widget.changes.fileCount,
    expansion: _expansions[repo]!,
    contractTypes: const DartContractTypes(),
  );
}
