import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/commit/commit_diff_pane.dart';
import 'package:workbench/commit/dart_syntax.dart';
import 'package:workbench/commit/diff_file_expansion.dart';
import 'package:workbench/commit/uncommitted_file_diff.dart';

import 'support/working_tree_samples.dart';

void main() {
  /// The text of each token of [kind] on [tokens], neighbors joined.
  String textOf(List<DartToken> tokens, DartTokenKind kind) => tokens
      .where((token) => token.kind == kind)
      .map((token) => token.text)
      .join('|');

  test('every character of the source comes back, line by line', () {
    const source = [
      "final a = 'x \${map['k']} \$name \\' y'; // note",
      '/* open /* nested */',
      "still comment */ var b = r'\\d+';",
      "const c = '''",
      'inside',
      "''';",
      "final unterminated = 'oops",
      '',
      r"'\",
      r"'${",
    ];
    final tokenLines = DartLexer.tokenizeLines(source);
    expect([
      for (final tokens in tokenLines) tokens.map((token) => token.text).join(),
    ], source);
  });

  test('keywords, types, calls, strings, numbers and comments differ', () {
    final tokens = DartLexer.tokenizeLines([
      "@override Future<void> load() async => show(items, 12, 'a'); // why",
    ]).single;
    expect(textOf(tokens, DartTokenKind.annotation), '@override');
    expect(textOf(tokens, DartTokenKind.type), 'Future|void');
    expect(textOf(tokens, DartTokenKind.call), 'load|show');
    expect(textOf(tokens, DartTokenKind.keyword), 'async');
    expect(textOf(tokens, DartTokenKind.number), '12');
    expect(textOf(tokens, DartTokenKind.string), "'a'");
    expect(textOf(tokens, DartTokenKind.comment), '// why');
  });

  test('interpolated code is not colored as string', () {
    final tokens = DartLexer.tokenizeLines([r"'n: ${count + 1} of $total'"])
        .single;
    expect(textOf(tokens, DartTokenKind.string), "'n: | of |'");
    expect(textOf(tokens, DartTokenKind.number), '1');
  });

  test('a comment a removed line opens does not color the added side', () {
    final file = UncommittedPatch.fromGitDiff(
      'diff --git a/lib/a.dart b/lib/a.dart\n'
      '@@ -1,2 +1,2 @@\n'
      '-/* old\n'
      '+final added = 1;\n'
      ' final kept = 2;\n',
    ).single;
    final tokensByLine = file.dartTokensByLine;
    expect(tokensByLine[0], isNull);
    expect(textOf(tokensByLine[2]!, DartTokenKind.keyword), 'final');
    expect(textOf(tokensByLine[3]!, DartTokenKind.keyword), 'final');
  });

  testWidgets('a Dart diff keeps its marks in green and red', (tester) async {
    final expansion = DiffFileExpansion();
    addTearDown(expansion.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CommitDiffPane(
            diff: const SampleDiff(),
            expansion: expansion,
            files: UncommittedPatch.fromGitDiff(
              'diff --git a/lib/a.dart b/lib/a.dart\n'
              '@@ -1 +1 @@\n'
              '-final a = 1;\n'
              '+final a = 2;\n',
            ),
          ),
        ),
      ),
    );

    for (final (line, mark, markColor) in [
      ('-final a = 1;', '-', EColors.danger),
      ('+final a = 2;', '+', EColors.success),
    ]) {
      final Text rendered = tester.widget(
        find.byWidgetPredicate(
          (widget) => widget is Text && widget.textSpan?.toPlainText() == line,
        ),
      );
      final span = rendered.textSpan! as TextSpan;
      expect(rendered.style!.color, markColor);
      final marked = span.children!.cast<TextSpan>();
      expect(marked.first.text, mark);
      expect(marked.first.style, isNull);
      expect(marked[1].style!.color, DartTokenKind.keyword.color);
    }
  });
}
