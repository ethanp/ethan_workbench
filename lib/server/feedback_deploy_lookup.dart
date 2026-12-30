import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../deploy/deploy_checklist.dart';
import '../deploy/deploy_errors.dart';
import '../deploy/deploy_job.dart';
import '../deploy/install.dart';
import '../deploy/deploy_platform.dart';
import '../feedback/feedback_deploy_evidence.dart';
import '../projects/workbench_project.dart';

/// Matches the precise landed files against builds this daemon can identify.
class const FeedbackDeployLookup({
  required final Future<List<WorkbenchProject>> Function() listProjects,
  required final Iterable<DeployJob> Function() activeJobs,
  final Future<DeployJob> Function(String jobId)? fetchJob,
}) {
  Future<List<FeedbackDeployEvidence>> lookup(
    List<FeedbackDeployRequest> requests,
  ) async {
    final byApp = <String, List<FeedbackDeployRequest>>{};
    for (final request in requests) {
      if (request.inputs.isEmpty) continue;
      (byApp[request.app] ??= []).add(request);
    }
    if (byApp.isEmpty) return [];

    final projects = await listProjects();
    final results = <FeedbackDeployEvidence>[];
    for (final project in projects) {
      final app = project.projectId.split('/').first;
      final relevant = byApp[app];
      if (relevant == null) continue;
      for (final platform in project.platforms) {
        final platformName = platform.scriptArgument;
        final installedProof = await _readInputs(
          path.join(project.path, '.deploy_${platformName}_inputs.json'),
        );
        final installedInputs = switch (installedProof['inputs']) {
          final Map<String, dynamic> inputs => inputs,
          _ => installedProof,
        };
        final installedJobId = switch (installedProof['jobId']) {
          final String jobId when installedProof['inputs'] is Map => jobId,
          _ => null,
        };
        final attempt = _InstallAttempt.fromJson(
          await _readInputs(
            path.join(project.path, '.deploy_${platformName}_attempt.json'),
          ),
        );
        final attemptedStage = attempt == null
            ? null
            : await _attemptStage(attempt.jobId, project, platform);
        for (final request in relevant) {
          final matchesAttempt =
              attempt != null &&
              attemptedStage != null &&
              request.matches(attempt.inputs);
          if (!matchesAttempt && !request.matches(installedInputs)) continue;
          results.add(
            FeedbackDeployEvidence(
              feedbackId: request.id,
              projectName: project.name,
              platform: platform,
              stage: matchesAttempt
                  ? attemptedStage
                  : FeedbackDeployStage.installed,
              jobId: matchesAttempt ? attempt.jobId : installedJobId,
            ),
          );
        }
      }
    }
    return results;
  }

  Future<FeedbackDeployStage?> _attemptStage(
    String jobId,
    WorkbenchProject project,
    DeployPlatform platform,
  ) async {
    final active = activeJobs().where((job) => job.jobId == jobId).firstOrNull;
    final getJob = fetchJob;
    final DeployJob? job;
    try {
      job = active ?? await getJob?.call(jobId);
    } on DeployJobNotFound {
      return null;
    }
    if (job == null ||
        job.projectId != project.projectId ||
        job.platform != platform) {
      return null;
    }
    return switch (job.status) {
      DeployJobStatus.running
          when activeJobs().any(
            (active) =>
                active.jobId == jobId &&
                active.checklist.any(
                  (step) =>
                      step.id == InstallStep.phaseId &&
                      step.status == DeployChecklistItemStatus.active,
                ),
          ) =>
        FeedbackDeployStage.installing,
      DeployJobStatus.failed => FeedbackDeployStage.installFailed,
      DeployJobStatus.cancelled => FeedbackDeployStage.cancelled,
      DeployJobStatus.notOnPhone => FeedbackDeployStage.deviceUnavailable,
      _ => null,
    };
  }

  Future<Map<String, dynamic>> _readInputs(String filename) async {
    try {
      return jsonDecode(await File(filename).readAsString())
          as Map<String, dynamic>;
    } on FileSystemException {
      return const {};
    } on FormatException {
      return const {};
    } on TypeError {
      return const {};
    }
  }
}

class const _InstallAttempt({
  required final String jobId,
  required final Map<String, dynamic> inputs,
}) {
  static _InstallAttempt? fromJson(Map<String, dynamic> json) {
    return switch ((json['jobId'], json['inputs'])) {
      (final String jobId, final Map<String, dynamic> inputs) =>
        _InstallAttempt(jobId: jobId, inputs: inputs),
      _ => null,
    };
  }
}
