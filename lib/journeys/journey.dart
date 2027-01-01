import 'dart:convert';
import 'dart:io';


/// A window a journey is tried or rendered in. Pictures are [pixelRatio] times
/// the window, which is what the evaluator's coordinates count in.
enum JourneySize({
  required final double width,
  required final double height,
  required final double pixelRatio,
  required final double textScale,
  required final bool isPhone,
}) {
  phone(
    width: 430,
    height: 932,
    pixelRatio: 1.5,
    textScale: 21 / 17,
    isPhone: true,
  ),
  narrow(width: 820, height: 900, pixelRatio: 1, textScale: 1, isPhone: false),
  wide(width: 1440, height: 900, pixelRatio: 1, textScale: 1, isPhone: false),
}

/// Something I really do in the app: what the evaluator is told, and what is
/// checked by code afterwards. A `journeys/*.json` file.
class const Journey({
  required final String id,

  /// In my words.
  required final String task,

  /// What a user would already know.
  required final String knows,
  required final String world,
  required final JourneySize size,

  /// How often I do it, as a number of times a week.
  required final double timesAWeek,

  /// The intended outcome of the product guide it serves.
  required final String serves,

  /// Facts a right answer states, each as a regular expression, case ignored.
  required final List<String> answerStates,

  /// Facts the screens on the way have to show, as regular expressions.
  required final List<String> screensShow,

  /// What the task has to have done to the sample world, as regular
  /// expressions over its record of effects. Empty when it only reads.
  required final List<String> effects,

  /// Code whose change can change the result, relative to the app.
  required final List<String> codePaths,
}) {
  factory fromJson(Map<String, dynamic> json) => Journey(
    id: json['id'] as String,
    task: json['task'] as String,
    knows: json['knows'] as String,
    world: json['world'] as String,
    size: JourneySize.values.byName(json['size'] as String),
    timesAWeek: (json['timesAWeek'] as num).toDouble(),
    serves: json['serves'] as String,
    answerStates: List<String>.from(json['answerStates'] as List? ?? const []),
    screensShow: List<String>.from(json['screensShow'] as List? ?? const []),
    effects: List<String>.from(json['effects'] as List? ?? const []),
    codePaths: List<String>.from(json['codePaths'] as List),
  );

  /// The journeys in [folder], by file name.
  static List<Journey> readAll(Directory folder) {
    if (!folder.existsSync()) return [];
    final List<File> files =
        folder
            .listSync()
            .whereType<File>()
            .where((file) => file.path.endsWith('.json'))
            .toList()
          ..sort((first, second) => first.path.compareTo(second.path));
    return [
      for (final file in files)
        Journey.fromJson(
          jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
        ),
    ];
  }

  /// The facts of [patterns] that [text] does not state.
  static List<String> missingFrom(String text, List<String> patterns) => [
    for (final pattern in patterns)
      if (!RegExp(pattern, caseSensitive: false, dotAll: true).hasMatch(text))
        pattern,
  ];
}
