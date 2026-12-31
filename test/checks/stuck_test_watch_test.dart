import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/checks/stuck_test_watch.dart';

void main() {
  test('a test that never finishes ends the run', () async {
    final Directory scratch = await Directory.systemTemp.createTemp(
      'stuck-test-watch-',
    );
    addTearDown(() => scratch.delete(recursive: true));
    final report = File(path.join(scratch.path, 'report.jsonl'))
      ..writeAsStringSync(
        [
          {
            'type': 'suite',
            'suite': {'id': 0, 'path': '/app/test/screen_test.dart'},
          },
          {
            'type': 'testStart',
            'test': {'id': 1, 'suiteID': 0, 'name': 'loads icons'},
          },
        ].map(jsonEncode).join('\n'),
      );
    final ended = Completer<int>();
    final said = <String>[];
    final watch = StuckTestWatch(
      report: report,
      stuckAfter: const Duration(milliseconds: 200),
      checkEvery: const Duration(milliseconds: 50),
      log: said.add,
      endTestRun: (testId) async => ended.complete(testId),
    )..start();
    addTearDown(watch.stop);
    expect(await ended.future, 1);
    expect(said.first, contains('"loads icons" in '));
    expect(said.first, contains('app/test/screen_test.dart'));
  });
}
