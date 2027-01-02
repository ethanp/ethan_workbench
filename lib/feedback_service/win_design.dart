import 'uml_diagram.dart';

/// Code worth seeing, with where it is from or what it shows.
class const CodeSnippet({
  required final String caption,
  required final String code,

  /// A file ending, such as `dart`, to color it by.
  final String language = 'dart',
}) {
  factory fromJson(Map<String, dynamic> json) => CodeSnippet(
    caption: json.neededText('caption'),
    // Its indentation is its own.
    code: switch (json['code']) {
      final String code when code.trim().isNotEmpty => code.trimRight(),
      _ => throw const FormatException('A snippet needs its code'),
    },
    language: json['language'] as String? ?? 'dart',
  );

  Map<String, Object?> toJson() => {
    'caption': caption,
    'code': code,
    'language': language,
  };
}

/// How the code is, or would be: in words, in code and drawn.
class const DesignSide({
  required final String summary,
  required final List<CodeSnippet> snippets,
  required final UmlDiagram diagram,
}) {
  static const maxSnippets = 4;

  factory fromJson(Map<String, dynamic> json) {
    final snippets = [
      for (final each in json.listed('snippets')) CodeSnippet.fromJson(each),
    ];
    if (snippets.isEmpty || snippets.length > maxSnippets) {
      throw const FormatException(
        'Show 1 to $maxSnippets snippets of how it is, and of how it would be',
      );
    }
    return DesignSide(
      summary: json.neededText('summary'),
      snippets: snippets,
      diagram: switch (json['diagram']) {
        final Map<String, dynamic> diagram => UmlDiagram.fromJson(diagram),
        _ => throw const FormatException(
          'Draw both how it is and how it would be',
        ),
      },
    );
  }

  Map<String, Object?> toJson() => {
    'summary': summary,
    'snippets': [for (final each in snippets) each.toJson()],
    'diagram': diagram.toJson(),
  };

  String get asText => [
    summary,
    for (final snippet in snippets)
      '${snippet.caption}\n```${snippet.language}\n${snippet.code}\n```',
    'Diagram:\n${diagram.asText}',
  ].join('\n\n');
}

/// The design doc of a win: enough to decide on it without opening the code,
/// and to build it from.
class const WinDesign({
  required final String benefit,
  required final String intention,

  /// The domain-driven design in it: whose words and rules move where.
  required final String domain,
  required final DesignSide today,
  required final DesignSide proposed,

  /// What it touches and what could go wrong.
  required final String cost,
}) {
  factory fromJson(Map<String, dynamic> json) {
    DesignSide side(String key) => switch (json[key]) {
      final Map<String, dynamic> side => DesignSide.fromJson(side),
      _ => throw FormatException('$key is needed'),
    };
    return WinDesign(
      benefit: json.neededText('benefit'),
      intention: json.neededText('intention'),
      domain: json.neededText('domain'),
      today: side('today'),
      proposed: side('proposed'),
      cost: json.neededText('cost'),
    );
  }

  Map<String, Object?> toJson() => {
    'benefit': benefit,
    'intention': intention,
    'domain': domain,
    'today': today.toJson(),
    'proposed': proposed.toJson(),
    'cost': cost,
  };

  String get asText => [
    '## Benefit\n$benefit',
    '## Intention\n$intention',
    '## Domain\n$domain',
    '## Today\n${today.asText}',
    '## Proposed\n${proposed.asText}',
    '## Cost\n$cost',
  ].join('\n\n');
}
