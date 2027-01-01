/// One action of a journey and what the screen showed after it, as the journey
/// host reported it. The first step is the look at the screen it starts on.
class const JourneyStep({
  /// The host command, such as `tap`.
  required final String action,

  /// What a tap pressed, by its words, and which of the same words; empty
  /// words where it pressed nothing that has any.
  final String targetLabel = '',
  final int targetIndex = 0,

  /// Where in the picture, for what has no words.
  final double? x,
  final double? y,
  final double? down,
  final String? typed,
  final String screen = '',
  final List<String> text = const [],
  final List<String> effects = const [],
  final String picture = '',
  final int settledAfterMs = 0,
  final int computedMs = 0,
  final int memoryMB = 0,
}) {
  factory fromReply(
    Map<String, dynamic> command,
    Map<String, dynamic> reply,
  ) {
    final target = reply['target'] as Map<String, dynamic>?;
    return JourneyStep(
      action: command['do'] as String,
      targetLabel: target?['label'] as String? ?? '',
      targetIndex: target?['index'] as int? ?? 0,
      x: (command['x'] as num?)?.toDouble(),
      y: (command['y'] as num?)?.toDouble(),
      down: (command['down'] as num?)?.toDouble(),
      typed: command['text'] as String?,
      screen: reply['screen'] as String,
      text: List<String>.from(reply['text'] as List),
      effects: List<String>.from(reply['effects'] as List),
      picture: reply['picture'] as String,
      settledAfterMs: reply['settledAfterMs'] as int,
      computedMs: reply['computedMs'] as int,
      memoryMB: reply['memoryMB'] as int,
    );
  }

  factory fromJson(Map<String, dynamic> json) => JourneyStep(
    action: json['action'] as String,
    targetLabel: json['targetLabel'] as String? ?? '',
    targetIndex: json['targetIndex'] as int? ?? 0,
    x: (json['x'] as num?)?.toDouble(),
    y: (json['y'] as num?)?.toDouble(),
    down: (json['down'] as num?)?.toDouble(),
    typed: json['typed'] as String?,
    screen: json['screen'] as String? ?? '',
    text: List<String>.from(json['text'] as List? ?? const []),
    effects: List<String>.from(json['effects'] as List? ?? const []),
    picture: json['picture'] as String? ?? '',
    settledAfterMs: json['settledAfterMs'] as int? ?? 0,
    computedMs: json['computedMs'] as int? ?? 0,
    memoryMB: json['memoryMB'] as int? ?? 0,
  );

  Map<String, Object?> toJson() => {
    ...toPathJson(),
    'screen': screen,
    'text': text,
    'effects': effects,
    'picture': picture,
    'settledAfterMs': settledAfterMs,
    'computedMs': computedMs,
    'memoryMB': memoryMB,
  };

  /// What a replay needs to do it again.
  Map<String, Object?> toPathJson() => {
    'action': action,
    if (targetLabel.isNotEmpty) ...{
      'targetLabel': targetLabel,
      'targetIndex': targetIndex,
    },
    'x': ?x,
    'y': ?y,
    'down': ?down,
    'typed': ?typed,
  };

  /// The host command that repeats it: a tap finds its words again wherever
  /// they moved to.
  Map<String, Object?> get replayCommand => {
    if (action == 'tap' && targetLabel.isNotEmpty) ...{
      'do': 'tapTarget',
      'label': targetLabel,
      'index': targetIndex,
    } else ...{
      'do': action,
      'x': ?x,
      'y': ?y,
      'down': ?down,
      'text': ?typed,
    },
  };
}

/// What a walk through the app cost, counted from its steps.
extension JourneyEffort on List<JourneyStep> {
  Iterable<JourneyStep> get actions => where((step) => step.action != 'look');

  List<String> get screensVisited {
    final visited = <String>[];
    for (final step in this) {
      if (visited.isEmpty || visited.last != step.screen) {
        visited.add(step.screen);
      }
    }
    return visited;
  }

  /// Returns to a screen already left.
  int get backtracks {
    final List<String> visited = screensVisited;
    return visited.length - visited.toSet().length;
  }

  /// A person's time, estimated from the actions with keystroke-level figures:
  /// 1.35 s to decide, 0.2 s a tap, 1 s a scroll, 0.28 s a character typed.
  double get estimatedPersonSeconds => actions.fold(0, (seconds, step) {
    final double doing = switch (step.action) {
      'scroll' => 1,
      'type' => 0.28 * (step.typed?.length ?? 0),
      _ => 0.2,
    };
    return seconds + 1.35 + doing;
  });

  String get allText => expand((step) => step.text).join('\n');
}
