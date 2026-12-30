import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/deploy/deploy_checklist.dart';
import 'package:workbench/deploy/deploy_errors.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/install.dart';
import 'package:workbench/feedback/feedback_deploy_evidence.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:workbench/server/feedback_deploy_lookup.dart';

void main() {
  test(
    'one install covers three matching items but leaves a later edit unknown',
    () async {
      final root = await Directory.systemTemp.createTemp();
      addTearDown(() => root.delete(recursive: true));
      final project = WorkbenchProject(
        projectId: 'sample',
        name: 'Sample',
        path: root.path,
        platforms: const {DeployPlatform.ios, DeployPlatform.macos},
      );
      final DateTime beganAt = DateTime.now().subtract(
        const Duration(seconds: 2),
      );
      DeployJob? active = DeployJob(
        jobId: 'job',
        projectId: 'sample',
        projectName: 'Sample',
        platform: DeployPlatform.ios,
        force: false,
        status: DeployJobStatus.running,
        log: '',
        createdAt: beganAt,
        startedAt: beganAt,
        checklist: const [
          DeployChecklistItem(
            id: InstallStep.phaseId,
            label: 'Install',
            status: DeployChecklistItemStatus.active,
          ),
        ],
      );
      final files = {
        'Flutter/sample/lib/one.dart': 'one',
        'Flutter/sample/lib/two.dart': 'two',
        'Flutter/sample/lib/three.dart': 'three',
      };
      final requests = [
        for (final entry in files.entries)
          FeedbackDeployRequest(
            id: entry.value,
            app: 'sample',
            inputs: {entry.key: entry.value},
          ),
        const FeedbackDeployRequest(
          id: 'later',
          app: 'sample',
          inputs: {'Flutter/sample/lib/three.dart': 'updated'},
        ),
        const FeedbackDeployRequest(id: 'unknown', app: 'sample', inputs: {}),
      ];
      final attempt = File('${root.path}/.deploy_ios_attempt.json');
      final installedMac = File('${root.path}/.deploy_macos_inputs.json');
      await installedMac.writeAsString(jsonEncode(files));
      DeployJob? finished;
      final lookup = FeedbackDeployLookup(
        listProjects: () async => [project],
        activeJobs: () => [?active],
        fetchJob: (id) async => finished ?? (throw DeployJobNotFound(id)),
      );
      expect(
        (await lookup.lookup(requests)).map((item) => item.platform).toSet(),
        {DeployPlatform.macos},
      );
      final attemptProof = jsonEncode({'inputs': files, 'jobId': 'job'});
      await attempt.writeAsString(attemptProof);

      final evidence = await lookup.lookup(requests);
      expect(evidence, hasLength(6));
      expect(evidence.map((item) => item.feedbackId).toSet(), {
        'one',
        'two',
        'three',
      });
      expect(
        evidence
            .where((item) => item.platform == DeployPlatform.ios)
            .map((item) => item.jobId),
        ['job', 'job', 'job'],
      );
      expect(
        evidence
            .where((item) => item.platform == DeployPlatform.macos)
            .map((item) => item.stage)
            .toSet(),
        {FeedbackDeployStage.installed},
      );

      // Completion without an installed manifest (including an install failure)
      // must never be taken as delivery on that device.
      active = null;
      expect(
        (await lookup.lookup(requests)).map((item) => item.platform).toSet(),
        {DeployPlatform.macos},
      );
      finished = DeployJob(
        jobId: 'job',
        projectId: 'sample',
        projectName: 'Sample',
        platform: DeployPlatform.ios,
        force: false,
        status: DeployJobStatus.failed,
        log: '',
        createdAt: beganAt,
      );
      expect(
        (await lookup.lookup(requests))
            .where((item) => item.platform == DeployPlatform.ios)
            .map((item) => item.stage)
            .toSet(),
        {FeedbackDeployStage.installFailed},
      );
      finished = finished.copyWith(status: DeployJobStatus.cancelled);
      expect(
        (await lookup.lookup(requests))
            .where((item) => item.platform == DeployPlatform.ios)
            .map((item) => item.stage)
            .toSet(),
        {FeedbackDeployStage.cancelled},
      );
      finished = finished.copyWith(status: DeployJobStatus.succeeded);
      await File(
        '${root.path}/.deploy_ios_inputs.json',
      ).writeAsString(jsonEncode({'inputs': files, 'jobId': 'shared-install'}));
      expect(
        (await lookup.lookup(requests))
            .where((item) => item.platform == DeployPlatform.ios)
            .map((item) => item.jobId)
            .toSet(),
        {'shared-install'},
      );
      expect(
        (await lookup.lookup(requests)).map((item) => item.stage).toSet(),
        {FeedbackDeployStage.installed},
      );
    },
  );
}
