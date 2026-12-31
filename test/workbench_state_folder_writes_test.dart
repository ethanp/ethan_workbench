import 'dart:io';

import 'package:ethan_utils/ethan_utils.dart';

import 'package:workbench/workbench_state/workbench_state_folder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

void main() {
  late Directory fakePackageRoot;
  late Directory originalWorkingDirectory;

  setUp(() async {
    originalWorkingDirectory = Directory.current;
    fakePackageRoot = await Directory.systemTemp.createTemp('state_folder_');
    File(path.join(fakePackageRoot.path, 'pubspec.yaml'))
        .writeAsStringSync('name: workbench\n');
    Directory.current = fakePackageRoot;
    WorkbenchStateFolder.resetForTest();
  });

  tearDown(() async {
    Directory.current = originalWorkingDirectory;
    WorkbenchStateFolder.resetForTest();
    if (await fakePackageRoot.exists()) {
      await fakePackageRoot.delete(recursive: true);
    }
  });

  File stateFile(String name) =>
      File(path.join(fakePackageRoot.path, '.workbench', name));

  test('concurrent unawaited log appends keep every chunk in order', () async {
    final chunks = [for (var index = 0; index < 200; index++) 'chunk $index\n'];
    await Future.wait(
      chunks.mapL(
        (chunk) =>
            WorkbenchStateFolder.write('deploy.log', chunk, append: true),
      ),
    );

    expect(await stateFile('deploy.log').readAsString(), chunks.join());
  });

  test('truncate queued behind pending appends wins', () async {
    final unawaitedAppend = WorkbenchStateFolder.write(
      'deploy.log',
      'stale run output\n',
      append: true,
    );
    await WorkbenchStateFolder.write('deploy.log', '');
    await unawaitedAppend;

    expect(await stateFile('deploy.log').readAsString(), isEmpty);
  });

  test('a write still waiting its turn lands in the folder it was asked in, '
      'though the working directory has moved', () async {
    final earlierWrite = WorkbenchStateFolder.write('deploy.log', 'first\n');
    final queuedWrite = WorkbenchStateFolder.write('status.json', '{}');
    Directory.current = originalWorkingDirectory;
    WorkbenchStateFolder.resetForTest();
    await Future.wait([earlierWrite, queuedWrite]);

    expect(await stateFile('status.json').readAsString(), '{}');
  });
}
