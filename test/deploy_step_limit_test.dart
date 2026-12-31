import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/build/build_locks.dart';
import 'package:workbench/deploy/deploy.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_pipeline.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/projects/workbench_project.dart';

/// Runs the real queue and `deploy.rb`, with the limits cut to two seconds and
/// stand-ins for the steps.
void main() {
  late Directory scratch;

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('deploy_step_limit_');
    addTearDown(() => scratch.deleteSync(recursive: true));
  });

  test('a hung step fails its deploy by name and the next one runs', () async {
    final script = File(path.join(scratch.path, 'deploy.rb'))
      ..writeAsStringSync('''
load '${File('deploy.rb').absolute.path}'
DeployStepLimit.send(:remove_const, :SHORTEST_LIMIT)
DeployStepLimit::SHORTEST_LIMIT = 2
DeployStepLimit.send(:remove_const, :HEADROOM)
DeployStepLimit::HEADROOM = 0

class MacosDeployer
  def exclude_fingerprints_from_git = nil
  # A build may outlast every limit.
  def build_macos = sleep(File.basename(Dir.pwd) == "slow_build" ? 3 : 0)
  def resolve_dependencies = nil
  def record_installed_source = nil
  # The child holds the log open, as a hung device check does.
  def copy_to_applications
    shell!("sleep 600") if File.basename(Dir.pwd) == "hung"
  end
end

MacosDeployer.new(force: true).run
''');
    final pipeline = DeployPipeline(
      flutterRoots: const [],
      deployRbPath: script.path,
      buildLocks: BuildLocks(),
      deployScriptExists: () async => true,
      resolveProject: (id) async => WorkbenchProject(
        projectId: id,
        name: id,
        path: (Directory(path.join(scratch.path, id))..createSync()).path,
        platforms: {DeployPlatform.macos},
      ),
    );
    addTearDown(pipeline.dispose);
    final Future<List<DeployJob>> ended = pipeline.jobUpdates
        .where((job) => job.status.isTerminal)
        .distinct((earlier, later) => earlier.jobId == later.jobId)
        .take(2)
        .toList();

    for (final projectId in ['hung', 'slow_build']) {
      await pipeline.startDeploy(
        projectId: projectId,
        deploy: Deploy.full(platform: DeployPlatform.macos, force: true),
      );
    }
    final [hung, next] = await ended;

    expect(hung.projectId, 'hung');
    expect(hung.status, DeployJobStatus.failed);
    expect(
      hung.log,
      matches(RegExp(r'✗ Install failed: hung for \d+s, over its 2s limit')),
    );
    expect(next.projectId, 'slow_build');
    expect(next.status, DeployJobStatus.succeeded);
  });
}
