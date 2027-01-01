import 'dart:async';
import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../code/code_token.dart';
import '../code/dart_contract_types.dart';
import 'diff_file_expansion.dart';
import 'file_diff.dart';
import 'file_diff_highlighting.dart';

/// One changed file: its name and counts, and its diff while open.
class const FileDiffCard({
  super.key,

  /// Reads what [file] left out, when it is an excerpt.
  required final Future<FileDiff> Function(String filePath) readWholeFile,
  required final FileDiff file,
  required final int fileCount,
  required final DiffFileExpansion expansion,
  required final DartContractTypes contractTypes,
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
          children: [
            _fileHeader(compact: EWidthClass.of(context).isCompact),
            if (_expanded)
              _FileDiffContents(
                file: file,
                readWholeFile: readWholeFile,
                contractTypes: contractTypes,
              ),
          ],
        ),
      ),
    );
  }

  /// On a phone the path wraps: cut short, it would lose the file's name.
  Widget _fileHeader({required bool compact}) {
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
                  maxLines: compact ? 4 : 1,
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
      return ChangedLineCounts(added: file.added, removed: file.removed);
    }
    return Text(file.statCaption, style: EText.caption);
  }
}

/// Lines added and removed, in the colors a diff draws them in.
class const ChangedLineCounts({
  super.key,
  required final int added,
  required final int removed,

  /// The type the counts are set in; the diff's own labels by default.
  final TextStyle? style,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      style: (style ?? EText.label.small).copyWith(fontWeight: FontWeight.w700),
      children: [
        TextSpan(
          text: '+$added ',
          style: TextStyle(color: DiffLineKind.insertion.foreground),
        ),
        TextSpan(
          text: '-$removed',
          style: TextStyle(color: DiffLineKind.deletion.foreground),
        ),
      ],
    ),
  );
}

/// An open card's lines or image. An excerpt reads its image as soon as it is
/// open, and its omitted lines when asked.
class const _FileDiffContents({
  required final FileDiff file,
  required final Future<FileDiff> Function(String filePath) readWholeFile,
  required final DartContractTypes contractTypes,
}) extends StatefulWidget {
  @override
  State<_FileDiffContents> createState() => _FileDiffContentsState();
}

class _FileDiffContentsState() extends State<_FileDiffContents> {
  static const _padding = EdgeInsets.fromLTRB(
    ELayout.spaceMd,
    0,
    ELayout.spaceMd,
    ELayout.spaceMd,
  );

  FileDiff? _wholeFile;
  var _reading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _readUnsentImage();
  }

  @override
  void didUpdateWidget(_FileDiffContents oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.file, widget.file)) return;
    _wholeFile = null;
    _errorMessage = null;
    _readUnsentImage();
  }

  void _readUnsentImage() {
    if (widget.file.imageChange != null && widget.file.image == null) {
      unawaited(_readWholeFile());
    }
  }

  Future<void> _readWholeFile() async {
    final FileDiff excerpt = widget.file;
    setState(() {
      _reading = true;
      _errorMessage = null;
    });
    FileDiff? wholeFile;
    String? errorMessage;
    try {
      wholeFile = await widget.readWholeFile(excerpt.path);
    } catch (error) {
      errorMessage = error.toString();
    }
    if (!mounted || !identical(excerpt, widget.file)) return;
    setState(() {
      _reading = false;
      _wholeFile = wholeFile;
      _errorMessage = errorMessage;
    });
  }

  @override
  Widget build(BuildContext context) {
    final FileDiff file = _wholeFile ?? widget.file;
    if (file.contentsStayOnMac) {
      return _caption('May hold secrets, so its contents stay on the Mac');
    }
    if (file.image case final image?) return _imageDiff(image);
    if (file.imageChange != null) {
      return _reading ? _caption('Loading image') : _readAgain();
    }
    if (file.isBinary) return _caption('Binary file');
    if (file.lines.isEmpty && file.omittedLineCount == 0) {
      return _caption('No textual diff');
    }
    return Padding(
      padding: _padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: ELayout.borderRadiusSm,
            child: ColoredBox(
              color: CodeTokenKind.surface,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: ELayout.spaceXs),
                child: ESelectableLines(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _diffLines(file),
                  ),
                ),
              ),
            ),
          ),
          if (file.omittedLineCount > 0) _omittedLines(file),
        ],
      ),
    );
  }

  Widget _caption(String text) => Padding(
    padding: _padding,
    child: Text(text, style: EText.caption),
  );

  Widget _readAgain() => Padding(
    padding: _padding,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_errorMessage ?? 'Could not load image', style: EText.caption),
        TextButton(
          onPressed: () => unawaited(_readWholeFile()),
          child: const Text('Retry'),
        ),
      ],
    ),
  );

  Widget _omittedLines(FileDiff file) {
    if (_wholeFile != null) {
      return Padding(
        padding: const EdgeInsets.only(top: ELayout.spaceSm),
        child: Text(
          '${file.omittedLineCount.asCompactCount} more lines, too many to '
          'show here',
          style: EText.caption,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_errorMessage case final errorMessage?)
          Text(errorMessage, style: EText.caption),
        TextButton(
          onPressed: _reading ? null : () => unawaited(_readWholeFile()),
          child: Text(
            _reading
                ? 'Loading'
                : 'Show all ${file.lines.length + file.omittedLineCount} lines',
          ),
        ),
      ],
    );
  }

  Widget _imageDiff(DiffImagePreview image) {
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

  List<Widget> _diffLines(FileDiff file) {
    final List<List<CodeToken>?> tokensByLine = file.tokensByLine(
      widget.contractTypes,
    );
    return [
      for (final (index, line) in file.lines.indexed)
        _diffLine(line, tokensByLine[index]),
    ];
  }

  /// The mark git puts before the line stays in the line's color; [tokens]
  /// color the code after it.
  Widget _diffLine(DiffLine line, List<CodeToken>? tokens) {
    return ColoredBox(
      color: line.kind.background,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: ELayout.spaceSm),
        child: Text.rich(
          TextSpan(
            children: tokens == null
                ? [TextSpan(text: line.patchLine)]
                : [
                    TextSpan(text: line.kind.patchPrefix),
                    for (final token in tokens)
                      TextSpan(text: token.text, style: token.kind.style),
                  ],
          ),
          style: EText.mono.copyWith(
            fontFamily: 'SeriousShanns Nerd Font Mono',
            color: line.kind.foreground,
            fontSize: ELayout.typeSize(12),
            // Android Studio's line height 1.2: it multiplies the font's own
            // line (ascent 791 + descent 322 of 1000 units), Flutter the font
            // size. Studio also splits the extra evenly above and below.
            height: 1.2 * 1.113,
            leadingDistribution: TextLeadingDistribution.even,
          ),
        ),
      ),
    );
  }
}
