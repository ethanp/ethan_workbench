import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../code/code_language.dart';
import '../code/code_token.dart';
import '../code/dart_contract_types.dart';
import 'file_diff.dart';

extension DiffLineKindColors on DiffLineKind {
  Color get foreground => switch (this) {
    DiffLineKind.context => const Color(0xFFA9B7C6),
    DiffLineKind.insertion => EColors.success,
    DiffLineKind.deletion => EColors.danger,
    DiffLineKind.hunkHeader => EColors.textMuted,
  };

  /// Behind the line, so an added or removed one stands out where its code has
  /// its own colors.
  Color get background => switch (this) {
    DiffLineKind.insertion ||
    DiffLineKind.deletion => foreground.withValues(alpha: 0.14),
    DiffLineKind.context || DiffLineKind.hunkHeader => Colors.transparent,
  };
}

extension FileDiffTokens on FileDiff {
  /// Each of [lines] as colored tokens, null for a hunk header and for every
  /// line of a file in no [CodeLanguage]. Each hunk is read twice, as the file
  /// was and as it is, so a comment or string only one side opens stays on that
  /// side.
  List<List<CodeToken>?> tokensByLine(DartContractTypes contractTypes) {
    final tokensByLine = List<List<CodeToken>?>.filled(lines.length, null);
    final CodeLanguage? language = CodeLanguage.ofPath(path);
    if (language == null) return tokensByLine;
    var hunkStart = 0;
    for (var end = 0; end <= lines.length; end++) {
      if (end < lines.length && lines[end].kind != DiffLineKind.hunkHeader) {
        continue;
      }
      for (final changedKind in const [
        DiffLineKind.deletion,
        DiffLineKind.insertion,
      ]) {
        final List<int> sideIndexes = [
          for (var index = hunkStart; index < end; index++)
            if (lines[index].kind == changedKind ||
                lines[index].kind == DiffLineKind.context)
              index,
        ];
        final List<List<CodeToken>> sideTokens = language.tokenizeLines(
          sideIndexes.mapL((index) => lines[index].text),
          contractTypes: contractTypes,
        );
        for (final (sideIndex, index) in sideIndexes.indexed) {
          tokensByLine[index] = sideTokens[sideIndex];
        }
      }
      hunkStart = end + 1;
    }
    return tokensByLine;
  }
}
