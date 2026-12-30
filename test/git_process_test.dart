import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/commit/git_process.dart';

void main() {
  late Directory scratchRepo;

  setUp(() async {
    scratchRepo = Directory.systemTemp.createTempSync('git_process_test');
    await GitProcess.run(['init', '-q'], workingDirectory: scratchRepo.path);
  });

  tearDown(() => scratchRepo.deleteSync(recursive: true));

  test('no more than the limit of gits run at once', () async {
    // Each git marks itself as running, counts the marks, then unmarks.
    const countRunning =
        r'alias.count-running=!mkdir running.$$; ls -d running.* | wc -l; '
        r'sleep 0.3; rmdir running.$$';

    final List<ProcessResult> counts = await Future.wait([
      for (var call = 0; call < GitProcess.maxAtOnce * 3; call++)
        GitProcess.run([
          '-c',
          countRunning,
          'count-running',
        ], workingDirectory: scratchRepo.path),
    ]);

    expect(
      counts.map((count) => int.parse((count.stdout as String).trim())),
      everyElement(inInclusiveRange(1, GitProcess.maxAtOnce)),
    );
    expect(
      counts
          .map((count) => int.parse((count.stdout as String).trim()))
          .reduce(max),
      greaterThan(1),
    );
  });

  test('input reaches git on stdin', () async {
    final ProcessResult hashed = await GitProcess.run(
      ['hash-object', '--stdin'],
      workingDirectory: scratchRepo.path,
      input: 'hello\n',
    );

    expect(hashed.exitCode, 0);
    expect(
      (hashed.stdout as String).trim(),
      'ce013625030ba8dba906f756967f9e9ca394464a',
    );
  });
}
