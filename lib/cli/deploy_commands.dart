import 'dart:convert';
import 'dart:math';

import '../agents/agent_work.dart';
import '../deploy/deployed_changes.dart';
import 'workbench_daemon_client.dart';

/// A parsed `workbench deploy <projectId>... [flags]` line.
class DeployRequest({
  required final List<String> projectIds,
  required final String platform,
  required final bool force,
  required final bool wait,

  /// Do not wait for other sessions' unfinished changes.
  required final bool anyway,
}) {
  static const usage =
      'Usage: workbench deploy <projectId> [projectId ...] '
      '[--ios|--macos] [--force] [--anyway] [--wait]';

  /// Throws [CliUsageException].
  factory parse(List<String> arguments) {
    var platform = 'ios';
    var force = false;
    var wait = false;
    var anyway = false;
    final projectIds = <String>[];
    for (final argument in arguments) {
      switch (argument) {
        case '--ios':
          platform = 'ios';
        case '--macos':
          platform = 'macos';
        case '--force':
          force = true;
        case '--wait':
          wait = true;
        case '--anyway':
          anyway = true;
        case final flag when flag.startsWith('-'):
          throw CommandFailure('Unknown flag: $flag');
        case final projectId:
          projectIds.add(projectId);
      }
    }
    if (projectIds.isEmpty) throw CommandFailure(usage);
    return DeployRequest(
      projectIds: projectIds,
      platform: platform,
      force: force,
      wait: wait,
      anyway: anyway,
    );
  }
}

/// `workbench projects`, `deploy`, `job`, `wait` and `history`: the deploy
/// queue and what has been through it.
class DeployCommands({
  required final WorkbenchDaemonClient daemonClient,
  required final void Function(String line) writeLine,

  /// How long `wait` gives its jobs, together. Several times what one deploy
  /// takes, since they may be behind others in the queue.
  final Duration waitLimit = const Duration(minutes: 30),
}) {
  Future<void> listProjects() async {
    final response = await daemonClient.get('/projects');
    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    for (final project in payload['projects'] as List<dynamic>? ?? const []) {
      final fields = project as Map<String, dynamic>;
      final platforms = (fields['platforms'] as List<dynamic>? ?? const [])
          .join(',');
      writeLine('${fields['projectId']}\t${fields['name']}\t$platforms');
    }
  }

  /// Enqueues one job per project; with `--wait`, then waits for each.
  Future<void> deploy(List<String> arguments) async {
    final request = DeployRequest.parse(arguments);
    final jobIds = <String>[];
    // Several asked for at once are one batch, which a single request may pass.
    final batchId = request.projectIds.length > 1
        ? 'cli-${DateTime.now().microsecondsSinceEpoch}'
        : null;
    for (final projectId in request.projectIds) {
      final job = await _enqueue(projectId, request, batchId: batchId);
      _printJob(job);
      jobIds.add(job['jobId'] as String);
    }
    if (request.wait) await _waitForAll(jobIds);
  }

  /// Waits for jobs already queued, such as the release train's. Gives up
  /// after [waitLimit] with exit code 124, leaving the jobs as they are.
  Future<void> wait(List<String> jobIds) async {
    if (jobIds.isEmpty) {
      throw CommandFailure('Usage: workbench wait <jobId> [jobId ...]');
    }
    await _waitForAll(jobIds, deadline: DateTime.now().add(waitLimit));
  }

  Future<void> _waitForAll(List<String> jobIds, {DateTime? deadline}) async {
    var failedExitCode = 0;
    for (final jobId in jobIds) {
      failedExitCode = max(
        failedExitCode,
        await _waitForJob(jobId, deadline: deadline),
      );
    }
    if (failedExitCode != 0) {
      throw CommandFailure('Deploy failed', exitCode: failedExitCode);
    }
  }

  /// The job queued for this request. When the project already waits in the
  /// queue (a 409 that carries the job), that job. Any other refusal, such as a
  /// paused factory, throws with the daemon's reason.
  Future<Map<String, dynamic>> _enqueue(
    String projectId,
    DeployRequest request, {
    required String? batchId,
  }) async {
    final response = await daemonClient.post(
      '/deploy',
      body: {
        'projectId': projectId,
        'platform': request.platform,
        'force': request.force,
        'anyway': request.anyway,
        'currentInputs': true,
        'batchId': ?batchId,
      },
      conflictOk: true,
    );
    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 409) return payload;
    if (payload['job'] case final Map<String, dynamic> queuedJob) {
      return queuedJob;
    }
    throw CommandFailure(payload['error'] as String);
  }

  /// The job with this id, or the active job when [jobId] is null.
  Future<void> showJob(String? jobId) async {
    final response = await daemonClient.get(
      jobId == null ? '/jobs/active' : '/jobs/$jobId',
      notFoundOk: jobId == null,
      timeout: const Duration(seconds: 5),
    );
    if (response.statusCode == 404) {
      writeLine('no active job');
      return;
    }
    _printJob(jsonDecode(response.body) as Map<String, dynamic>);
  }

  /// The latest deploys that ran, newest first, of one project or of all.
  Future<void> showHistory({String? projectId, int limit = 10}) async {
    final response = await daemonClient.get('/jobs/history');
    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    final runs = (payload['runs'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .where((run) => projectId == null || run['projectId'] == projectId)
        .take(limit);
    for (final run in runs) {
      final startedAt = DateTime.parse(run['startedAt'] as String);
      final finishedAt = run['finishedAt'] as String?;
      final failure = run['failure'] as Map<String, dynamic>?;
      writeLine(
        [
          run['runId'],
          run['projectId'],
          run['platform'],
          run['outcome'],
          'started ${run['startedAt'].toString().substring(0, 19)}',
          if (finishedAt != null)
            'took ${DateTime.parse(finishedAt).difference(startedAt).inSeconds}s',
          ?failure?['reason'],
          if (run['requestedBy'] case final String requestedBy)
            'by $requestedBy',
          if (run['changes'] case final Map<String, dynamic> changes)
            if (DeployedChanges.fromJson(changes) case final deployed
                when deployed.whatChanged.isNotEmpty)
              'new: ${deployed.whatChanged.join('; ')}',
        ].join('\t'),
      );
    }
  }

  /// Stops the active deploy, or removes a waiting job from the queue.
  ///
  /// With no [jobId] it stops the active deploy. The next waiting job still
  /// starts, the same as after a failed deploy; a cancelled job ends as
  /// `cancelled` with exit code 130.
  Future<void> cancel(String? jobId) async {
    if (jobId == null) {
      await daemonClient.delete('/jobs/active');
      writeLine('cancelled the active deploy');
      return;
    }
    final encodedId = Uri.encodeComponent(jobId);
    final response = await daemonClient.delete('/jobs/$encodedId/cancel');
    final result = jsonDecode(response.body) as Map<String, dynamic>;
    if (result['removedFromQueue'] == true) {
      writeLine('removed $jobId from the queue');
    } else {
      writeLine('cancelled $jobId');
    }
  }

  void _printJob(Map<String, dynamic> job) {
    writeLine(
      '${job['jobId']}\t${job['projectId']}\t${job['platform']}\t${job['status']}',
    );
    if (_holdLine(job) case final holdLine?) writeLine(holdLine);
    final checklist = (job['checklist'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    final activeStep = checklist.where((step) => step['status'] == 'active');
    if (activeStep.isNotEmpty) writeLine(activeStep.first['label']);
  }

  /// Null for a job that is not held.
  static String? _holdLine(Map<String, dynamic> job) {
    final hold = job['hold'] as Map<String, dynamic>?;
    if (hold == null) return null;
    return '  held: ${AgentWait.fromJson(hold).caption}. '
        'It deploys by itself after that.';
  }

  /// Prints each status change, and whom a held job waits for; returns 0 for a succeeded job, otherwise
  /// the job's own exit code (or 1). Throws for a job removed from the queue
  /// before it ran.
  Future<int> _waitForJob(String jobId, {DateTime? deadline}) async {
    String? lastStatus;
    String? lastHoldLine;
    void giveUpPastDeadline() {
      if (deadline == null || DateTime.now().isBefore(deadline)) return;
      throw CommandFailure(
        'Gave up after ${waitLimit.inMinutes} minutes: $jobId is still '
        '${lastStatus ?? 'unanswered'}. See `workbench job $jobId`.',
        exitCode: 124,
      );
    }

    while (true) {
      giveUpPastDeadline();
      final response = await daemonClient.getPolling(
        '/jobs/$jobId',
        onRetry: (line) {
          giveUpPastDeadline();
          writeLine(line);
        },
        notFoundOk: true,
      );
      if (response.statusCode == 404) {
        throw CommandFailure('$jobId was removed from the queue before it ran');
      }
      final job = jsonDecode(response.body) as Map<String, dynamic>;
      final status = job['status'] as String;
      if (status != lastStatus) writeLine('$jobId\t$status');
      lastStatus = status;
      final String? holdLine = _holdLine(job);
      if (holdLine != null && holdLine != lastHoldLine) writeLine(holdLine);
      lastHoldLine = holdLine;
      if (status == 'succeeded') return 0;
      if (status == 'notOnPhone') {
        writeLine(
          'Built, not installed: the iPhone is not on the home network or a '
          'cable. This counts as a successful deploy.',
        );
        return 0;
      }
      if (status == 'failed' || status == 'cancelled') {
        final jobExitCode = job['exitCode'];
        return jobExitCode is int && jobExitCode != 0 ? jobExitCode : 1;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  }
}
