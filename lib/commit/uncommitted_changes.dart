import 'dart:math' as math;

import 'package:ethan_utils/ethan_utils.dart';

import '../code/dart_contract_types.dart';
import 'uncommitted_change_counts.dart';
import 'uncommitted_file_diff.dart';

/// A working tree as it was read for review: what Commit shows, and what it
/// then commits.
class const UncommittedChanges({
  /// By path.
  required final List<UncommittedFileDiff> files,
  required final UncommittedChangeCounts counts,

  /// Committing also pushes.
  required final bool hasPushRemote,

  /// [GitWorkingTree.commitFingerprint] taken before [files] were read. A
  /// commit is refused once the repo no longer matches it. Null for one app's
  /// folder, which is only read: a commit takes the whole repo.
  required final String? fingerprint,

  /// What the checkout declares, for coloring the Dart in [files].
  required final DartContractTypes contractTypes,
}) {
  static const _maxExcerptLinesPerFile = 400;
  static const _maxExcerptLines = 4000;

  factory fromJson(Map<String, dynamic> json) => UncommittedChanges(
    files: (json['files'] as List<dynamic>).mapL(
      (file) => UncommittedFileDiff.fromJson(file as Map<String, dynamic>),
    ),
    counts: UncommittedChangeCounts.fromJson(
      json['counts'] as Map<String, dynamic>,
    ),
    hasPushRemote: json['hasPushRemote'] as bool,
    fingerprint: json['fingerprint'] as String?,
    contractTypes: DartContractTypes.fromJson(
      json['contractTypes'] as Map<String, dynamic>,
    ),
  );

  Map<String, Object?> toJson() => {
    'files': files.mapL((file) => file.toJson()),
    'counts': counts.toJson(),
    'hasPushRemote': hasPushRemote,
    'fingerprint': fingerprint,
    'contractTypes': contractTypes.toJson(),
  };

  /// Every changed file by name, with the first lines of each until
  /// [_maxExcerptLines] are used up, and no image bytes.
  UncommittedChanges excerptForPhone() {
    var linesLeft = _maxExcerptLines;
    final excerpts = <UncommittedFileDiff>[];
    for (final file in files) {
      final UncommittedFileDiff excerpt = file.excerptForPhone(
        maxLines: math.min(_maxExcerptLinesPerFile, linesLeft),
        withImage: false,
      );
      linesLeft -= excerpt.lines.length;
      excerpts.add(excerpt);
    }
    return UncommittedChanges(
      files: excerpts,
      counts: counts,
      hasPushRemote: hasPushRemote,
      fingerprint: fingerprint,
      contractTypes: contractTypes,
    );
  }
}
