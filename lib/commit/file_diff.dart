import 'dart:convert';
import 'dart:typed_data';

import 'package:ethan_utils/headless.dart';
import 'package:path/path.dart' as p;

/// The two versions of a file as git names their contents, so that their bytes
/// can be read later. An id is null where there is no such version.
class const DiffBlobs({
  required final String? before,
  required final String? after,
}) {
  /// From the ids of a patch's `index` line, where all zeros is no file.
  factory fromIndexLine({required String before, required String after}) =>
      DiffBlobs(before: _named(before), after: _named(after));

  DiffImageChange get change {
    if (before == null) return DiffImageChange.added;
    if (after == null) return DiffImageChange.deleted;
    return DiffImageChange.updated;
  }

  static String? _named(String id) =>
      id.codeUnits.every((unit) => unit == 0x30) ? null : id;
}

enum DiffLineKind({
  /// What git puts before the line in a unified diff. A hunk header's text
  /// already holds its `@@`.
  required final String patchPrefix,
}) {
  context(patchPrefix: ' '),
  insertion(patchPrefix: '+'),
  deletion(patchPrefix: '-'),
  hunkHeader(patchPrefix: ''),
}

class const DiffLine({
  required final DiffLineKind kind,
  required final String text,
}) {
  /// Reads a [patchLine]. Its first character tells the kinds apart, since a
  /// hunk header always starts with `@@`.
  factory fromPatchLine(String patchLine) {
    final DiffLineKind kind = DiffLineKind.values.firstWhere(
      (kind) =>
          kind.patchPrefix.isNotEmpty && patchLine.startsWith(kind.patchPrefix),
      orElse: () => DiffLineKind.hunkHeader,
    );
    return DiffLine(
      kind: kind,
      text: patchLine.substring(kind.patchPrefix.length),
    );
  }

  /// The line as a unified diff prints it.
  String get patchLine => '${kind.patchPrefix}$text';
}

enum DiffImageChange({required final String caption}) {
  added(caption: 'new image'),
  updated(caption: 'updated image'),
  deleted(caption: 'deleted image'),
}

/// Working-tree and HEAD bytes for a raster image in the commit diff.
class const DiffImagePreview({
  final Uint8List? before,
  final Uint8List? after,
}) {
  factory fromJson(Map<String, dynamic> json) => DiffImagePreview(
    before: _decoded(json['before']),
    after: _decoded(json['after']),
  );

  Map<String, Object?> toJson() => {
    if (before != null) 'before': base64Encode(before!),
    if (after != null) 'after': base64Encode(after!),
  };

  DiffImageChange get change {
    if (before == null) return DiffImageChange.added;
    if (after == null) return DiffImageChange.deleted;
    return DiffImageChange.updated;
  }

  static Uint8List? _decoded(Object? encoded) =>
      encoded is String ? base64Decode(encoded) : null;
}

/// One file in the uncommitted patch (tracked edit or untracked add).
class const FileDiff({
  required final String path,
  required final int added,
  required final int removed,
  required final List<DiffLine> lines,
  final bool isBinary = false,
  final bool isUntracked = false,
  final String? pathAtHead,

  /// Null for a file that is not an image, or an image too large to preview.
  final DiffImageChange? imageChange,

  /// The image's bytes. Null while [imageChange] is set means they were left
  /// out of an excerpt and are still to be read.
  final DiffImagePreview? image,

  /// Set on a file read from a patch that changed its contents.
  final DiffBlobs? blobs,

  /// Diff lines an excerpt left out after [lines].
  final int omittedLineCount = 0,

  /// The file [mayHoldSecrets], so its lines were kept on the Mac.
  final bool contentsStayOnMac = false,
}) {
  /// Longest line an excerpt keeps whole; minified files put a megabyte on one.
  static const _maxExcerptLineLength = 1000;

  factory fromJson(Map<String, dynamic> json) {
    final Object? imageJson = json['image'];
    final Object? imageChange = json['imageChange'];
    return FileDiff(
      path: json['path'] as String,
      added: json['added'] as int,
      removed: json['removed'] as int,
      lines: (json['lines'] as List<dynamic>).mapL(
        (patchLine) => DiffLine.fromPatchLine(patchLine as String),
      ),
      isBinary: json['isBinary'] as bool,
      isUntracked: json['isUntracked'] as bool,
      pathAtHead: json['pathAtHead'] as String?,
      imageChange: imageChange is String
          ? DiffImageChange.values.byName(imageChange)
          : null,
      image: imageJson is Map<String, dynamic>
          ? DiffImagePreview.fromJson(imageJson)
          : null,
      omittedLineCount: json['omittedLineCount'] as int,
      contentsStayOnMac: json['contentsStayOnMac'] as bool,
    );
  }

  Map<String, Object?> toJson() => {
    'path': path,
    'added': added,
    'removed': removed,
    'lines': lines.mapL((line) => line.patchLine),
    'isBinary': isBinary,
    'isUntracked': isUntracked,
    'pathAtHead': pathAtHead,
    'imageChange': imageChange?.name,
    if (image != null) 'image': image!.toJson(),
    'omittedLineCount': omittedLineCount,
    'contentsStayOnMac': contentsStayOnMac,
  };

  factory untracked({
    required String relativePath,
    required List<String> contentLines,
    required bool isBinary,
  }) {
    if (isBinary) {
      return FileDiff(
        path: relativePath,
        added: 0,
        removed: 0,
        isBinary: true,
        isUntracked: true,
        lines: const [],
      );
    }
    return FileDiff(
      path: relativePath,
      added: contentLines.length,
      removed: 0,
      isUntracked: true,
      lines: [
        DiffLine(
          kind: DiffLineKind.hunkHeader,
          text: '@@ -0,0 +1,${contentLines.length} @@',
        ),
        for (final line in contentLines)
          DiffLine(kind: DiffLineKind.insertion, text: line),
      ],
    );
  }

  bool get hasLineEdits => added > 0 || removed > 0;

  /// Keys and `.env` files. Their contents never leave this Mac: not to the
  /// LLM that drafts messages, and not to the phone.
  bool get mayHoldSecrets =>
      _isNamedLikeSecrets(path) ||
      (pathAtHead != null && _isNamedLikeSecrets(pathAtHead!));

  static bool _isNamedLikeSecrets(String filePath) {
    final String fileName = p.basename(filePath).toLowerCase();
    if (fileName.endsWith('.example')) return false;
    return fileName.startsWith('.env') ||
        const {
          '.env',
          '.pem',
          '.key',
          '.p8',
          '.p12',
          '.mobileprovision',
        }.contains(p.extension(fileName));
  }

  /// What is sent to the phone or shown before asking for more: at most [maxLines] diff lines, image
  /// bytes only [withImage], and nothing from a file that [mayHoldSecrets].
  FileDiff excerpt({required int maxLines, required bool withImage}) {
    final List<DiffLine> sentLines = mayHoldSecrets
        ? const []
        : lines.take(maxLines).toList();
    return FileDiff(
      path: path,
      added: added,
      removed: removed,
      lines: sentLines.mapL(_clipped),
      isBinary: isBinary,
      isUntracked: isUntracked,
      pathAtHead: pathAtHead,
      imageChange: imageChange,
      image: withImage ? image : null,
      blobs: blobs,
      omittedLineCount: mayHoldSecrets ? 0 : lines.length - sentLines.length,
      contentsStayOnMac: mayHoldSecrets,
    );
  }

  static DiffLine _clipped(DiffLine line) {
    if (line.text.length <= _maxExcerptLineLength) return line;
    return DiffLine(
      kind: line.kind,
      text:
          '${line.text.substring(0, _maxExcerptLineLength)}'
          '… (${line.text.length - _maxExcerptLineLength} more characters)',
    );
  }

  bool get isRasterImage {
    final lower = path.toLowerCase();
    return lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.webp');
  }

  String get statCaption {
    if (imageChange case final change?) return change.caption;
    if (isBinary) return isUntracked ? 'new binary' : 'binary';
    if (isUntracked && added == 0 && removed == 0) return 'new';
    return '+$added / -$removed';
  }

  /// This file's diff with that of a [later] change to it listed after.
  FileDiff followedBy(FileDiff later) => FileDiff(
    path: path,
    added: added + later.added,
    removed: removed + later.removed,
    lines: [...lines, ...later.lines],
    isBinary: isBinary || later.isBinary,
    pathAtHead: pathAtHead,
    blobs: _blobsThrough(later),
  );

  DiffBlobs? _blobsThrough(FileDiff later) {
    final DiffBlobs? first = blobs;
    final DiffBlobs? last = later.blobs;
    if (first == null || last == null) return first ?? last;
    return DiffBlobs(before: first.before, after: last.after);
  }

  /// This file, marked as a picture whose bytes are still to be read, when it
  /// is one the patch names both versions of.
  FileDiff awaitingImage() {
    final DiffBlobs? blobs = this.blobs;
    if (blobs == null || !isBinary || !isRasterImage) return this;
    return FileDiff(
      path: path,
      added: added,
      removed: removed,
      lines: lines,
      isBinary: true,
      pathAtHead: pathAtHead,
      imageChange: blobs.change,
      blobs: blobs,
    );
  }

  FileDiff showingImage(DiffImagePreview image) {
    return FileDiff(
      path: path,
      added: added,
      removed: removed,
      lines: const [],
      isBinary: true,
      isUntracked: isUntracked,
      pathAtHead: pathAtHead,
      imageChange: image.change,
      image: image,
      blobs: blobs,
    );
  }
}

/// Unified diffs from `git diff HEAD`, split into files.
abstract final class GitPatch() {
  static List<FileDiff> fromGitDiff(String diff) {
    if (diff.trim().isEmpty) return const [];
    final files = <FileDiff>[];
    _FileDiffBuilder? current;
    for (final line in const LineSplitter().convert(diff)) {
      if (line.startsWith('diff --git ')) {
        if (current != null) files.add(current.build());
        current = _FileDiffBuilder(line);
        continue;
      }
      current?.add(line);
    }
    if (current != null) files.add(current.build());
    return files;
  }
}

class _FileDiffBuilder(String diffGitLine) {
  late String _path = _diffGitPaths.after;
  late String _deletedPath = _diffGitPaths.before;
  final _GitDiffPaths _diffGitPaths = _GitDiffPaths.parse(diffGitLine);
  var _added = 0;
  var _removed = 0;
  var _isBinary = false;
  DiffBlobs? _blobs;
  static final _indexLine = RegExp(r'^index ([0-9a-f]+)\.\.([0-9a-f]+)');
  final lines = <DiffLine>[];

  void add(String line) {
    if (lines.isEmpty) {
      if (_indexLine.firstMatch(line) case final index?) {
        _blobs = DiffBlobs.fromIndexLine(before: index[1]!, after: index[2]!);
        return;
      }
    }
    if (line.startsWith('Binary files ') ||
        line.startsWith('GIT binary patch')) {
      _isBinary = true;
      return;
    }
    // Inside a hunk, a removed `-- comment` also starts with `--- `.
    if (lines.isEmpty && line.startsWith('+++ ')) {
      final parsed = _pathFromDiffMarker(line, '+++ ');
      if (parsed.isNotEmpty) _path = parsed;
      return;
    }
    if (lines.isEmpty && line.startsWith('--- ')) {
      final parsed = _pathFromDiffMarker(line, '--- ');
      if (parsed.isNotEmpty) _deletedPath = parsed;
      return;
    }
    if (line.startsWith('@@')) {
      lines.add(DiffLine(kind: DiffLineKind.hunkHeader, text: line));
      return;
    }
    if (line.startsWith('+')) {
      _added += 1;
      lines.add(
        DiffLine(kind: DiffLineKind.insertion, text: line.substring(1)),
      );
      return;
    }
    if (line.startsWith('-')) {
      _removed += 1;
      lines.add(DiffLine(kind: DiffLineKind.deletion, text: line.substring(1)));
      return;
    }
    if (line.startsWith(' ') || line.isEmpty) {
      lines.add(
        DiffLine(
          kind: DiffLineKind.context,
          text: line.isEmpty ? line : line.substring(1),
        ),
      );
    }
  }

  FileDiff build() {
    final path = _path.isNotEmpty ? _path : _deletedPath;
    final pathAtHead = _deletedPath.isNotEmpty && _deletedPath != path
        ? _deletedPath
        : null;
    return FileDiff(
      path: path,
      added: _added,
      removed: _removed,
      isBinary: _isBinary,
      lines: lines,
      pathAtHead: pathAtHead,
      blobs: _blobs,
    );
  }

  static String _pathFromDiffMarker(String line, String marker) {
    var rest = line.substring(marker.length);
    if (rest == '/dev/null') return '';
    if (rest.startsWith('"') && rest.endsWith('"')) {
      rest = rest.substring(1, rest.length - 1);
    }
    if (rest.startsWith('a/') || rest.startsWith('b/')) {
      return rest.substring(2);
    }
    return rest;
  }
}

class const _GitDiffPaths({
  required final String before,
  required final String after,
}) {
  static _GitDiffPaths parse(String diffGitLine) {
    final rest = diffGitLine.substring('diff --git '.length);
    if (rest.startsWith('"')) {
      final beforeToken = _QuotedGitPath.read(rest);
      var afterIndex = beforeToken.end;
      while (afterIndex < rest.length && rest[afterIndex] == ' ') {
        afterIndex += 1;
      }
      final afterToken = _QuotedGitPath.read(rest.substring(afterIndex));
      return _GitDiffPaths(
        before: _withoutAbPrefix(beforeToken.path),
        after: _withoutAbPrefix(afterToken.path),
      );
    }
    final splitAt = rest.lastIndexOf(' b/');
    if (splitAt < 0) return const _GitDiffPaths(before: '', after: '');
    return _GitDiffPaths(
      before: _withoutAbPrefix(rest.substring(0, splitAt)),
      after: _withoutAbPrefix(rest.substring(splitAt + 1)),
    );
  }

  static String _withoutAbPrefix(String path) {
    if (path.startsWith('a/') || path.startsWith('b/')) {
      return path.substring(2);
    }
    return path;
  }
}

class const _QuotedGitPath({
  required final String path,
  required final int end,
}) {
  static _QuotedGitPath read(String source) {
    if (!source.startsWith('"')) {
      return _QuotedGitPath(path: source, end: source.length);
    }
    final buffer = StringBuffer();
    var index = 1;
    while (index < source.length) {
      final char = source[index];
      if (char == '"') {
        return _QuotedGitPath(path: buffer.toString(), end: index + 1);
      }
      if (char != '\\' || index + 1 >= source.length) {
        buffer.write(char);
        index += 1;
        continue;
      }
      final escaped = source[index + 1];
      if (escaped == 'n') {
        buffer.write('\n');
        index += 2;
        continue;
      }
      if (escaped == 't') {
        buffer.write('\t');
        index += 2;
        continue;
      }
      if (escaped == '\\' || escaped == '"') {
        buffer.write(escaped);
        index += 2;
        continue;
      }
      if (escaped.compareTo('0') < 0 || escaped.compareTo('7') > 0) {
        buffer.write(escaped);
        index += 2;
        continue;
      }
      final octal = StringBuffer(escaped);
      var consumed = 2;
      while (consumed < 4 &&
          index + consumed < source.length &&
          source[index + consumed].compareTo('0') >= 0 &&
          source[index + consumed].compareTo('7') <= 0) {
        octal.write(source[index + consumed]);
        consumed += 1;
      }
      buffer.writeCharCode(int.parse(octal.toString(), radix: 8));
      index += consumed;
    }
    return _QuotedGitPath(path: buffer.toString(), end: source.length);
  }
}
