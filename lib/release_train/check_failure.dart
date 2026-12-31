/// A failing test of a run, as `flutter test` (through the timing script) and
/// `node --test` report it. [file] is relative to the folder the run was in,
/// and null when the report names none.
class const CheckFailure({
  required final String name,
  final String? file,
  final String error = '',
  final String stack = '',
  final String printed = '',
}) {
  static const _exceptionBanner = '══╡ EXCEPTION';
  static final _testFile = RegExp(r'(_test\.dart|\.test\.mjs)$');
  static final _outOfTime = RegExp(
    r'TimeoutException|Had not finished after|timed out after|'
    r'Still running when the run was stopped',
  );
  static final _leakedState = RegExp(
    r'has already been initialized|is already registered|'
    r'already been listened to',
  );

  factory fromJson(Map<String, dynamic> json) => CheckFailure(
    name: json['name'] as String,
    file: json['file'] as String?,
    error: json['error'] as String? ?? '',
    stack: json['stack'] as String? ?? '',
    printed: json['printed'] as String? ?? '',
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'file': ?file,
    'error': error,
    'stack': stack,
    'printed': printed,
  };

  bool get namesTestFile => file != null && _testFile.hasMatch(file!);

  /// Ran out of time, as anything may on an overloaded Mac.
  bool get isOutOfTime => _outOfTime.hasMatch(error);

  /// Says outright that something else set up in the same process what this
  /// sets up, which no load brings about.
  bool get showsLeakedState => _leakedState.hasMatch('$error\n$printed');

  /// From the "failing tests" that end the output of `node --test`.
  static List<CheckFailure> fromNodeOutput(String output) => [
    for (final block
        in output.split(RegExp(r'^test at ', multiLine: true)).skip(1))
      _fromNodeBlock(block.trimRight().split('\n')),
  ];

  static CheckFailure _fromNodeBlock(List<String> lines) => CheckFailure(
    name: (lines.length > 1 ? lines[1] : '')
        .replaceFirst(RegExp(r'^✖ '), '')
        .replaceFirst(RegExp(r' \([\d.]+ms\)$'), ''),
    file: RegExp(r'^(.+?):\d+:\d+$').firstMatch(lines.first)?.group(1),
    error: lines.skip(2).join('\n'),
  );

  String _described(int? mostLines) {
    final List<String> lines = [
      error,
      stack,
      if (printed.startsWith(_exceptionBanner)) printed,
    ].where((part) => part.isNotEmpty).join('\n').trimRight().split('\n');
    return [
      '$name (${file ?? 'file not named'})',
      for (final line in lines.take(mostLines ?? lines.length)) '  $line',
      if (mostLines != null && lines.length > mostLines) '  ...',
    ].join('\n');
  }

  /// For reading: each test's name and file, then its error.
  static String describe(
    List<CheckFailure> failures, {
    int? mostTests,
    int? mostLines,
  }) => [
    for (final failure in failures.take(mostTests ?? failures.length))
      failure._described(mostLines),
    if (mostTests != null && failures.length > mostTests)
      'and ${failures.length - mostTests} more',
  ].join('\n');
}

/// A run of a check that did not pass.
class const FailedRun({
  /// Empty when some failure names none, so that only the whole check can
  /// stand for it.
  final List<String> failedFiles = const [],
  final List<CheckFailure> failures = const [],
  final String output = '',

  /// Whether the Mac was overloaded as the run began or ended.
  final bool isOnOverloadedMac = false,
}) {
  /// Every failure is one an overloaded Mac brings about, so the run says
  /// nothing of the code.
  bool get isOnlyOverload =>
      isOnOverloadedMac &&
      failures.isNotEmpty &&
      failures.every((failure) => failure.isOutOfTime);
}

/// What a whole suite run by the timing script failed with before files of it
/// ran again, and what of that is flaky. An overloaded Mac may leave nothing to
/// call flaky.
class const FailedBeforeRerun({
  /// Failed inside a test bundle and passed alone, so they leak state or lean
  /// on it.
  final List<String> bundledFiles = const [],

  /// Failed on their own, then passed on their own.
  final List<String> otherFiles = const [],

  /// The run crashed, in no known file, and passed on the rerun.
  final bool isCrashPassedOnRerun = false,
  final List<CheckFailure> failures = const [],

  /// What the runs that were rerun printed.
  final String output = '',
}) {
  factory fromJson(Map<String, dynamic> json) => FailedBeforeRerun(
    bundledFiles: (json['bundledFiles'] as List<dynamic>).cast<String>(),
    otherFiles: (json['otherFiles'] as List<dynamic>).cast<String>(),
    isCrashPassedOnRerun: json['isCrashPassedOnRerun'] as bool,
    failures: [
      for (final failure in json['failures'] as List<dynamic>)
        CheckFailure.fromJson(failure as Map<String, dynamic>),
    ],
    output: json['output'] as String,
  );

  Map<String, dynamic> toJson() => {
    'bundledFiles': bundledFiles,
    'otherFiles': otherFiles,
    'isCrashPassedOnRerun': isCrashPassedOnRerun,
    'failures': [for (final failure in failures) failure.toJson()],
    'output': output,
  };
}
