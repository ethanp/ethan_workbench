/// Tool output nobody acts on in a deploy or run log, so it never reaches one:
///
/// * `flutter pub get`'s report: progress lines, every "newer version
///   available" package, and the `pub outdated` advice. `Got dependencies!`
///   and lines naming a dependency that changed (`> foo 1.2.0 (was 1.1.0)`)
///   are kept.
/// * The linker's "target atom is ambiguous" warning about plugin objects.
/// * xcodebuild complaining that the "Any Mac" placeholder device has no OS
///   version.
/// * Xcode's "invalid character in Bundle Identifier" warning. Apps keep
///   `com.ethan.<folder_name>` (underscore included) because their Application
///   Support data, preferences, and keychain items live under that id.
abstract final class BuildLogChatter() {
  static final _chatterLines = [
    RegExp(r'^Resolving dependencies( in `.+`)?\.\.\.$'),
    RegExp(r'^Downloading packages\.\.\.$'),
    RegExp(r'^No dependencies changed( in `.+`)?\.$'),
    // `  sqlite3 2.9.4 (3.9.1 available)`, `! powersync 1.16.2 (overridden) (2.6.2 available)`
    RegExp(r'^[ !] \S+ \S+( \(overridden\))? \(\S+ available\)$'),
    RegExp(
      r'^\d+ packages? (has|have) newer versions incompatible with '
      r'dependency constraints\.$',
    ),
    RegExp(r'^Try `(flutter|dart) pub outdated` for more information\.$'),
    RegExp(
      r'ld: warning: address=0x[0-9A-Fa-f]+ points before section\(\d+\) '
      r'start and the target atom is ambiguous',
    ),
    RegExp(
      r'xcodebuild\[\d+:\d+\] \[MT\] IDESchemeActionsInvocationRecord: '
      r'Device .* is missing operatingSystemVersion',
    ),
    RegExp(r'^warning: invalid character in Bundle Identifier\.'),
  ];

  /// Line openers that may still turn into chatter, so a partial line starting
  /// with one is held until its newline rather than shown early.
  static const openers = [
    'Resolving dependencies',
    'Downloading packages',
    'No dependencies changed',
    'Try `',
    '  ',
    '! ',
    '/',
    'warning: invalid character in Bundle Identifier',
    // Package counts and xcodebuild's timestamp lead with a digit.
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9',
  ];

  /// [line] without its trailing newline.
  static bool covers(String line) =>
      _chatterLines.any((chatterLine) => chatterLine.hasMatch(line));
}
