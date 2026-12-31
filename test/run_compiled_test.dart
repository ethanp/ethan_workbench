import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

/// `scripts/run-compiled` on a checkout of one tiny program, built for real.
void main() {
  late Directory checkout;

  void writeSource(String relativePath, String contents) {
    File(path.join(checkout.path, relativePath))
      ..createSync(recursive: true)
      ..writeAsStringSync(contents);
  }

  /// Dated ahead of the last build's stamp, however fast the test ran.
  void writeProgram(String body) {
    writeSource('lib/greeting.dart', body);
    File(
      path.join(checkout.path, 'lib/greeting.dart'),
    ).setLastModifiedSync(DateTime.now().add(const Duration(seconds: 2)));
  }

  Future<ProcessResult> runCompiled(List<String> arguments) => Process.run(
    '/bin/bash',
    [path.join(checkout.path, 'scripts/run-compiled'), ...arguments],
  );

  setUp(() {
    checkout = Directory.systemTemp.createTempSync('run_compiled');
    writeSource(
      'scripts/run-compiled',
      File('scripts/run-compiled').readAsStringSync(),
    );
    writeSource('pubspec.yaml', 'name: hello\nenvironment:\n  sdk: ^3.0.0\n');
    writeSource(
      'bin/hello.dart',
      "import '../lib/greeting.dart';\n"
          "void main(List<String> words) => print('\$greeting \${words.join(' ')}');\n",
    );
    writeSource('lib/greeting.dart', "const greeting = 'hello';\n");
    writeSource(
      '.dart_tool/package_config.json',
      '{"configVersion":2,"packages":[{"name":"hello","rootUri":"../",'
          '"packageUri":"lib/","languageVersion":"3.0"}]}',
    );
  });

  tearDown(() => checkout.deleteSync(recursive: true));

  for (final (:label, :options) in [
    (label: 'compiled', options: <String>[]),
    (label: 'on the Dart VM', options: ['--on-dart-vm']),
  ]) {
    test('$label: serves the current source, or the last that compiled, '
        'and keeps build output off stdout', () async {
      final ProcessResult first = await runCompiled([
        ...options,
        'hello',
        '--build',
      ]);
      expect(first.stdout, 'hello --build\n', reason: '${first.stderr}');

      writeProgram("const greeting = 'changed';\n");
      expect((await runCompiled([...options, 'hello'])).stdout, 'changed \n');

      writeProgram('const greeting = ;\n');
      final ProcessResult broken = await runCompiled([...options, 'hello']);
      expect(broken.stdout, 'changed \n');
      expect(broken.stderr, contains('did not compile'));
      expect(
        (await runCompiled([...options, '--build', 'hello'])).exitCode,
        isNot(0),
      );
    });
  }
}
