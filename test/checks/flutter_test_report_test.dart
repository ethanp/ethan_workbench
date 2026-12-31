import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/checks/flutter_test_report.dart';

String _lines(List<Map<String, Object?>> events) =>
    events.map(jsonEncode).join('\n');

Map<String, Object?> _suite(String file) => {
  'type': 'suite',
  'suite': {'id': 0, 'path': file},
};

Map<String, Object?> _started(
  int id,
  String name, {
  int time = 0,
  List<int> groupIds = const [],
}) => {
  'type': 'testStart',
  'time': time,
  'test': {'id': id, 'suiteID': 0, 'groupIDs': groupIds, 'name': name},
};

Map<String, Object?> _done(int id, {int time = 0, String result = 'success'}) =>
    {'type': 'testDone', 'time': time, 'testID': id, 'result': result};

Map<String, Object?> _group(int id, String name) => {
  'type': 'group',
  'group': {'id': id, 'name': name},
};

void main() {
  const bundle = '.dart_tool/test_bundles/1/plain_bundle_0_test.dart';

  test('a report of a bundle is read back file by file', () {
    final report = FlutterTestReport(
      _lines([
        _suite('/app/$bundle'),
        _group(1, ''),
        _group(2, 'test/a_test.dart'),
        _group(3, 'test/b_test.dart'),
        _started(4, 'test/a_test.dart adds', time: 10, groupIds: [1, 2]),
        _done(4, time: 40),
        _started(5, 'test/b_test.dart removes', time: 40, groupIds: [1, 3]),
        _done(5, time: 45, result: 'failure'),
      ]),
      packageFolder: '/app',
      bundles: {
        bundle: ['test/a_test.dart', 'test/b_test.dart'],
      },
    );
    expect(
      [for (final file in report.files) file.toJson()],
      [
        {
          'file': 'test/a_test.dart',
          'ms': 30,
          'slowestTest': 'adds',
          'slowestTestMs': 30,
        },
        {
          'file': 'test/b_test.dart',
          'ms': 5,
          'slowestTest': 'removes',
          'slowestTestMs': 5,
        },
      ],
    );
    expect(report.failedFiles, {'test/b_test.dart'});
    // A file in a bundle may have tests still to come until the run ends.
    expect(
      {
        for (final MapEntry(:key, :value) in report.progress.entries)
          key: (value.state, value.startedMs),
      },
      {'test/a_test.dart': ('running', 10), 'test/b_test.dart': ('failed', 40)},
    );
  });

  test(
    'a bundle that does not load, or never ends a test, names its files',
    () {
      final report = FlutterTestReport(
        _lines([
          _suite('/app/bundle_test.dart'),
          _started(1, 'loading /app/bundle_test.dart'),
        ]),
        packageFolder: '/app',
        bundles: {
          'bundle_test.dart': ['test/a_test.dart', 'test/b_test.dart'],
        },
      );
      expect(report.failedFiles, {'test/a_test.dart', 'test/b_test.dart'});
    },
  );

  final String failing = _lines([
    _suite('/app/test/screen_test.dart'),
    _started(1, 'loading /app/test/screen_test.dart'),
    _done(1),
    _started(2, 'shows the title'),
    {'type': 'print', 'testID': 2, 'message': 'app log warning'},
    {
      'type': 'print',
      'testID': 2,
      'message':
          '══╡ EXCEPTION CAUGHT BY FLUTTER TEST FRAMEWORK ╞══\n'
          'Expected: one widget',
    },
    {
      'type': 'error',
      'testID': 2,
      'error': 'Test failed. See exception logs above.',
      'stackTrace': '',
    },
    _started(3, 'saves'),
  ]);

  test("a widget test's failure carries the exception it printed", () {
    final failure = FlutterTestReport(
      '$failing\n{"type":"err',
      packageFolder: '/app',
    ).failures().single;
    expect(failure.file, 'test/screen_test.dart');
    expect(failure.printed, startsWith('══╡ EXCEPTION'));
    expect(failure.printed, contains('Expected: one widget'));
  });

  test('a test still running when the run stopped is named', () {
    final failures = FlutterTestReport(
      failing,
      packageFolder: '/app',
    ).failures(unfinishedIds: [3], unfinishedError: 'had not finished');
    expect(failures.map((failure) => failure.name), [
      'shows the title',
      'saves',
    ]);
    expect(failures.last.error, 'had not finished');
  });

  test('a finished test and a compiling file are not unfinished tests', () {
    final report = FlutterTestReport(
      '${_lines([_suite('/app/test/screen_test.dart'), _started(1, 'loading test/screen_test.dart'), _started(2, 'draws'), _done(2), _started(3, 'loads icons')])}\n'
      '{"type":"testDo',
      packageFolder: '/app',
    );
    expect(
      report.unfinishedTests.values.map((test) => (test.name, test.file)),
      [('loads icons', 'test/screen_test.dart')],
    );
  });
}
