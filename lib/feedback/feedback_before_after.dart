import 'dart:typed_data';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../commit/file_diff_card.dart';
import '../projects/source_repos.dart';
import '../projects/workbench_project.dart';
import 'feedback_changes_dialog.dart';
import 'feedback_reading.dart';
import 'inbox_style.dart';
import 'received_feedback.dart';

/// The pictures of a fix: what was wrong and the same view afterwards. Each is
/// fetched when first read, and kept.
class FeedbackBeforeAfter._({
  required final ReceivedFeedback feedback,
  required final FeedbackService service,
  required final void Function() onFetchFailed,
}) {
  Future<Uint8List> _fetched(Future<Uint8List> png) =>
      png..then((_) {}, onError: (Object _) => onFetchFailed()).ignore();

  /// The fix's own picture of the problem, else the screenshot it was sent with.
  late final Future<Uint8List>? before = feedback.hasBeforeScreenshot
      ? _fetched(service.fetchBeforeScreenshot(feedback.id))
      : feedback.hasScreenshot
      ? _fetched(service.fetchScreenshot(feedback.id))
      : null;

  late final Future<Uint8List>? after = feedback.hasAfterScreenshot
      ? _fetched(service.fetchAfterScreenshot(feedback.id))
      : null;

  String get label {
    if (!feedback.hasAfterScreenshot) return 'Before';
    return feedback.hasBeforeScreenshot || feedback.hasScreenshot
        ? 'Before / after'
        : 'After';
  }
}

/// Each fix's pictures, kept across a screen's polls so they are fetched once.
class FeedbackBeforeAfters(final FeedbackService service) {
  final Map<Object, FeedbackBeforeAfter> _kept = {};

  /// Null when the session that fixed it pictured nothing.
  FeedbackBeforeAfter? of(ReceivedFeedback feedback) {
    if (!feedback.hasBeforeScreenshot && !feedback.hasAfterScreenshot) {
      return null;
    }
    final key = (
      feedback.id,
      feedback.resolvedAt,
      feedback.hasBeforeScreenshot,
      feedback.hasAfterScreenshot,
    );
    return _kept[key] ??= FeedbackBeforeAfter._(
      feedback: feedback,
      service: service,
      // A failed fetch is forgotten, to be tried again.
      onFetchFailed: () => _kept.remove(key),
    );
  }
}

/// A heading's two ways into a fix: the size of its diff, which opens it, and
/// its pictures compared. Each shows only when there is one.
class const FeedbackFixButtons({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,
  required final FeedbackBeforeAfter? beforeAfter,

  /// Where [showFeedbackChangesDialog] reads the repos the diff is in.
  required final SourceRepos sourceRepos,
  required final Future<List<WorkbenchProject>> Function() listProjects,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: ELayout.spaceSm,
    runSpacing: ELayout.spaceXs,
    children: [
      if (feedback.changeCounts case final changeCounts?)
        TextButton.icon(
          style: inboxButtonStyle(),
          onPressed: () => showFeedbackChangesDialog(
            context,
            feedbackId: feedback.id,
            changeCounts: changeCounts,
            service: service,
            sourceRepos: sourceRepos,
            listProjects: listProjects,
          ),
          icon: const Icon(Icons.difference_outlined),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: ELayout.spaceSm,
            children: [
              const Text('Changes'),
              ChangedLineCounts(
                added: changeCounts.added,
                removed: changeCounts.removed,
              ),
            ],
          ),
        ),
      if (beforeAfter case final beforeAfter?)
        TextButton.icon(
          style: inboxButtonStyle(),
          onPressed: () =>
              showFeedbackBeforeAfterDialog(context, beforeAfter: beforeAfter),
          icon: const Icon(Icons.compare),
          label: Text(beforeAfter.label),
        ),
    ],
  );
}

/// The two pictures in miniature, the fixed one outlined green. Selecting them
/// is how a row of the list opens the comparison.
class const FeedbackBeforeAfterThumbnails({
  super.key,
  required final FeedbackBeforeAfter beforeAfter,
  required final VoidCallback onSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Tooltip(
    message: beforeAfter.label,
    child: InkWell(
      onTap: onSelected,
      borderRadius: ELayout.borderRadiusSm,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: ELayout.spaceXs,
          children: [
            if (beforeAfter.before case final before?)
              _miniature(before, outline: EColors.textMuted),
            if (beforeAfter.after case final after?)
              _miniature(after, outline: EColors.success),
          ],
        ),
      ),
    ),
  );

  Widget _miniature(Future<Uint8List> png, {required Color outline}) {
    final Size size = Size(ELayout.typeSize(15), ELayout.typeSize(20));
    return Container(
      width: size.width,
      height: size.height,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        color: EColors.surfaceRaised,
        borderRadius: BorderRadius.all(Radius.circular(3)),
      ),
      foregroundDecoration: BoxDecoration(
        border: Border.all(color: outline),
        borderRadius: const BorderRadius.all(Radius.circular(3)),
      ),
      child: FutureBuilder(
        future: png,
        builder: (context, fetch) => switch (fetch.data) {
          null => const SizedBox(),
          final bytes => Image.memory(
            bytes,
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            filterQuality: FilterQuality.medium,
          ),
        },
      ),
    );
  }
}

/// The fix's pictures as large as the window: compared when there are two.
Future<void> showFeedbackBeforeAfterDialog(
  BuildContext context, {
  required FeedbackBeforeAfter beforeAfter,
}) => showDialog<void>(
  context: context,
  builder: (context) => Dialog.fullscreen(
    backgroundColor: EColors.surface,
    child: SafeArea(child: _BeforeAfterScreen(beforeAfter: beforeAfter)),
  ),
);

class const _BeforeAfterScreen({required final FeedbackBeforeAfter beforeAfter})
    extends StatefulWidget {
  @override
  State<_BeforeAfterScreen> createState() => _BeforeAfterScreenState();
}

class _BeforeAfterScreenState() extends State<_BeforeAfterScreen> {
  /// Before first, without the one there is none of.
  late final Future<List<Uint8List>> _pictures = Future.wait([
    ?widget.beforeAfter.before,
    ?widget.beforeAfter.after,
  ])..ignore();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(ELayout.spaceMd),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(widget.beforeAfter.label, style: EText.sectionTitle),
            ),
            IconButton(
              tooltip: 'Close',
              visualDensity: VisualDensity.compact,
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        ELayout.vSpace.sm,
        Expanded(
          child: FutureBuilder(
            future: _pictures,
            builder: (context, fetch) {
              if (fetch.hasError) {
                return Center(
                  child: Text(
                    'The pictures could not be read.',
                    style: InboxText.detail,
                  ),
                );
              }
              return switch (fetch.data) {
                null => const Center(child: CircularProgressIndicator()),
                [final before, final after] => EBeforeAfterImageCompare(
                  beforeBytes: before,
                  afterBytes: after,
                  mode: EBeforeAfterCompareMode.sideBySide,
                ),
                final single => InteractiveViewer(
                  maxScale: 8,
                  child: Image.memory(single.single),
                ),
              };
            },
          ),
        ),
      ],
    ),
  );
}
