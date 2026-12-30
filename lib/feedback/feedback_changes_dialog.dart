import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../code/dart_contract_types.dart';
import '../commit/diff_file_expansion.dart';
import '../commit/file_diff.dart';
import '../commit/file_diff_card.dart';
import 'feedback_changes.dart';
import 'feedback_reading.dart';
import 'inbox_style.dart';

/// The code a piece of feedback put on main: its files by repo beside their
/// diffs, or on a narrow screen the diffs under a heading for each repo.
Future<void> showFeedbackChangesDialog(
  BuildContext context, {
  required String feedbackId,
  required FeedbackChangeCounts changeCounts,
  required FeedbackService service,
}) => showDialog<void>(
  context: context,
  builder: (_) => _FeedbackChangesDialog(
    feedbackId: feedbackId,
    changeCounts: changeCounts,
    service: service,
  ),
);

class const _FeedbackChangesDialog({
  required final String feedbackId,
  required final FeedbackChangeCounts changeCounts,
  required final FeedbackService service,
}) extends StatefulWidget {
  @override
  State<_FeedbackChangesDialog> createState() => _FeedbackChangesDialogState();
}

class _FeedbackChangesDialogState() extends State<_FeedbackChangesDialog> {
  late Future<FeedbackChanges> _changes = _fetchChanges();

  Future<FeedbackChanges> _fetchChanges() =>
      widget.service.fetchChanges(widget.feedbackId)..ignore();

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

  Widget _headingAndDiffs({required bool compact}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _heading(),
      const Divider(height: 1, color: EColors.border),
      Expanded(
        child: FutureBuilder(
          future: _changes,
          builder: (context, fetch) {
            if (fetch.hasError) return _fetchFailed();
            final FeedbackChanges? changes = fetch.data;
            if (changes == null) {
              return const Center(child: CircularProgressIndicator());
            }
            return _ChangedFiles(changes: changes, compact: compact);
          },
        ),
      ),
    ],
  );

  Widget _heading() => Padding(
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
            spacing: ELayout.spaceXs,
            children: [
              Text('Changes for this feedback', style: EText.sectionTitle),
              Wrap(
                spacing: ELayout.spaceMd,
                children: [
                  Text(
                    widget.changeCounts.commitsAndRepos,
                    style: InboxText.meta,
                  ),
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

  late final Map<FileDiff, GlobalKey> _cardKeys = {
    for (final repo in widget.changes.repos)
      for (final file in repo.files) file: GlobalKey(),
  };

  /// Made once: a card given a new file forgets that all of it was asked for.
  late final Map<FileDiff, FileDiff> _excerpts = {
    for (final file in _cardKeys.keys)
      file: file.excerpt(maxLines: _linesShownAtFirst, withImage: false),
  };

  late FileDiff? _selectedFile = _cardKeys.keys.firstOrNull;

  @override
  void dispose() {
    for (final expansion in _expansions.values) {
      expansion.dispose();
    }
    super.dispose();
  }

  void _showFile(RepoFeedbackChanges repo, FileDiff file) {
    setState(() => _selectedFile = file);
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
        SizedBox(width: ELayout.typeSize(270), child: _fileList()),
        const VerticalDivider(width: 1, color: EColors.border),
        Expanded(child: _diffs(repoHeadings: false)),
      ],
    );
  }

  Widget _fileList() => ListView(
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
        for (final file in repo.files) _fileRow(repo, file),
      ],
    ],
  );

  Widget _repoHeading(RepoFeedbackChanges repo) =>
      Text(repo.name.toUpperCase(), style: InboxText.sectionLabel);

  Widget _fileRow(RepoFeedbackChanges repo, FileDiff file) => Material(
    color: file == _selectedFile ? EColors.accentSoft : Colors.transparent,
    child: InkWell(
      onTap: () => _showFile(repo, file),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: ELayout.spaceMd,
          vertical: ELayout.spaceXs + 2,
        ),
        child: Row(
          spacing: ELayout.spaceSm,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.url.basename(file.path), style: InboxText.rowTitle),
                  if (p.url.dirname(file.path) != '.')
                    Text(p.url.dirname(file.path), style: InboxText.meta),
                ],
              ),
            ),
            ChangedLineCounts(added: file.added, removed: file.removed),
          ],
        ),
      ),
    ),
  );

  /// Not a lazy list: a file picked in the list must have a card to scroll to.
  Widget _diffs({required bool repoHeadings}) => SingleChildScrollView(
    padding: const EdgeInsets.all(ELayout.spaceMd),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ELayout.spaceSm,
      children: [
        for (final repo in widget.changes.repos) ...[
          if (repoHeadings) _repoHeading(repo),
          for (final file in repo.files) _diffCard(repo, file),
        ],
      ],
    ),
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
