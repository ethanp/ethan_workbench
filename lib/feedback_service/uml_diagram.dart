/// The UML diagrams a win's design doc may hold, as a session reports them and
/// the apps draw them. Plain data, so that what is stored can always be drawn:
/// one that names something it does not hold is refused when it is reported.
library;

sealed class const UmlDiagram() {
  factory fromJson(Map<String, dynamic> json) => switch (json['kind']) {
    'class' => UmlClassDiagram.fromJson(json),
    'sequence' => UmlSequenceDiagram.fromJson(json),
    final Object? kind => throw FormatException(
      'A diagram is of kind class or sequence, not $kind',
    ),
  };

  Map<String, Object?> toJson();

  /// As a session reads it: one line for each thing drawn.
  String get asText;
}

/// Reading of reported JSON that says what is wrong with it.
extension ReportedJson on Map<String, dynamic> {
  /// The text under [key], trimmed. Throws when it is absent or empty.
  String neededText(String key) => switch (this[key]) {
    final String text when text.trim().isNotEmpty => text.trim(),
    _ => throw FormatException('$key is needed, as text'),
  };

  /// The objects listed under [key]; none when it is absent.
  List<Map<String, dynamic>> listed(String key) => switch (this[key]) {
    null => const [],
    final List<dynamic> list
        when list.every((each) => each is Map<String, dynamic>) =>
      list.cast<Map<String, dynamic>>(),
    _ => throw FormatException('$key must be a list of objects'),
  };

  List<String> texts(String key) => switch (this[key]) {
    null => const [],
    final List<dynamic> list when list.every((each) => each is String) =>
      list.cast<String>(),
    _ => throw FormatException('$key must be a list of text'),
  };
}

class const UmlClass({
  required final String name,

  /// What it is in the domain, such as `aggregate` or `value object`; empty
  /// when that is not worth saying.
  final String stereotype = '',

  /// Its fields and methods worth seeing, each as one line.
  final List<String> members = const [],
}) {
  factory fromJson(Map<String, dynamic> json) => UmlClass(
    name: json.neededText('name'),
    stereotype: (json['stereotype'] as String? ?? '').trim(),
    members: json.texts('members'),
  );

  Map<String, Object?> toJson() => {
    'name': name,
    if (stereotype.isNotEmpty) 'stereotype': stereotype,
    if (members.isNotEmpty) 'members': members,
  };
}

enum UmlRelationKind({required final String said}) {
  /// Holds it as a part that lives and ends with it.
  composition(said: 'owns'),
  association(said: 'knows'),
  dependency(said: 'uses'),
  inheritance(said: 'is a'),
}

/// From one class to another, by their names.
class const UmlRelation({
  required final String from,
  required final String to,
  required final UmlRelationKind kind,
  final String label = '',
}) {
  factory fromJson(Map<String, dynamic> json) => UmlRelation(
    from: json.neededText('from'),
    to: json.neededText('to'),
    kind:
        UmlRelationKind.values.asNameMap()[json['kind'] ?? 'association'] ??
        (throw FormatException(
          'A relation is one of '
          '${UmlRelationKind.values.map((kind) => kind.name).join(', ')}, '
          'not ${json['kind']}',
        )),
    label: (json['label'] as String? ?? '').trim(),
  );

  Map<String, Object?> toJson() => {
    'from': from,
    'to': to,
    'kind': kind.name,
    if (label.isNotEmpty) 'label': label,
  };
}

class const UmlClassDiagram({
  required final List<UmlClass> classes,
  final List<UmlRelation> relations = const [],
}) extends UmlDiagram {
  /// More do not fit a phone, and say less.
  static const maxClasses = 8;

  factory fromJson(Map<String, dynamic> json) {
    final classes = [
      for (final each in json.listed('classes')) UmlClass.fromJson(each),
    ];
    final relations = [
      for (final each in json.listed('relations')) UmlRelation.fromJson(each),
    ];
    final Set<String> names = {for (final each in classes) each.name};
    if (classes.isEmpty || classes.length > maxClasses) {
      throw const FormatException(
        'A class diagram holds 1 to $maxClasses classes',
      );
    }
    if (names.length < classes.length) {
      throw const FormatException('Two classes of a diagram share a name');
    }
    for (final relation in relations) {
      for (final end in [relation.from, relation.to]) {
        if (!names.contains(end)) {
          throw FormatException('A relation names $end, which is no class');
        }
      }
    }
    return UmlClassDiagram(classes: classes, relations: relations);
  }

  @override
  Map<String, Object?> toJson() => {
    'kind': 'class',
    'classes': [for (final each in classes) each.toJson()],
    'relations': [for (final each in relations) each.toJson()],
  };

  @override
  String get asText => [
    for (final each in classes)
      '${each.name}${each.stereotype.isEmpty ? '' : ' <<${each.stereotype}>>'}'
          '${each.members.isEmpty ? '' : ': ${each.members.join('; ')}'}',
    for (final relation in relations)
      '${relation.from} ${relation.kind.said} ${relation.to}'
          '${relation.label.isEmpty ? '' : ' (${relation.label})'}',
  ].join('\n');
}

class const UmlMessage({
  required final String from,
  required final String to,
  required final String label,

  /// An answer to an earlier message, drawn dashed.
  final bool isReply = false,
}) {
  factory fromJson(Map<String, dynamic> json) => UmlMessage(
    from: json.neededText('from'),
    to: json.neededText('to'),
    label: json.neededText('label'),
    isReply: json['isReply'] == true,
  );

  Map<String, Object?> toJson() => {
    'from': from,
    'to': to,
    'label': label,
    if (isReply) 'isReply': true,
  };
}

class const UmlSequenceDiagram({
  required final List<String> participants,

  /// In the order they are sent.
  required final List<UmlMessage> messages,
}) extends UmlDiagram {
  static const maxParticipants = 5;

  factory fromJson(Map<String, dynamic> json) {
    final List<String> participants = json.texts('participants');
    final messages = [
      for (final each in json.listed('messages')) UmlMessage.fromJson(each),
    ];
    if (participants.length < 2 ||
        participants.length > maxParticipants ||
        participants.toSet().length < participants.length) {
      throw const FormatException(
        'A sequence diagram holds 2 to $maxParticipants different '
        'participants',
      );
    }
    if (messages.isEmpty) {
      throw const FormatException('A sequence diagram needs messages');
    }
    for (final message in messages) {
      for (final end in [message.from, message.to]) {
        if (!participants.contains(end)) {
          throw FormatException('A message names $end, which takes no part');
        }
      }
    }
    return UmlSequenceDiagram(participants: participants, messages: messages);
  }

  @override
  Map<String, Object?> toJson() => {
    'kind': 'sequence',
    'participants': participants,
    'messages': [for (final each in messages) each.toJson()],
  };

  @override
  String get asText => [
    for (final message in messages)
      '${message.from} ${message.isReply ? 'answers' : '->'} ${message.to}: '
          '${message.label}',
  ].join('\n');
}
