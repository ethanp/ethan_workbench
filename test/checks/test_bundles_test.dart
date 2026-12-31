import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/checks/flutter_test_report.dart';
import 'package:workbench/checks/test_bundles.dart';

const _plain = "void main() { test('adds', () {}); }";
const _widget = "void main() { testWidgets('shows', (tester) async {}); }";

Map<String, String> _many(int count, String source) => {
  for (var index = 0; index < count; index++)
    'test/file_${index}_test.dart': source,
};

void main() {
  late Directory scratch;
  late TestBundler bundler;

  setUp(() async {
    scratch = await Directory.systemTemp.createTemp('test-bundles-');
    bundler = TestBundler(File(path.join(scratch.path, 'unbundled.json')));
  });
  tearDown(() => scratch.delete(recursive: true));

  String packageWith(String name, Map<String, String> sources) {
    final String folder = path.join(scratch.path, name);
    for (final MapEntry(key: file, value: source) in sources.entries) {
      File(path.join(folder, file))
        ..createSync(recursive: true)
        ..writeAsStringSync(source);
    }
    return folder;
  }

  Iterable<String> held(TestBundles bundled) =>
      bundled.bundles.values.expand((files) => files);

  test('a suite is split into bundles, widget tests apart from the rest', () {
    final String folder = packageWith('split', {
      ..._many(12, _plain),
      'test/nested/screen_test.dart': _widget,
      'test/nested/notes.dart': '',
    });
    final TestBundles bundled = bundler.write(folder, project: 'split')!;
    expect(held(bundled), hasLength(13));
    expect(bundled.bundles.length, lessThanOrEqualTo(9));
    for (final MapEntry(key: bundle, value: files) in bundled.bundles.entries) {
      expect(
        bundle.contains('widget'),
        files.contains('test/nested/screen_test.dart'),
      );
      final String source = File(path.join(folder, bundle)).readAsStringSync();
      for (final file in files) {
        expect(source, contains("_testFile('$file'"));
      }
    }
    bundled.remove();
  });

  test('a widget test declared through a wrapper is kept from plain tests', () {
    final String folder = packageWith('wrapped', {
      ..._many(12, _plain),
      'test/dated_test.dart':
          "void main() { testWidgetsAtScreenshotMoment('shows', (tester) async {}); }",
    });
    final TestBundles bundled = bundler.write(folder, project: 'wrapped')!;
    expect(
      bundled.bundles.values.singleWhere(
        (files) => files.contains('test/dated_test.dart'),
      ),
      ['test/dated_test.dart'],
    );
    bundled.remove();
  });

  test('files that cannot share a bundle run on their own', () {
    final String folder = packageWith('alone', {
      ..._many(10, _plain),
      'test/tagged_test.dart': "@Tags(['slow'])\nlibrary;\n$_plain",
      'test/waits_test.dart': 'Future<void> main() async {}',
      'test/leaky_test.dart': _plain,
    });
    bundler.keepUnbundled('alone', ['test/leaky_test.dart']);
    final TestBundles bundled = bundler.write(folder, project: 'alone')!;
    expect(
      bundled.targets.where((target) => !bundled.bundles.containsKey(target)),
      ['test/leaky_test.dart', 'test/tagged_test.dart', 'test/waits_test.dart'],
    );
    expect(held(bundled), hasLength(10));
  });

  test('a suite too small to gain, or with a test config, runs as it is', () {
    expect(
      bundler.write(packageWith('small', _many(8, _plain)), project: 'small'),
      isNull,
    );
    final String configured = packageWith('configured', {
      ..._many(12, _plain),
      'test/flutter_test_config.dart': '',
    });
    expect(bundler.write(configured, project: 'configured'), isNull);
  });

  test('a failure in a bundle is said of the file it is in', () {
    final List<Map<String, Object?>> events = [
      {
        'type': 'suite',
        'suite': {'id': 0, 'path': '/app/test/bundle_test.dart'},
      },
      {
        'type': 'group',
        'group': {'id': 1, 'suiteID': 0, 'name': ''},
      },
      {
        'type': 'group',
        'group': {
          'id': 2,
          'suiteID': 0,
          'parentID': 1,
          'name': 'test/a_test.dart',
        },
      },
      {
        'type': 'testStart',
        'test': {
          'id': 3,
          'suiteID': 0,
          'groupIDs': [1, 2],
          'name': 'test/a_test.dart opens',
        },
      },
      {'type': 'error', 'testID': 3, 'error': 'no widget', 'stackTrace': ''},
    ];
    final failure = FlutterTestReport(
      events.map(jsonEncode).join('\n'),
      packageFolder: '/app',
      bundles: {
        'test/bundle_test.dart': ['test/a_test.dart', 'test/b_test.dart'],
      },
    ).failures().single;
    expect(failure.file, 'test/a_test.dart');
    expect(failure.name, 'opens');
  });
}
