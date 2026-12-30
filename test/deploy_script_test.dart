import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/projects/deploy_source_hasher.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:workbench/tooling/homebrew_ruby.dart';

/// Runs the real `deploy.rb` on a throwaway app, with a fake `flutter` that
/// writes an app bundle holding the source it "compiled", and a throwaway
/// folder in place of /Applications.
void main() {
  late Directory scratch;
  late Directory app;
  late Directory applications;

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('deploy_script_');
    addTearDown(() => scratch.deleteSync(recursive: true));
    app = Directory(path.join(scratch.path, 'Flutter', 'sample'))
      ..createSync(recursive: true);
    applications = Directory(path.join(scratch.path, 'Applications'))
      ..createSync();
    File(path.join(app.path, 'pubspec.yaml'))
        .writeAsStringSync('name: sample\n');
    File(path.join(app.path, 'lib/main.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('one');
  });

  void editSource(String contents) =>
      File(path.join(app.path, 'lib/main.dart')).writeAsStringSync(contents);

  String? installedSource() {
    final installed = File(path.join(applications.path, 'sample.app/source'));
    return installed.existsSync() ? installed.readAsStringSync() : null;
  }

  /// [duringBuild] is shell run once the source has been compiled.
  /// [breakingCopy] makes the copy into Applications stop half way.
  Future<ProcessResult> deploy({
    String duringBuild = '',
    bool buildFails = false,
    bool breakingCopy = false,
    bool fromInstall = false,
    String? stageBuild,
    String? installArtifact,
    String? jobId,
  }) async {
    final fakeFlutter = File(path.join(scratch.path, 'bin/flutter'))
      ..createSync(recursive: true)
      ..writeAsStringSync('''
#!/bin/bash
[ "\$1" = build ] || exit 0
${buildFails ? 'exit 1' : ''}
bundle=build/macos/Build/Products/Profile/sample.app
mkdir -p "\$bundle"
cp lib/main.dart "\$bundle/source"
$duringBuild
''');
    await Process.run('chmod', ['+x', fakeFlutter.path]);
    return Process.run(
      HomebrewRuby.executable,
      [
        '-e',
        '''
load ARGV[0]
class MacosDeployer
  def copy_to_applications = MacosInstall.new("sample", applications_directory: ARGV[1]).run
  def install_artifact_bundle(bundle) = MacosInstall.new("sample", applications_directory: ARGV[1]).run(bundle: bundle)
end
${breakingCopy ? '''
def FileUtils.cp_r(source, destination, **)
  mkdir_p destination
  raise "No space left on device"
end
''' : ''}
MacosDeployer.new(
  force: false,
  from_install: $fromInstall,
  stage_build: ARGV[2].empty? ? nil : ARGV[2],
  install_artifact: ARGV[3].empty? ? nil : ARGV[3]
).run
''',
        File('deploy.rb').absolute.path,
        applications.path,
        stageBuild ?? '',
        installArtifact ?? '',
      ],
      workingDirectory: app.path,
      environment: {
        'PATH': '${path.join(scratch.path, 'bin')}:/usr/bin:/bin',
        'WORKBENCH_DEPLOY_JOB_ID': ?jobId,
      },
    );
  }

  Future<DeploySourceStatus> sourceStatus() => DeploySourceHasher.statusFor(
    projectPath: app.path,
    platform: DeployPlatform.macos,
  );

  test(
    'staged installs use their own bundle and cannot replace a newer one',
    () async {
      final artifact = path.join(scratch.path, 'original');
      final stage = await deploy(stageBuild: artifact);
      expect(stage.exitCode, 0, reason: '${stage.stderr}');
      expect(stage.stdout, contains('DEPLOY_ARTIFACT_READY'));
      expect(installedSource(), isNull);

      editSource('two');
      final newer = path.join(scratch.path, 'newer');
      expect((await deploy(stageBuild: newer)).exitCode, 0);
      final install = await deploy(installArtifact: artifact, buildFails: true);
      expect(install.exitCode, 0, reason: '${install.stderr}');
      expect(installedSource(), 'one');

      final latest = await deploy(installArtifact: newer);
      expect(latest.exitCode, 0, reason: '${latest.stderr}');
      expect(installedSource(), 'two');
      expect((await deploy(installArtifact: artifact)).exitCode, 1);
      expect(installedSource(), 'two');
    },
  );

  test('install attempts and successes carry exact job-bound inputs', () async {
    final artifact = path.join(scratch.path, 'staged-provenance');
    expect((await deploy(stageBuild: artifact)).exitCode, 0);
    final result = await deploy(
      installArtifact: artifact,
      jobId: '1234-abcdef',
    );
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final proof = jsonDecode(
      File(path.join(app.path, '.deploy_macos_inputs.json')).readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(proof['jobId'], '1234-abcdef');
    expect(proof['inputs'], contains('Flutter/sample/lib/main.dart'));
    final attempt = jsonDecode(
      File(path.join(app.path, '.deploy_macos_attempt.json'))
          .readAsStringSync(),
    );
    expect(attempt, proof);
  });

  test(
    'a file written during the build is the only one left unproven',
    () async {
      final result = await deploy(
        // Changing only the mode is what stripping attributes does to a file.
        duringBuild: 'printf two > lib/main.dart; chmod 600 pubspec.yaml',
        jobId: '1234-abcdef',
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final proof = jsonDecode(
        File(path.join(app.path, '.deploy_macos_inputs.json'))
            .readAsStringSync(),
      ) as Map<String, dynamic>;
      expect(proof['inputs'], contains('Flutter/sample/pubspec.yaml'));
      expect(proof['inputs'], isNot(contains('Flutter/sample/lib/main.dart')));
    },
  );

  test('a deploy with no edits meanwhile reads Current', () async {
    final result = await deploy();
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(installedSource(), 'one');
    expect(await sourceStatus(), DeploySourceStatus.unchanged);
    expect((await deploy()).stdout, contains('No changes'));
  });

  test('git never lists the fingerprints a deploy leaves', () async {
    Future<String> git(List<String> args) async =>
        (await Process.run('git', args, workingDirectory: app.path)).stdout
            as String;
    await git(['init', '--quiet']);
    // A list whose last line has no newline must not swallow the new one.
    File(path.join(app.path, '.git/info/exclude'))
      ..createSync(recursive: true)
      ..writeAsStringSync('*.orig');

    await deploy();
    editSource('two');
    await deploy();

    expect(
      File(path.join(app.path, '.deploy_macos_hash')).existsSync(),
      isTrue,
    );
    expect(
      await git(['status', '--porcelain', '--untracked-files=all']),
      isNot(contains('.deploy_')),
    );
    expect(
      File(path.join(app.path, '.git/info/exclude')).readAsStringSync(),
      '*.orig\n.deploy_*_hash\n.deploy_*_installed_build\n'
      '.deploy_*_inputs.json\n.deploy_*_inputs.json.tmp\n'
      '.deploy_*_attempt.json\n.deploy_*_attempt.json.tmp\n',
    );
  });

  test('an edit made during the build still reads Changed', () async {
    await deploy(duringBuild: 'printf two > lib/main.dart');
    expect(installedSource(), 'one');
    expect(await sourceStatus(), DeploySourceStatus.changed);

    await deploy();
    expect(installedSource(), 'two');
    expect(await sourceStatus(), DeploySourceStatus.unchanged);
  });

  test(
    'installing again records the source of the build it installs',
    () async {
      expect((await deploy(breakingCopy: true)).exitCode, isNot(0));
      expect(await sourceStatus(), DeploySourceStatus.neverDeployed);

      editSource('two');
      expect((await deploy(fromInstall: true)).exitCode, 0);
      expect(installedSource(), 'one');
      expect(await sourceStatus(), DeploySourceStatus.changed);

      editSource('one');
      expect(await sourceStatus(), DeploySourceStatus.unchanged);
    },
  );

  test('an older build left by a failed one is not recorded', () async {
    await deploy();
    editSource('two');
    expect((await deploy(buildFails: true)).exitCode, isNot(0));
    await deploy(fromInstall: true);
    expect(installedSource(), 'one');
    expect(await sourceStatus(), DeploySourceStatus.changed);
  });

  test('a copy that fails leaves the installed app working', () async {
    await deploy();
    editSource('two');
    expect((await deploy(breakingCopy: true)).exitCode, isNot(0));
    expect(installedSource(), 'one');
    expect(applications.listSync(), hasLength(1));

    await deploy();
    expect(installedSource(), 'two');
    expect(applications.listSync(), hasLength(1));
  });

  test('an app left open keeps its own files until it quits', () async {
    const executable = 'Contents/MacOS/sample';
    const addExecutable =
        '''
mkdir -p "\$bundle/Contents/MacOS"
printf '#!/bin/bash\\necho open\\nread\\n' > "\$bundle/$executable"
chmod +x "\$bundle/$executable"
''';
    List<String> setAsideSources() => [
      for (final entry in applications.listSync())
        if (path.basename(entry.path).startsWith('.sample.replaced'))
          File(path.join(entry.path, 'source')).readAsStringSync(),
    ];

    await deploy(duringBuild: addExecutable);
    final Process openApp = await Process.start(
      path.join(applications.path, 'sample.app', executable),
      [],
    );
    addTearDown(openApp.kill);
    await openApp.stdout.first;

    for (final source in ['two', 'three']) {
      editSource(source);
      expect((await deploy(duringBuild: addExecutable)).exitCode, 0);
    }
    expect(installedSource(), 'three');
    expect(setAsideSources(), ['one']);

    openApp.kill();
    await openApp.exitCode;
    editSource('four');
    await deploy(duringBuild: addExecutable);
    expect(setAsideSources(), isEmpty);
  });

  test('an install killed mid-swap is put right by the next', () async {
    await deploy();
    Directory(path.join(applications.path, 'sample.app'))
        .renameSync(path.join(applications.path, '.sample.replaced'));
    expect(
      (await deploy(fromInstall: true, breakingCopy: true)).exitCode,
      isNot(0),
    );
    expect(installedSource(), 'one');
  });
}
