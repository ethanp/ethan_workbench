import 'dart:math';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

/// What a stretch of Dart is, and the color it reads in. None is green or red:
/// those say a diff line was added or removed.
enum DartTokenKind({required final Color color}) {
  plain(color: EColors.mono),
  keyword(color: Color(0xFFC792EA)),
  type(color: Color(0xFF5FD7C8)),
  call(color: Color(0xFF82AAFF)),
  string(color: Color(0xFFE5C07B)),
  number(color: Color(0xFFF78C6C)),
  annotation(color: Color(0xFFF0A6CA)),
  comment(color: Color(0xFF7F8BA8)),
}

class const DartToken({
  required final DartTokenKind kind,
  required final String text,
});

/// Reads Dart by its words and punctuation, without parsing it, so a fragment
/// cut out of a file still colors. A capitalized name reads as a type.
class DartLexer._(final String _source) {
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

  static const _lowercaseTypes = {
    'bool',
    'double',
    'dynamic',
    'int',
    'num',
    'void',
  };

  final _tokens = <DartToken>[];
  var _position = 0;

  /// The tokens of each of [sourceLines], which follow one another in a file:
  /// a comment or string left open on one carries on to the next.
  static List<List<DartToken>> tokenizeLines(List<String> sourceLines) {
    final lexer = DartLexer._(sourceLines.join('\n'))
      .._readCode(insideInterpolation: false);
    final tokenLines = <List<DartToken>>[[]];
    for (final token in lexer._tokens) {
      for (final (index, piece) in token.text.split('\n').indexed) {
        if (index > 0) tokenLines.add([]);
        if (piece.isEmpty) continue;
        tokenLines.last.add(DartToken(kind: token.kind, text: piece));
      }
    }
    return tokenLines;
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
      if (_readMatch(_lineComment, DartTokenKind.comment)) continue;
      if (_source.startsWith('/*', _position)) {
        _readBlockComment();
        continue;
      }
      if (_stringStart.matchAsPrefix(_source, _position) case final opening?) {
        _readString(opening);
        continue;
      }
      if (_readMatch(_annotation, DartTokenKind.annotation)) continue;
      if (_readMatch(_number, DartTokenKind.number)) continue;
      if (_word.matchAsPrefix(_source, _position) case final word?) {
        _emitUpTo(word.end, _kindOfWord(word));
        continue;
      }
      _emitUpTo(_position + 1, DartTokenKind.plain);
    }
  }

  DartTokenKind _kindOfWord(Match match) {
    final String word = match[0]!;
    if (_keywords.contains(word)) return DartTokenKind.keyword;
    if (_contextualKeywords.contains(word) &&
        _usedAsName.matchAsPrefix(_source, match.end) == null) {
      return DartTokenKind.keyword;
    }
    if (_lowercaseTypes.contains(word) || _typeName.hasMatch(word)) {
      return DartTokenKind.type;
    }
    if (_argumentsAhead.matchAsPrefix(_source, match.end) != null) {
      return DartTokenKind.call;
    }
    return DartTokenKind.plain;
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
    _emitUpTo(min(end, _source.length), DartTokenKind.comment);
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
        _emitUpTo(end, DartTokenKind.string);
        _emitUpTo(end + 2, DartTokenKind.plain);
        _readCode(insideInterpolation: true);
        if (_position < _source.length) {
          _emitUpTo(_position + 1, DartTokenKind.plain);
        }
        end = _position;
        continue;
      }
      final Match? name = isRaw
          ? null
          : _simpleInterpolation.matchAsPrefix(_source, end);
      if (name != null) {
        _emitUpTo(end, DartTokenKind.string);
        _emitUpTo(name.end, DartTokenKind.plain);
        end = name.end;
        continue;
      }
      end += 1;
    }
    _emitUpTo(min(end, _source.length), DartTokenKind.string);
  }

  bool _readMatch(RegExp pattern, DartTokenKind kind) {
    final Match? match = pattern.matchAsPrefix(_source, _position);
    if (match == null) return false;
    _emitUpTo(match.end, kind);
    return true;
  }

  void _emitUpTo(int end, DartTokenKind kind) {
    if (end <= _position) return;
    _tokens.add(DartToken(kind: kind, text: _source.substring(_position, end)));
    _position = end;
  }
}
