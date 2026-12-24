import 'package:path/path.dart' as path;

/// A language people write, told apart by file name so it also works on paths
/// from old commits. JSON is left out: here it is almost always tool output.
enum SourceLanguage({
  required final String label,
  final Set<String> extensions = const {},
  final Set<String> fileNames = const {},

  /// Whether a folder in `line_age.yaml` counts files in this language.
  /// Prose counts only when a pattern names it (`rules/**.md`).
  final bool isCode = true,
}) {
  dart(label: 'Dart', extensions: {'.dart'}),
  swift(label: 'Swift', extensions: {'.swift'}),
  kotlin(label: 'Kotlin', extensions: {'.kt', '.kts'}),
  java(label: 'Java', extensions: {'.java'}),
  c(label: 'C', extensions: {'.c', '.h', '.cc', '.cpp', '.hpp', '.m', '.mm'}),
  go(label: 'Go', extensions: {'.go'}),
  rust(label: 'Rust', extensions: {'.rs'}),
  javaScript(label: 'JavaScript', extensions: {'.js', '.mjs', '.cjs', '.jsx'}),
  typeScript(label: 'TypeScript', extensions: {'.ts', '.mts', '.tsx'}),
  python(label: 'Python', extensions: {'.py'}),
  ruby(label: 'Ruby', extensions: {'.rb'}),
  shell(label: 'Shell', extensions: {'.sh', '.bash', '.zsh'}),
  sql(label: 'SQL', extensions: {'.sql'}),
  html(label: 'HTML', extensions: {'.html'}),
  css(label: 'CSS', extensions: {'.css', '.scss'}),
  shader(label: 'Shader', extensions: {'.frag', '.vert', '.glsl', '.metal'}),
  yaml(label: 'YAML', extensions: {'.yaml', '.yml'}),
  docker(
    label: 'Docker',
    extensions: {'.dockerfile'},
    fileNames: {'Dockerfile'},
  ),
  systemd(label: 'systemd', extensions: {'.service', '.timer'}),
  markdown(label: 'Markdown', extensions: {'.md'}, isCode: false);

  /// Null for a file in no language listed here, such as an image or a script
  /// with no extension.
  static SourceLanguage? of(String relativePath) {
    final extension = path.posix.extension(relativePath).toLowerCase();
    final fileName = path.posix.basename(relativePath);
    for (final language in values) {
      if (language.fileNames.contains(fileName)) return language;
      if (language.extensions.contains(extension)) return language;
    }
    return null;
  }
}
