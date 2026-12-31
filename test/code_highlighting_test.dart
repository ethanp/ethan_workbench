import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/commit/file_diff_highlighting.dart';
import 'package:workbench/code/code_language.dart';
import 'package:workbench/code/code_token.dart';
import 'package:workbench/code/dart_contract_types.dart';
import 'package:workbench/code/dart_highlighter.dart';
import 'package:workbench/commit/commit_diff_pane.dart';
import 'package:workbench/commit/diff_file_expansion.dart';
import 'package:workbench/commit/file_diff.dart';

import 'support/working_tree_samples.dart';

void main() {
  /// The text of each token of [kind], neighbors joined.
  String textOf(List<CodeToken> tokens, CodeTokenKind kind) => tokens
      .where((token) => token.kind == kind)
      .map((token) => token.text)
      .join('|');

  List<CodeToken> dartTokens(List<String> sourceLines) =>
      DartHighlighter.tokenizeLines(sourceLines)
          .expand((tokens) => tokens)
          .toList();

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
      '<a href="x">{ y: z }</a>  # --',
    ];
    for (final path in [
      'a.dart',
      'a.sh',
      'a.yaml',
      'a.sql',
      'a.swift',
      'a.plist',
      'a.md',
      'a.mjs',
      'a.rb',
    ]) {
      final tokenLines = CodeLanguage.ofPath(path)!.tokenizeLines(source);
      expect(
        [
          for (final tokens in tokenLines)
            tokens.map((token) => token.text).join(),
        ],
        source,
        reason: path,
      );
    }
  });

  test('a class, its members and the names in a method each read apart', () {
    final tokens = dartTokens([
      'abstract class Vessel {}',
      'abstract interface class Pourable {}',
      'class Kettle extends Vessel implements Pourable {',
      '  static const boilingPoint = 100;',
      '  final Water water;',
      '',
      '  static Future<Kettle> fill(Tap tap) async {',
      '    final jug = Kettle(water: tap.run(boilingPoint));',
      '    return jug.water.isEmpty ? empty(tap) : jug;',
      '  }',
      '}',
    ]);
    expect(textOf(tokens, CodeTokenKind.abstractType), 'Vessel|Vessel');
    expect(textOf(tokens, CodeTokenKind.interfaceType), 'Pourable|Pourable');
    expect(textOf(tokens, CodeTokenKind.constructor), 'Kettle');
    expect(
      textOf(tokens, CodeTokenKind.classType),
      'Kettle|Water|Future|Kettle|Tap',
    );
    expect(textOf(tokens, CodeTokenKind.staticDeclaration), 'fill');
    expect(textOf(tokens, CodeTokenKind.call), 'run|empty');
    expect(textOf(tokens, CodeTokenKind.constant), 'boilingPoint|boilingPoint');
    // `water:` names an argument, and `tap` is declared by the parameters.
    expect(textOf(tokens, CodeTokenKind.parameter), 'tap|water');
    expect(textOf(tokens, CodeTokenKind.parameterUse), 'tap|tap');
    expect(textOf(tokens, CodeTokenKind.variable), 'jug|jug|jug');
    expect(textOf(tokens, CodeTokenKind.field), 'water|water|isEmpty');
  });

  test('a type declared in another file takes its color from the checkout', () {
    final types = DartContractTypes.fromDeclarations([
      'sealed class Shape {',
      'abstract interface class Drawable {',
      'class Plain {',
    ]);
    final tokens = DartHighlighter.tokenizeLines([
      'Shape draw(Drawable surface, Plain paper);',
    ], contractTypes: types).single;
    expect(textOf(tokens, CodeTokenKind.abstractType), 'Shape');
    expect(textOf(tokens, CodeTokenKind.interfaceType), 'Drawable');
    expect(textOf(tokens, CodeTokenKind.classType), 'Plain');
  });

  test('punctuation reads in its own greys and browns', () {
    final tokens = dartTokens(['a.b([c], {d});']);
    expect(textOf(tokens, CodeTokenKind.parenthesis), '(|)');
    expect(textOf(tokens, CodeTokenKind.bracket), '[|]');
    expect(textOf(tokens, CodeTokenKind.brace), '{|}');
    expect(textOf(tokens, CodeTokenKind.dot), '.');
    expect(textOf(tokens, CodeTokenKind.comma), ',');
    expect(textOf(tokens, CodeTokenKind.semicolon), ';');
  });

  test('interpolated code is not colored as string', () {
    final tokens = dartTokens([r"'n: ${count + 1} of $total'"]);
    expect(textOf(tokens, CodeTokenKind.string), "'n: | of |'");
    expect(textOf(tokens, CodeTokenKind.number), '1');
    expect(textOf(tokens, CodeTokenKind.variable), r'count|$total');
  });

  test('other languages share the same colors for the same things', () {
    List<CodeToken> tokensOf(String path, String line) =>
        CodeLanguage.ofPath(path)!.tokenizeLines([line]).single;

    final swift = tokensOf(
      'a.swift',
      'let kettle = Kettle(water).boil() // go',
    );
    expect(textOf(swift, CodeTokenKind.keyword), 'let');
    expect(textOf(swift, CodeTokenKind.variable), 'kettle|water');
    expect(textOf(swift, CodeTokenKind.classType), 'Kettle');
    expect(textOf(swift, CodeTokenKind.call), 'boil');
    expect(textOf(swift, CodeTokenKind.comment), '// go');

    final yaml = tokensOf('pubspec.yaml', 'version: 1.4.0 # next');
    expect(textOf(yaml, CodeTokenKind.key), 'version:');
    expect(textOf(yaml, CodeTokenKind.comment), '# next');

    final sql = tokensOf('a.sql', "SELECT name FROM beds WHERE id = 'x';");
    expect(textOf(sql, CodeTokenKind.keyword), 'SELECT|FROM|WHERE');
    expect(textOf(sql, CodeTokenKind.string), "'x'");
    expect(textOf(sql, CodeTokenKind.variable), '');

    expect(CodeLanguage.ofPath('notes.txt'), isNull);
    expect(CodeLanguage.ofPath('.env.example'), isNotNull);
    expect(CodeLanguage.ofPath('ios/Podfile'), isNotNull);
  });

  test('a comment a removed line opens does not color the added side', () {
    final file = GitPatch.fromGitDiff(
      'diff --git a/lib/a.dart b/lib/a.dart\n'
      '@@ -1,2 +1,2 @@\n'
      '-/* old\n'
      '+final added = 1;\n'
      ' final kept = 2;\n',
    ).single;
    final tokensByLine = file.tokensByLine(const DartContractTypes());
    expect(tokensByLine[0], isNull);
    expect(textOf(tokensByLine[2]!, CodeTokenKind.keyword), 'final');
    expect(textOf(tokensByLine[3]!, CodeTokenKind.keyword), 'final');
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
            contractTypes: const DartContractTypes(),
            files: GitPatch.fromGitDiff(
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
      expect(marked[1].style!.color, CodeTokenKind.keyword.color);
    }
  });
}
