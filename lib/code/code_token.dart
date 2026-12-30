import 'package:material_ui/material_ui.dart';

/// What a stretch of code is, and how it reads: the owner's IntelliJ scheme
/// ("My Scheme", over Darcula). Keywords are green, so a diff says added or
/// removed with its mark and the line behind it, never with the code's color.
enum CodeTokenKind({
  required final Color color,
  final FontStyle? fontStyle,
  final FontWeight? fontWeight,
}) {
  plain(color: Color(0xFFA9B7C6)),
  keyword(color: Color(0xFF60CC72)),
  classType(color: Color(0xFF7493FF)),
  abstractType(color: Color(0xFF9BD1FF)),
  interfaceType(color: Color(0xFFC4B5FF)),
  constructor(color: Color(0xFFA9A3FF)),
  declaration(color: Color(0xFFFFC66D)),
  staticDeclaration(color: Color(0xFFFFC66D), fontStyle: FontStyle.italic),
  getterDeclaration(color: Color(0xFFDBB9F4), fontStyle: FontStyle.italic),
  call(color: Color(0xFFD5CD1E)),
  variable(color: Color(0xFFC664A3)),
  parameter(color: Color(0xFF63C3E6)),
  parameterUse(color: Color(0xFF9876AA), fontStyle: FontStyle.italic),
  field(color: Color(0xFFBF87E7)),
  constant(color: Color(0xFF9876AA), fontWeight: FontWeight.w700),
  global(color: Color(0xFFA078C6), fontStyle: FontStyle.italic),
  string(color: Color(0xFFECECC9)),
  number(color: Color(0xFF6897BB)),
  comment(color: Color(0xFF808080)),
  docComment(color: Color(0xFF629755)),
  annotation(color: Color(0xFFBBB529)),
  key(color: Color(0xFFF3AC55)),
  brace(color: Color(0xFF988169)),
  bracket(color: Color(0xFFC99253)),
  parenthesis(color: Color(0xFFB06B37)),
  semicolon(color: Color(0xFF958878)),
  comma(color: Color(0xFFB1A28F)),
  dot(color: Color(0xFFD1BFA8));

  /// The kind of a punctuation [character]: greys for the common ones, browns
  /// for brackets. Operators and anything else are [plain].
  static CodeTokenKind ofPunctuation(String character) => switch (character) {
    '{' || '}' => brace,
    '[' || ']' => bracket,
    '(' || ')' => parenthesis,
    ';' => semicolon,
    ',' => comma,
    '.' => dot,
    _ => plain,
  };

  /// Behind a stretch of code.
  static const surface = Color(0xFF121110);

  TextStyle get style =>
      TextStyle(color: color, fontStyle: fontStyle, fontWeight: fontWeight);
}

class const CodeToken({
  required final CodeTokenKind kind,
  required final String text,
}) {
  /// [tokens] cut at their newlines, one list for each line.
  static List<List<CodeToken>> splitIntoLines(List<CodeToken> tokens) {
    final tokenLines = <List<CodeToken>>[[]];
    for (final token in tokens) {
      for (final (index, piece) in token.text.split('\n').indexed) {
        if (index > 0) tokenLines.add([]);
        if (piece.isEmpty) continue;
        tokenLines.last.add(CodeToken(kind: token.kind, text: piece));
      }
    }
    return tokenLines;
  }
}
