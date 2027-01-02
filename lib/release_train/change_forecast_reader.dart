import 'dart:io';

import 'package:path/path.dart' as path;

import '../deploy/deploy_platform.dart';
import '../factory/change_forecast.dart';
import '../finishing/server_step_times.dart';
import '../projects/deploy_source_hasher.dart';
import '../projects/workbench_project.dart';
import 'affected_checks.dart';
import 'feedback_copies.dart';
import 'json_lines.dart';
import 'mac_load.dart';
import 'owed_server_steps.dart';
import 'train_queue.dart';
import 'train_timings.dart';

/// Reads from each open item's copy what the factory will do with what it
/// holds. It keeps no rules of its own: the train says what it checks and
/// deploys, [DeploySourceHasher] what goes into a build, and the finisher what
/// reaches the home server.
class const ChangeForecastReader(
  /// `Active/`.
  final String codeRoot, {
  final MacLoad Function() macLoad = MacLoad.now,
}) {
  /// [appOfItem] is each open item's app, by its id. Items whose copy holds
  /// nothing main lacks have no forecast.
  Future<List<ChangeForecast>> read(Map<String, String> appOfItem) async {
    final FeedbackCopies copies = FeedbackCopies(codeRoot);
    final Map<String, Set<String>> appsByCopy = {};
    for (final MapEntry(key: id, value: app) in appOfItem.entries) {
      try {
        appsByCopy.putIfAbsent(copies.copyNameOf(id), () => {}).add(app);
      } on CannotLand {
        // No session has taken it up.
      }
    }
    final String trainFolder = TrainQueue(copies.root).folder;
    final TrainTimings timings = TrainTimings(
      JsonLines(path.join(trainFolder, 'timings.jsonl')).read(),
    );
    final int packagesAtOnce = macLoad().packagesAtOnce;
    final ServerStepTimes serverTimes = ServerStepTimes(trainFolder);
    final List<ChangeForecast> forecasts = [];
    // Copies share most of what goes into the apps.
    final DeploySourceHashMemo hashMemo = DeploySourceHashMemo();
    for (final MapEntry(key: name, value: apps) in appsByCopy.entries) {
      try {
        final List<String> ids = copies.sharersOf(name);
        final List<String> files = (await copies.changes(ids.first)).files;
        if (files.isEmpty) continue;
        final String folder = path.join(copies.root, name);
        // What ship_feedback names: the sending app.
        final List<String> asked = [
          for (final app in apps) ..._projectIdsOf(folder, app),
        ];
        final AffectedChecks affected = AffectedChecks.of(
          folder,
          files,
          asked: asked,
        );
        final int? trainSeconds = timings.secondsFor(
          affected.checks,
          packagesAtOnce: packagesAtOnce,
        );
        forecasts.add(
          ChangeForecast(
            feedbackIds: ids,
            train: trainSeconds == null
                ? null
                : Duration(seconds: trainSeconds),
            server:
                serverTimes.usual(ServerStep.migration) *
                    files.where(OwedServerSteps.isMigration).length +
                (files.any(OwedServerSteps.isServerFile)
                    ? serverTimes.usual(ServerStep.serverDeploy)
                    : Duration.zero) +
                (files.any(OwedServerSteps.isBankPullFile)
                    ? serverTimes.usual(ServerStep.bankPullDeploy)
                    : Duration.zero),
            deploys: await _deploys(
              folder,
              files,
              affected.appsToInstall(folder, asked),
              hashMemo,
            ),
          ),
        );
      } on Exception catch (error) {
        // A copy being made or removed; the others still get theirs.
        stderr.writeln('No forecast for $name: $error');
      }
    }
    return forecasts;
  }

  /// The app's own project, or those under its `apps/`.
  List<String> _projectIdsOf(String folder, String app) {
    if (AffectedApp.unchanged(folder, app).platforms.isNotEmpty) return [app];
    final appsFolder = Directory(path.join(folder, 'Flutter', app, 'apps'));
    if (!appsFolder.existsSync()) return const [];
    return [
      for (final project in appsFolder.listSync().whereType<Directory>())
        if (path.join(app, 'apps', path.basename(project.path))
            case final String id
            when AffectedApp.unchanged(folder, id).platforms.isNotEmpty)
          id,
    ]..sort();
  }

  Future<List<ForecastDeploy>> _deploys(
    String folder,
    List<String> files,
    List<AffectedApp> apps,
    DeploySourceHashMemo hashMemo,
  ) async => [
    for (final app in apps)
      for (final platform in app.platforms.map(DeployPlatform.values.byName))
        ForecastDeploy(
          projectId: app.id,
          platform: platform,
          build: await _buildOf(folder, files, app.id, platform, hashMemo),
        ),
  ];

  Future<ForecastBuild> _buildOf(
    String folder,
    List<String> files,
    String appId,
    DeployPlatform platform,
    DeploySourceHashMemo hashMemo,
  ) async {
    // Both trees: only the copy has a new file, only main a deleted one.
    for (final root in [folder, codeRoot]) {
      final Set<String> built = (await DeploySourceHasher.sourceFiles(
        projectPath: path.join(root, 'Flutter', appId),
        platform: platform,
        memo: hashMemo,
      )).toSet();
      if (files.any(
        (file) => built.contains(path.normalize(path.join(root, file))),
      )) {
        return ForecastBuild.ofChange;
      }
    }
    final DeploySourceStatus installed = await DeploySourceHasher.statusFor(
      projectPath: path.join(codeRoot, 'Flutter', appId),
      platform: platform,
      memo: hashMemo,
    );
    return installed == DeploySourceStatus.unchanged
        ? ForecastBuild.skipped
        : ForecastBuild.ofEarlierChange;
  }
}
