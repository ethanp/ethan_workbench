import 'package:ethan_utils/ethan_utils.dart';

/// Insertions and deletions in the working tree versus HEAD, plus untracked text.
class const UncommittedChangeCounts({
  required final int added,
  required final int removed,
  required final bool isClean,
}) {
  static const clean = UncommittedChangeCounts(
    added: 0,
    removed: 0,
    isClean: true,
  );

  bool get hasLineEdits => added > 0 || removed > 0;

  /// Row caption: `+104 / -502`, `binary-only` (changes with no text lines,
  /// such as a modified screenshot), or `clean`.
  String get caption {
    if (isClean) return 'clean';
    if (!hasLineEdits) return 'binary-only';
    return '+${added.asCompactCount} / -${removed.asCompactCount}';
  }
}
