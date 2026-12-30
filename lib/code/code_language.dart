import 'package:path/path.dart' as p;
import 'package:re_highlight/languages/all.dart';
import 'package:re_highlight/re_highlight.dart';

import 'code_token.dart';
import 'dart_contract_types.dart';
import 'dart_highlighter.dart';

/// What a file is written in, and so how its lines are colored. Dart is read by
/// [DartHighlighter]; every other language by its highlight.js [grammar].
class const CodeLanguage._(
  final String grammar, {

  /// Whether a bare word is a name in the code (a variable, a type) and not
  /// data, a column or prose.
  final bool hasNamedSymbols = true,
}) {
  static const dart = CodeLanguage._('dart');
  static const shell = CodeLanguage._('bash', hasNamedSymbols: false);

  static const _xml = CodeLanguage._('xml', hasNamedSymbols: false);
  static const _ini = CodeLanguage._('ini', hasNamedSymbols: false);
  static const _ruby = CodeLanguage._('ruby');
  static const _javascript = CodeLanguage._('javascript');
  static const _typescript = CodeLanguage._('typescript');
  static const _cpp = CodeLanguage._('cpp');
  static const _yaml = CodeLanguage._('yaml', hasNamedSymbols: false);

  static const _byExtension = {
    '.dart': dart,
    '.sh': shell, '.bash': shell, '.zsh': shell, '.command': shell, //
    '.yaml': _yaml, '.yml': _yaml, '.lock': _yaml,
    '.json': CodeLanguage._('json', hasNamedSymbols: false),
    '.sql': CodeLanguage._('sql', hasNamedSymbols: false),
    '.md': CodeLanguage._('markdown', hasNamedSymbols: false),
    '.xml': _xml, '.plist': _xml, '.entitlements': _xml, '.html': _xml,
    '.svg': _xml, '.storyboard': _xml, '.xib': _xml, '.xcscheme': _xml,
    '.xcsettings': _xml, '.xcworkspacedata': _xml, '.icls': _xml,
    '.toml': _ini, '.ini': _ini, '.cfg': _ini, '.conf': _ini, '.env': _ini,
    '.xcconfig': _ini, '.example': _ini,
    '.properties': CodeLanguage._('properties', hasNamedSymbols: false),
    '.js': _javascript, '.mjs': _javascript, '.cjs': _javascript,
    '.jsx': _javascript, '.ts': _typescript, '.tsx': _typescript,
    '.swift': CodeLanguage._('swift'),
    '.kt': CodeLanguage._('kotlin'), '.kts': CodeLanguage._('kotlin'),
    '.java': CodeLanguage._('java'),
    '.gradle': CodeLanguage._('gradle'),
    '.rb': _ruby, '.podspec': _ruby,
    '.py': CodeLanguage._('python'),
    '.c': CodeLanguage._('c'), '.h': CodeLanguage._('objectivec'),
    '.m': CodeLanguage._('objectivec'), '.mm': CodeLanguage._('objectivec'),
    '.cc': _cpp, '.cpp': _cpp, '.hpp': _cpp,
    '.go': CodeLanguage._('go'),
    '.rs': CodeLanguage._('rust'),
    '.lua': CodeLanguage._('lua'),
    '.php': CodeLanguage._('php'),
    '.css': CodeLanguage._('css', hasNamedSymbols: false),
    '.scss': CodeLanguage._('scss', hasNamedSymbols: false),
    '.proto': CodeLanguage._('protobuf'),
    '.cmake': CodeLanguage._('cmake', hasNamedSymbols: false),
  };

  static const _byFileName = {
    'Podfile': _ruby,
    'Gemfile': _ruby,
    'Fastfile': _ruby,
    'Dockerfile': CodeLanguage._('dockerfile', hasNamedSymbols: false),
    'Makefile': CodeLanguage._('makefile', hasNamedSymbols: false),
    'CMakeLists.txt': CodeLanguage._('cmake', hasNamedSymbols: false),
    'Caddyfile': _ini,
    '.gitignore': _ini,
  };

  /// Null when the file is in no language read here, so it stays one color.
  static CodeLanguage? ofPath(String filePath) {
    final String fileName = p.basename(filePath);
    if (fileName.startsWith('.env')) return _ini;
    return _byFileName[fileName] ??
        _byExtension[p.extension(fileName).toLowerCase()];
  }

  static final _grammars = Highlight()..registerLanguages(builtinAllLanguages);

  /// The tokens of each of [sourceLines], which follow one another in a file.
  List<List<CodeToken>> tokenizeLines(
    List<String> sourceLines, {
    DartContractTypes contractTypes = const DartContractTypes(),
  }) {
    if (grammar == dart.grammar) {
      return DartHighlighter.tokenizeLines(
        sourceLines,
        contractTypes: contractTypes,
      );
    }
    final renderer = _SchemeRenderer(this);
    _grammars
        .highlight(code: sourceLines.join('\n'), language: grammar)
        .render(renderer);
    renderer.colorUnmarked();
    return CodeToken.splitIntoLines(renderer.tokens);
  }
}

/// Colors what a grammar marked by the scheme. Grammars leave most punctuation,
/// calls and variables unmarked, so those are read from the text between.
class _SchemeRenderer(final CodeLanguage _language)
    implements HighlightRenderer {
  static final _unmarked = RegExp(r'([A-Za-z_]\w*)|(\s+)|(\d+)|(.)');
  static final _argumentsAhead = RegExp(r'\s*\(');
  static final _typeName = RegExp(r'^_*[A-Z]\w*[a-z]');

  final tokens = <CodeToken>[];
  final _openKinds = <CodeTokenKind?>[];

  /// Unmarked text not yet colored. A grammar hands over a name and the `(`
  /// after it apart, so it is read once the run is whole.
  final _unmarkedRun = StringBuffer();
  var _isRunInParameters = false;

  @override
  void openNode(DataNode node) => _openKinds.add(switch (node.scope) {
    'keyword' || 'literal' || 'variable.language' => CodeTokenKind.keyword,
    'built_in' =>
      _language.hasNamedSymbols ? CodeTokenKind.classType : CodeTokenKind.call,
    'type' ||
    'title.class' ||
    'title.class.inherited' ||
    'name' ||
    'selector-tag' ||
    'selector-class' ||
    'selector-id' => CodeTokenKind.classType,
    'title' || 'title.function' || 'section' => CodeTokenKind.declaration,
    'title.function.invoke' => CodeTokenKind.call,
    'attr' || 'attribute' => CodeTokenKind.key,
    'property' => CodeTokenKind.field,
    'variable' || 'template-variable' => CodeTokenKind.variable,
    'variable.constant' || 'symbol' => CodeTokenKind.constant,
    'params' => CodeTokenKind.parameter,
    'number' => CodeTokenKind.number,
    'string' || 'regexp' || 'link' || 'code' => CodeTokenKind.string,
    'comment' || 'quote' => CodeTokenKind.comment,
    'doctag' => CodeTokenKind.docComment,
    'meta' => CodeTokenKind.annotation,
    'bullet' => CodeTokenKind.comma,
    // Code set inside a string, which reads as code again.
    'subst' => CodeTokenKind.plain,
    _ => null,
  });

  @override
  void closeNode(DataNode node) => _openKinds.removeLast();

  @override
  void addText(String text) {
    final CodeTokenKind? kind = _openKinds.nonNulls.lastOrNull;
    final bool isInParameters = kind == CodeTokenKind.parameter;
    if (kind == null || kind == CodeTokenKind.plain || isInParameters) {
      if (isInParameters != _isRunInParameters) colorUnmarked();
      _isRunInParameters = isInParameters;
      _unmarkedRun.write(text);
      return;
    }
    // Grammars call a method a title where it is called, too.
    final bool isMethodCall =
        kind == CodeTokenKind.declaration &&
        _unmarkedRun.toString().endsWith('.');
    colorUnmarked();
    tokens.add(
      CodeToken(kind: isMethodCall ? CodeTokenKind.call : kind, text: text),
    );
  }

  void colorUnmarked() {
    final text = _unmarkedRun.toString();
    _unmarkedRun.clear();
    for (final match in _unmarked.allMatches(text)) {
      tokens.add(
        CodeToken(kind: _kindOfUnmarked(match, text), text: match[0]!),
      );
    }
  }

  CodeTokenKind _kindOfUnmarked(Match match, String text) {
    if (match[4] case final character?) {
      return CodeTokenKind.ofPunctuation(character);
    }
    if (match[3] != null) return CodeTokenKind.number;
    final String? word = match[1];
    if (word == null || !_language.hasNamedSymbols) return CodeTokenKind.plain;
    final bool takesArguments =
        _argumentsAhead.matchAsPrefix(text, match.end) != null;
    if (_typeName.hasMatch(word)) {
      return takesArguments
          ? CodeTokenKind.constructor
          : CodeTokenKind.classType;
    }
    if (takesArguments) return CodeTokenKind.call;
    if (_isRunInParameters) return CodeTokenKind.parameter;
    if (match.start > 0 && text[match.start - 1] == '.') {
      return CodeTokenKind.field;
    }
    return CodeTokenKind.variable;
  }
}
