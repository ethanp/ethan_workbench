import 'dart:math';

import 'code_token.dart';
import 'dart_contract_types.dart';

/// Reads Dart by its words and punctuation, without parsing it, so a fragment
/// cut out of a file still colors. What a name is comes from the words around
/// it and from the declarations among the lines read with it.
class DartHighlighter._(
  final String _source,
  final DartContractTypes _contractTypes,
) {
  static final _lineComment = RegExp(r'//[^\n]*');
  static final _stringStart = RegExp('r?(\'\'\'|"""|\'|")');
  static final _annotation = RegExp(r'@[A-Za-z_$][\w$.]*');
  static final _number = RegExp(
    r'0[xX][0-9a-fA-F_]+|\d[\d_]*(\.\d[\d_]*)?([eE][+-]?\d+)?',
  );
  static final _word = RegExp(r'[A-Za-z_$][\w$]*');
  static final _simpleInterpolation = RegExp(r'\$[A-Za-z_]\w*');
  static final _typeName = RegExp(r'^_*[A-Z]');

  /// A name followed by its argument list, type arguments included.
  static final _argumentsAhead = RegExp(r'(<[\w$ ,.?<>]*>)?\(');

  /// What follows a [_contextualKeywords] word used as an ordinary name.
  static final _usedAsName = RegExp(r'\s*([.(),:;=\]]|\?\.)');

  static const _keywords = {
    'abstract', 'as', 'assert', 'async', 'await', 'break', 'case', 'catch', //
    'class', 'const', 'continue', 'covariant', 'default', 'deferred', 'do',
    'else', 'enum', 'export', 'extends', 'extension', 'external', 'factory',
    'false', 'final', 'finally', 'for', 'if', 'implements', 'import', 'in',
    'is', 'late', 'library', 'mixin', 'new', 'null', 'operator', 'required',
    'rethrow', 'return', 'static', 'super', 'switch', 'this', 'throw', 'true',
    'try', 'typedef', 'var', 'while', 'with', 'yield',
  };

  /// Keywords only where the grammar expects them.
  static const _contextualKeywords = {
    'base', 'get', 'hide', 'interface', 'of', 'on', 'part', 'sealed', 'set', //
    'show', 'sync', 'type', 'when',
  };

  static const _builtInTypes = {'bool', 'double', 'int', 'num'};

  final _tokens = <CodeToken>[];
  var _position = 0;

  /// The tokens of each of [sourceLines], which follow one another in a file:
  /// a comment or string left open on one carries on to the next.
  static List<List<CodeToken>> tokenizeLines(
    List<String> sourceLines, {
    DartContractTypes contractTypes = const DartContractTypes(),
  }) {
    final highlighter =
        DartHighlighter._(
            sourceLines.join('\n'),
            contractTypes.including(
              DartContractTypes.fromDeclarations(sourceLines),
            ),
          )
          .._readCode(insideInterpolation: false)
          .._nameWords();
    return CodeToken.splitIntoLines(highlighter._tokens);
  }

  /// Reads to the end of the source, or, [insideInterpolation], up to the brace
  /// that closes it.
  void _readCode({required bool insideInterpolation}) {
    var openBraces = 0;
    while (_position < _source.length) {
      final String character = _source[_position];
      if (character == '{') openBraces += 1;
      if (character == '}') {
        if (insideInterpolation && openBraces == 0) return;
        openBraces -= 1;
      }
      if (_readMatch(
        _lineComment,
        _source.startsWith('///', _position)
            ? CodeTokenKind.docComment
            : CodeTokenKind.comment,
      )) {
        continue;
      }
      if (_source.startsWith('/*', _position)) {
        _readBlockComment();
        continue;
      }
      if (_stringStart.matchAsPrefix(_source, _position) case final opening?) {
        _readString(opening);
        continue;
      }
      if (_readMatch(_annotation, CodeTokenKind.annotation)) continue;
      if (_readMatch(_number, CodeTokenKind.number)) continue;
      if (_word.matchAsPrefix(_source, _position) case final word?) {
        _emitUpTo(word.end, _kindOfKeyword(word));
        continue;
      }
      _emitUpTo(_position + 1, CodeTokenKind.ofPunctuation(character));
    }
  }

  /// [CodeTokenKind.variable] stands for any other name until [_nameWords]
  /// has seen what is around it.
  CodeTokenKind _kindOfKeyword(Match match) {
    final String word = match[0]!;
    if (_keywords.contains(word) || word == 'void' || word == 'dynamic') {
      return CodeTokenKind.keyword;
    }
    if (_contextualKeywords.contains(word) &&
        _usedAsName.matchAsPrefix(_source, match.end) == null) {
      return CodeTokenKind.keyword;
    }
    return CodeTokenKind.variable;
  }

  /// Says what each name is: first where it is declared, then every other use
  /// by what was declared.
  void _nameWords() {
    final List<int> code = [
      for (final (index, token) in _tokens.indexed)
        if (token.text.trim().isNotEmpty &&
            token.kind != CodeTokenKind.comment &&
            token.kind != CodeTokenKind.docComment)
          index,
    ];
    final declaredKinds = <String, CodeTokenKind>{};
    final uses = <int>[];
    var depth = 0;
    var indent = 0;
    var isStaticLine = false;
    var isConstStatement = false;
    var end = 0;
    final List<int> ends = [
      for (final token in _tokens) end += token.text.length,
    ];
    for (final (at, index) in code.indexed) {
      final CodeToken token = _tokens[index];
      final String text = token.text;
      final String before = at > 0 ? _tokens[code[at - 1]].text : '';
      final String after = at + 1 < code.length
          ? _tokens[code[at + 1]].text
          : '';
      // Whether only spaces lie between this token and its line's start.
      final int lineStart = _offsetOfLineStart(index);
      if (lineStart >= 0) {
        indent = lineStart;
        isStaticLine = false;
      }
      if (text == '(' || text == '[') depth += 1;
      if (text == ')' || text == ']') depth = max(0, depth - 1);
      if (text == ';') isConstStatement = false;
      if (text == 'static') isStaticLine = true;
      if (text == 'const') isConstStatement = true;
      if (token.kind != CodeTokenKind.variable) continue;

      final String name = text.startsWith(r'$') ? text.substring(1) : text;
      final bool followsType = _endsType(code, at - 1);
      final bool takesArguments =
          after == '(' ||
          (after == '<' &&
              _argumentsAhead.matchAsPrefix(_source, ends[index]) != null);

      CodeTokenKind? kind;
      if (_typeName.hasMatch(name) || _builtInTypes.contains(name)) {
        kind = _kindOfType(
          name,
          before: before,
          after: after,
          at: at,
          code: code,
        );
      } else if (before == 'get') {
        kind = CodeTokenKind.getterDeclaration;
        declaredKinds[name] = CodeTokenKind.field;
      } else if (takesArguments) {
        kind = followsType || before == 'set'
            ? (isStaticLine
                  ? CodeTokenKind.staticDeclaration
                  : CodeTokenKind.declaration)
            : CodeTokenKind.call;
      } else if (after == ':' &&
          (lineStart >= 0 || const {'(', ',', '{'}.contains(before))) {
        kind = CodeTokenKind.parameter;
      } else if (before == '.' &&
          at > 1 &&
          const {'this', 'super'}.contains(_tokens[code[at - 2]].text) &&
          depth > 0) {
        kind = CodeTokenKind.parameter;
        declaredKinds[name] = CodeTokenKind.parameterUse;
      } else if (before == '.') {
        kind = CodeTokenKind.field;
      } else if ((followsType ||
              const {'final', 'var', 'const'}.contains(before)) &&
          const {';', '=', ',', ')', '}', 'in'}.contains(after)) {
        if (depth > 0 && followsType && after != 'in') {
          kind = CodeTokenKind.parameter;
          declaredKinds[name] = CodeTokenKind.parameterUse;
        } else if (isConstStatement) {
          kind = CodeTokenKind.constant;
          declaredKinds[name] = kind;
        } else if (indent == 0) {
          kind = CodeTokenKind.global;
          declaredKinds[name] = kind;
        } else if (indent == 2) {
          kind = CodeTokenKind.field;
          declaredKinds[name] = kind;
        } else {
          kind = CodeTokenKind.variable;
          declaredKinds[name] = kind;
        }
      }
      if (kind == null) {
        uses.add(index);
        continue;
      }
      _tokens[index] = CodeToken(kind: kind, text: text);
    }
    for (final index in uses) {
      final String text = _tokens[index].text;
      final String name = text.startsWith(r'$') ? text.substring(1) : text;
      _tokens[index] = CodeToken(
        kind:
            declaredKinds[name] ??
            (name.startsWith('_')
                ? CodeTokenKind.field
                : CodeTokenKind.variable),
        text: text,
      );
    }
  }

  CodeTokenKind _kindOfType(
    String name, {
    required String before,
    required String after,
    required int at,
    required List<int> code,
  }) {
    if (_contractTypes.interfaces.contains(name)) {
      return CodeTokenKind.interfaceType;
    }
    if (_contractTypes.abstractClasses.contains(name)) {
      return CodeTokenKind.abstractType;
    }
    if (before == 'class') return CodeTokenKind.classType;
    final bool isConstructed =
        after == '(' ||
        (after == '.' &&
            at + 3 < code.length &&
            _tokens[code[at + 3]].text == '(' &&
            const {'new', 'const'}.contains(before));
    return isConstructed ? CodeTokenKind.constructor : CodeTokenKind.classType;
  }

  /// Whether the code token at [at] is the last of a type, so that the name
  /// after it is being declared.
  bool _endsType(List<int> code, int at) {
    if (at < 0) return false;
    final CodeToken token = _tokens[code[at]];
    if (token.text == 'void' || token.text == 'dynamic') return true;
    // A `?` or `>` of a type sits against it; an operator stands apart.
    if (token.text == '?' || token.text == '>') {
      return code[at] > 0 &&
          _tokens[code[at] - 1].text.trim().isNotEmpty &&
          _tokens[code[at] - 1].text != '=' &&
          _endsType(code, at - 1);
    }
    return _typeName.hasMatch(token.text) || _builtInTypes.contains(token.text);
  }

  /// The spaces before the token at [index] when it starts its line, else -1.
  int _offsetOfLineStart(int index) {
    var spaces = 0;
    for (var earlier = index - 1; earlier >= 0; earlier--) {
      final String text = _tokens[earlier].text;
      if (text == '\n') return spaces;
      if (text.endsWith('\n') || text.trim().isNotEmpty) return -1;
      spaces += text.length;
    }
    return spaces;
  }

  /// Dart's block comments nest.
  void _readBlockComment() {
    var depth = 0;
    var end = _position;
    do {
      if (_source.startsWith('/*', end)) {
        depth += 1;
        end += 2;
      } else if (_source.startsWith('*/', end)) {
        depth -= 1;
        end += 2;
      } else {
        end += 1;
      }
    } while (depth > 0 && end < _source.length);
    _emitUpTo(min(end, _source.length), CodeTokenKind.comment);
  }

  /// A string from its [opening] quote, with the code it interpolates colored
  /// as code. A one-line string left open ends with its line.
  void _readString(Match opening) {
    final String quote = opening[1]!;
    final bool isRaw = opening[0]!.startsWith('r');
    var end = opening.end;
    while (end < _source.length) {
      if (_source.startsWith(quote, end)) {
        end += quote.length;
        break;
      }
      if (quote.length == 1 && _source[end] == '\n') break;
      if (!isRaw && _source[end] == r'\') {
        end += 2;
        continue;
      }
      if (!isRaw && _source.startsWith(r'${', end)) {
        _emitUpTo(end, CodeTokenKind.string);
        _emitUpTo(end + 2, CodeTokenKind.brace);
        _readCode(insideInterpolation: true);
        if (_position < _source.length) {
          _emitUpTo(_position + 1, CodeTokenKind.brace);
        }
        end = _position;
        continue;
      }
      final Match? name = isRaw
          ? null
          : _simpleInterpolation.matchAsPrefix(_source, end);
      if (name != null) {
        _emitUpTo(end, CodeTokenKind.string);
        _emitUpTo(name.end, CodeTokenKind.variable);
        end = name.end;
        continue;
      }
      end += 1;
    }
    _emitUpTo(min(end, _source.length), CodeTokenKind.string);
  }

  bool _readMatch(RegExp pattern, CodeTokenKind kind) {
    final Match? match = pattern.matchAsPrefix(_source, _position);
    if (match == null) return false;
    _emitUpTo(match.end, kind);
    return true;
  }

  void _emitUpTo(int end, CodeTokenKind kind) {
    if (end <= _position) return;
    _tokens.add(CodeToken(kind: kind, text: _source.substring(_position, end)));
    _position = end;
  }
}
