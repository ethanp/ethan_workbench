import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/release_train/affected_tests.dart';

import '../support/git_workspace.dart';

const app = 'Flutter/app';
const shared = 'Flutter/shared';

late GitWorkspace workspace;

/// The test files a change to [files], paths under the app's `Flutter/`, picks;
/// null for the whole suite.
List<String>? picked(List<String> files) =>
    AffectedTests(
      root: workspace.root,
      package: app,
      builtFrom: const [shared, app],
    ).reaching([
      for (final file in files)
        (
          file: 'Flutter/$file',
          package: 'Flutter/${file.substring(0, file.indexOf('/'))}',
        ),
    ]);

void main() {
  setUp(() {
    workspace = GitWorkspace();
    final Map<String, String> files = {
      '$shared/pubspec.yaml': 'name: shared\n',
      '$shared/lib/money.dart': '',
      '$app/pubspec.yaml': 'name: app\n',
      '$app/lib/totals.dart':
          "import 'package:shared/money.dart';\nexport 'totals_row.dart';\n",
      '$app/lib/totals_row.dart': '',
      '$app/lib/screen.dart': "part 'screen_header.dart';\n",
      '$app/lib/screen_header.dart': "part of 'screen.dart';\n",
      '$app/lib/unused.dart': '',
      '$app/lib/server.dart': '',
      '$app/bin/server_program.dart': "import 'package:app/server.dart';\n",
      '$app/bin/orphan.dart': '',
      '$app/scripts/start.sh': 'exec "\$HERE/serve.sh"\n',
      '$app/scripts/serve.sh': 'dart run bin/server_program.dart\n',
      '$app/test/totals_test.dart': "import 'package:app/totals.dart';\nimport 'support/fixtures.dart';\n",
      '$app/test/screen_test.dart':
          "import 'package:app/screen.dart'\n    show Screen;\n",
      '$app/test/start_test.dart': "const script = 'scripts/start.sh';\n",
      '$app/test/support/fixtures.dart': '',
    };
    for (final MapEntry(key: file, value: text) in files.entries) {
      workspace.write(file, text);
    }
  });
  tearDown(() => workspace.delete());

  test('a changed file picks the tests that import it, through other files, '
      'exports, parts and packages', () {
    const totals = ['test/totals_test.dart'];
    expect(picked(['app/lib/totals.dart']), totals);
    expect(picked(['app/lib/totals_row.dart']), totals);
    expect(picked(['shared/lib/money.dart']), totals);
    expect(picked(['app/test/support/fixtures.dart']), totals);
    expect(picked(['app/lib/screen_header.dart']), ['test/screen_test.dart']);
    expect(picked(['app/test/screen_test.dart']), ['test/screen_test.dart']);
  });

  test('a program a test starts through scripts counts as imported', () {
    expect(picked(['app/lib/server.dart']), ['test/start_test.dart']);
    expect(picked(['app/bin/server_program.dart']), ['test/start_test.dart']);
  });

  test('a file no test reaches picks none, and a deleted one nothing', () {
    expect(picked(['app/lib/unused.dart']), isEmpty);
    expect(picked(['app/lib/deleted.dart']), isEmpty);
    expect(picked(['app/test/support/deleted.dart']), isEmpty);
    expect(picked(['shared/test/money_test.dart']), isEmpty);
  });

  test('what imports cannot trace takes the whole suite, whatever changed '
      'with it', () {
    for (final untraceable in [
      'app/pubspec.yaml',
      'app/pubspec.lock',
      'shared/pubspec.yaml',
      'app/assets/icon.svg',
      'app/scripts/serve.sh',
      'app/deploy.rb',
      'app/test/goldens/totals.png',
      'app/test/flutter_test_config.dart',
      'app/tool/generate.dart',
    ]) {
      expect(picked(['app/lib/totals.dart', untraceable]), isNull);
    }
    workspace.write('$app/test/support/unimported.dart', '');
    expect(picked(['app/test/support/unimported.dart']), isNull);
    expect(picked(['app/bin/orphan.dart']), isNull);
  });
}
