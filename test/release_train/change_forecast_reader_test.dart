import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/factory/change_forecast.dart';
import 'package:workbench/finishing/server_step_times.dart';
import 'package:workbench/projects/deploy_source_hasher.dart';
import 'package:workbench/release_train/change_forecast_reader.dart';
import 'package:workbench/release_train/mac_load.dart';

import '../support/git_workspace.dart';

const itemId = 'aaaa1111-0000-0000-0000-000000000000';
const copy = '.feedback_copies/copy_aaaa1111';
const app = 'Flutter/app';

void main() {
  late GitWorkspace workspace;

  setUp(() async {
    workspace = GitWorkspace();
    workspace.repo(app, {
      '.gitignore': '.deploy_*\n',
      'pubspec.yaml': 'name: app\n',
      'lib/main.dart': 'void main() {}\n',
      'macos/Runner.swift': '// runner\n',
      'README.md': 'App\n',
    });
    workspace.write(
      '$app/.deploy_macos_hash',
      await DeploySourceHasher.sourceHash(
        projectPath: workspace.at(app),
        platform: DeployPlatform.macos,
      ),
    );
    Directory(workspace.at('$copy/Flutter')).createSync(recursive: true);
    workspace.git(app, [
      'worktree',
      'add',
      '-q',
      '--detach',
      workspace.at('$copy/$app'),
    ]);
    workspace.write('$copy/.complete', '');
    Link(workspace.at('.feedback_copies/aaaa1111')).createSync('copy_aaaa1111');
    // A train that ran each sort of check took 100s on it.
    workspace.write(
      '.feedback_copies/.release_train/timings.jsonl',
      [
        for (final step in [
          'flutter analyze in $app',
          'flutter build macos in $app',
        ])
          '{"at":"2026-01-01","step":"$step","seconds":100,"passed":true}\n',
        '{"at":"2026-01-01","step":"train of 1","seconds":200}\n',
      ].join(),
    );
  });
  tearDown(() => workspace.delete());

  Future<List<ChangeForecast>> read() => ChangeForecastReader(
    workspace.root,
    macLoad: () => const MacLoad(oneMinute: 2, cores: 8, memoryPressure: 1),
  ).read({itemId: 'app'});

  test('a copy holding nothing main lacks has no forecast', () async {
    expect(await read(), isEmpty);
  });

  test('a docs-only change is checked in no time and builds nothing, and code '
      'added to it then is checked and built', () async {
    workspace.write('$copy/$app/README.md', 'App, documented\n');
    final ChangeForecast documented = (await read()).single;

    expect(documented.feedbackIds, ['aaaa1111']);
    expect(documented.train, Duration.zero);
    expect(documented.deploys.single.build, ForecastBuild.skipped);

    workspace.write('$copy/$app/lib/main.dart', 'void main() => print(1);\n');
    workspace.commit('$copy/$app', 'code');
    final ChangeForecast coded = (await read()).single;

    expect(coded.train, greaterThanOrEqualTo(const Duration(seconds: 100)));
    expect(coded.deploys.single.build, ForecastBuild.ofChange);
  });

  test('a new file and a deleted one both touch the build', () async {
    workspace.write('$copy/$app/lib/added.dart', 'const added = 1;\n');
    expect((await read()).single.deploys.single.build, ForecastBuild.ofChange);

    File(workspace.at('$copy/$app/lib/added.dart')).deleteSync();
    File(workspace.at('$copy/$app/macos/Runner.swift')).deleteSync();
    expect((await read()).single.deploys.single.build, ForecastBuild.ofChange);
  });

  test(
    'a migration and a server file add the finisher’s usual steps',
    () async {
      final times = ServerStepTimes(
        workspace.at('.feedback_copies/.release_train'),
      );
      times.note(ServerStep.migration, const Duration(seconds: 20));
      times.note(ServerStep.serverDeploy, const Duration(seconds: 90));
      workspace.write('$copy/$app/db/migrations/002_add.sql', 'select 1;\n');

      expect((await read()).single.server, const Duration(seconds: 20));
    },
  );

  test('a main ahead of what is installed is told apart', () async {
    workspace.write('$app/lib/main.dart', 'void main() => print(2);\n');
    workspace.commit(app, 'landed, not installed');
    workspace.write('$copy/$app/README.md', 'App, documented\n');

    expect(
      (await read()).single.deploys.single.build,
      ForecastBuild.ofEarlierChange,
    );
  });
}
