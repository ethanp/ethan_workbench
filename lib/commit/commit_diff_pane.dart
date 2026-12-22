import 'dart:typed_data';

import 'package:ethan_utils/ethan_utils.dart';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'diff_file_expansion.dart';
import 'uncommitted_file_diff.dart';

class const CommitDiffPane({
  required final List<UncommittedFileDiff> files,
  required final DiffFileExpansion expansion,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    if (files.isEmpty) {
      return const EEmptyState(
        icon: Icons.check_circle_outline_rounded,
        title: 'Working tree is clean',
        message: 'No local uncommitted changes.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        ELayout.spaceLg,
        ELayout.spaceSm,
        ELayout.spaceLg,
        ELayout.spaceMd,
      ),
      itemCount: files.length,
      separatorBuilder: (context, index) => ELayout.vSpace.sm,
      itemBuilder: (context, index) => _FileDiffCard(
        file: files[index],
        fileCount: files.length,
        expansion: expansion,
      ),
    );
  }
}

/// Header action that opens every file card, or closes them all once every
/// one is open.
class const ExpandAllDiffsAction({
  required final List<UncommittedFileDiff> files,
  required final DiffFileExpansion expansion,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: expansion,
      builder: (context, _) {
        final allExpanded = expansion.areAllExpanded(files);
        return TextButton(
          onPressed: () => expansion.setAllExpanded(!allExpanded),
          child: Text(allExpanded ? 'Collapse all' : 'Expand all'),
        );
      },
    );
  }
}

class const _FileDiffCard({
  required final UncommittedFileDiff file,
  required final int fileCount,
  required final DiffFileExpansion expansion,
}) extends StatelessWidget {
  bool get _expanded => expansion.isExpanded(file, fileCount: fileCount);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: expansion,
      builder: (context, _) => ESurface(
        kind: ESurfaceKind.inset,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [_fileHeader(), if (_expanded) _fileBody()],
        ),
      ),
    );
  }

  Widget _fileHeader() {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => expansion.toggle(file, fileCount: fileCount),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ELayout.spaceMd,
            vertical: ELayout.spaceSm + 2,
          ),
          child: Row(
            children: [
              Icon(
                _expanded
                    ? Icons.expand_more_rounded
                    : Icons.chevron_right_rounded,
                size: 18,
                color: EColors.textMuted,
              ),
              ELayout.hSpace.xs,
              Expanded(
                child: Text(
                  file.path,
                  style: EText.monoEmphasis.copyWith(
                    color: EColors.textPrimary,
                    fontSize: ELayout.typeSize(13),
                  ),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              ),
              ELayout.hSpace.sm,
              _statCaption(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statCaption() {
    if (!file.isBinary && file.hasLineEdits) {
      return Text.rich(
        TextSpan(
          style: EText.label.small.tertiary,
          children: [
            TextSpan(
              text: '+${file.added}',
              style: TextStyle(color: DiffLineKind.insertion.foreground),
            ),
            const TextSpan(text: ' / '),
            TextSpan(
              text: '-${file.removed}',
              style: TextStyle(color: DiffLineKind.deletion.foreground),
            ),
          ],
        ),
      );
    }
    return Text(file.statCaption, style: EText.caption);
  }

  Widget _fileBody() {
    final image = file.image;
    if (image != null) return _imageDiff(image);
    if (file.isBinary) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          ELayout.spaceLg,
          0,
          ELayout.spaceMd,
          ELayout.spaceMd,
        ),
        child: Text('Binary file', style: EText.caption),
      );
    }
    if (file.lines.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          ELayout.spaceLg,
          0,
          ELayout.spaceMd,
          ELayout.spaceMd,
        ),
        child: Text('No textual diff', style: EText.caption),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ELayout.spaceMd,
        0,
        ELayout.spaceMd,
        ELayout.spaceMd,
      ),
      child: ESelectableLines(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: file.lines.mapL(_diffLine),
        ),
      ),
    );
  }

  Widget _imageDiff(UncommittedImagePreview image) {
    final before = image.before;
    final after = image.after;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ELayout.spaceLg,
        0,
        ELayout.spaceMd,
        ELayout.spaceMd,
      ),
      child: before != null && after != null
          ? _beforeAfterCompare(before, after)
          : _singleImage((before ?? after)!),
    );
  }

  Widget _beforeAfterCompare(Uint8List before, Uint8List after) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: EColors.border),
        borderRadius: ELayout.borderRadiusSm,
        color: EColors.surface,
      ),
      child: SizedBox(
        height: 360,
        child: EBeforeAfterImageCompare(
          beforeBytes: before,
          afterBytes: after,
          mode: EBeforeAfterCompareMode.divider,
        ),
      ),
    );
  }

  Widget _singleImage(Uint8List bytes) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: EColors.border),
        borderRadius: ELayout.borderRadiusSm,
        color: EColors.surface,
      ),
      child: ClipRRect(
        borderRadius: ELayout.borderRadiusSm,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return Image.memory(
              bytes,
              width: constraints.maxWidth,
              fit: BoxFit.contain,
              alignment: Alignment.topLeft,
              errorBuilder: (context, error, stackTrace) {
                return Padding(
                  padding: const EdgeInsets.all(ELayout.spaceSm),
                  child: Text('Could not decode image', style: EText.caption),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _diffLine(UncommittedDiffLine line) {
    return Text(
      _prefixed(line),
      style: EText.mono.copyWith(
        color: line.kind.foreground,
        fontSize: ELayout.typeSize(12),
        height: 1.4,
      ),
    );
  }

  String _prefixed(UncommittedDiffLine line) {
    return switch (line.kind) {
      DiffLineKind.insertion => '+${line.text}',
      DiffLineKind.deletion => '-${line.text}',
      DiffLineKind.hunkHeader => line.text,
      DiffLineKind.context => ' ${line.text}',
    };
  }
}
