import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../dashboard/dashboard_report.dart';
import '../factory/factory_report.dart';
import '../factory/factory_timeline_record.dart';
import '../factory/release_train.dart';
import '../hand_over/held_checkout.dart';
import '../agents/agent_work.dart';
import '../feedback/feedback_deploy_evidence.dart';
import '../mac_status/mac_status_kind.dart';
import '../plans/implementation_plan.dart';
import '../checks/slow_checks.dart';
import '../backups/backup_report.dart';
import '../build/build_requester.dart';
import '../deploy/deploy_errors.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy.dart';
import '../deploy/deploy_queue.dart';
import '../deploy/deploy_run_record.dart';
import '../projects/source_repos_snapshot.dart';
import '../projects/workbench_project.dart';
import '../run/local_run_state.dart';
import 'daemon_http_client.dart';
import 'route_to_daemon.dart';
import 'server_request_exception.dart';
import '../version_skew/known_names.dart';
import '../version_skew/version_skew_watch.dart';

const _log = ELogger('DeployServerClient');

/// Longer than the 10 seconds or so in which the home server notices that the
/// Mac has gone, so that its answer is what the phone hears.
const _statusPollTimeout = Duration(seconds: 12);
const _readTimeout = Duration(minutes: 2);

/// Three of the signs of life an open event stream carries.
const _eventsSilenceLimit = Duration(seconds: 30);

/// Some commands answer only once they are done, such as checking every app for
/// changes.
const _commandTimeout = Duration(minutes: 5);

/// How long after a Workbench Mac install was last seen under way or finished
/// that a silent server still counts as restarting for it. A build and a
/// restart fit well inside it; past it, Workbench did not come back.
const _restartAfterMacInstallWindow = Duration(minutes: 5);

/// Asks the daemon (projects, deploys, local runs) on behalf of the Mac app or
/// the phone, which differ in their [route].
class DeployServerClient({
  /// How build lock listings name this app; see [BuildRequester].
  required final String requestedBy,
  required final RouteToDaemon route,

  /// Stands in for the network, event streams included.
  final http.Client? _httpClient,
}) {
  final _whyMacIsUnreachable = ValueNotifier<ServerUnreachableException?>(null);
  final _lastAnsweredAt = ValueNotifier<DateTime?>(null);
  late final http.Client _requests = _newHttpClient();

  /// Reads that wait for their answer, by path. Whoever asks the same meanwhile
  /// gets that answer, so polls of a slow or silent Mac do not pile up.
  final Map<String, Future<http.Response>> _readsUnderWay = {};

  DateTime? _restartExpectedUntil;

  /// Set from a request finding the Mac out of reach until one is answered.
  /// Only requests move it, so something has to keep asking while it is shown.
  ValueListenable<ServerUnreachableException?> get whyMacIsUnreachable =>
      _whyMacIsUnreachable;

  /// When the daemon last answered anything; null before it first does.
  ValueListenable<DateTime?> get lastAnsweredAt => _lastAnsweredAt;

  http.Client _newHttpClient() => DaemonHttpClient(
    route: route,
    whyMacIsUnreachable: _whyMacIsUnreachable,
    lastAnsweredAt: _lastAnsweredAt,
    isRestartExpected: _isRestartExpected,
    inner: _httpClient,
  );

  bool _isRestartExpected() =>
      _restartExpectedUntil?.isAfter(clock.now()) ?? false;

  /// Every job the Mac reports passes through here: once Workbench stops
  /// answering it is too late to ask why.
  DeployJob _jobFromAnswer(Map<String, dynamic> jobJson) {
    final job = DeployJob.fromJson(jobJson);
    if (!job.isWorkbenchMacInstall || job.status.isWaiting) return job;
    _restartExpectedUntil = job.status.endedWithoutDeploying
        ? null
        : (job.finishedAt ?? clock.now()).add(_restartAfterMacInstallWindow);
    return job;
  }

  Uri _urlOf(String path) => Uri.parse('${route.baseUrl}$path');

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    BuildRequester.headerName: requestedBy,
    ...route.passwordHeaders,
  };

  /// [path] has its query in it. Throws [ServerUnreachableException], also when
  /// there is no answer within [timeout].
  Future<http.Response> _read(String path, {Duration timeout = _readTimeout}) {
    final Future<http.Response>? underWay = _readsUnderWay[path];
    if (underWay != null) return underWay;
    late final Future<http.Response> answer;
    answer = _send('GET', path, timeout: timeout).whenComplete(() {
      if (identical(_readsUnderWay[path], answer)) _readsUnderWay.remove(path);
    });
    return _readsUnderWay[path] = answer;
  }

  /// As [_read], for what may change something. Sent once, now or never.
  Future<http.Response> _command(
    String method,
    String path, {
    Object? body,
    Duration timeout = _commandTimeout,
  }) => _send(method, path, body: body, timeout: timeout).whenComplete(
    // What was asked before this was done does not show it.
    _readsUnderWay.clear,
  );

  Future<http.Response> _send(
    String method,
    String path, {
    required Duration timeout,
    Object? body,
  }) {
    final gaveUp = Completer<void>();
    final request = http.AbortableRequest(
      method,
      _urlOf(path),
      abortTrigger: gaveUp.future,
    )..headers.addAll(_headers);
    if (body != null) request.body = jsonEncode(body);
    return _requests
        .send(request)
        .then(http.Response.fromStream)
        .timeout(
          timeout,
          onTimeout: () {
            gaveUp.complete();
            throw ServerUnreachableException(
              cause: method == 'GET'
                  ? ServerUnreachableCause.noAnswerInTime
                  : ServerUnreachableCause.outcomeUnknown,
            );
          },
        );
  }

  Future<void> checkHealth() async {
    final response = await _read('/health');
    _throwIfFailed(response, 'Health check failed');
  }

  Future<List<WorkbenchProject>> listProjects() async {
    final response = await _read('/projects');
    _throwIfFailed(response, 'Failed to list projects');
    return _parseProjects(response);
  }

  Future<List<WorkbenchProject>> evaluateSourceChanges() async {
    final response = await _command('POST', '/projects/evaluate-changes');
    _throwIfFailed(response, 'Failed to check for source changes');
    return _parseProjects(response);
  }

  List<WorkbenchProject> _parseProjects(http.Response response) => _readAnswer(
    response,
    (json) =>
        (json['projects'] as List<dynamic>).readEach(WorkbenchProject.fromJson),
  );

  /// Every answer is read here, so that one of another version of Workbench
  /// leaves out what this one does not know, or says that it could not be read.
  T _readAnswer<T>(
    http.Response response,
    T Function(Map<String, dynamic> json) read,
  ) => VersionSkewWatch.ofThisApp.read(
    AnswerWriter.mac,
    () => read(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
    ),
  );

  Future<List<FeedbackDeployEvidence>> fetchFeedbackDeployEvidence(
    List<FeedbackDeployRequest> requests,
  ) async {
    final response = await _command(
      'POST',
      '/deploy/feedback-evidence',
      body: [for (final request in requests) request.toJson()],
      timeout: _statusPollTimeout,
    );
    _throwIfFailed(response, 'Failed to load feedback deploy evidence');
    return _readAnswer(
      response,
      (json) => (json['evidence'] as List<dynamic>).readEach(
        FeedbackDeployEvidence.fromJson,
      ),
    );
  }

  Future<DeployJob> startDeploy({
    required String projectId,
    required Deploy deploy,
  }) async {
    final response = await _command(
      'POST',
      '/deploy',
      body: {'projectId': projectId, 'deploy': deploy.toJson()},
    );
    if (response.statusCode == 409) {
      final alreadyQueued = _deployAlreadyQueuedFromConflict(response);
      if (alreadyQueued != null) throw alreadyQueued;
      final conflict = _deployAlreadyRunningFromConflict(response);
      if (conflict != null) throw conflict;
    }
    _throwIfFailed(response, 'Failed to start deploy');
    return _readAnswer(response, _jobFromAnswer);
  }

  DeployAlreadyQueued? _deployAlreadyQueuedFromConflict(
    http.Response response,
  ) {
    try {
      final payload = jsonDecode(response.body) as Map<String, dynamic>;
      if (payload['alreadyQueued'] != true) return null;
      final jobJson = payload['job'];
      if (jobJson is! Map<String, dynamic>) return null;
      return DeployAlreadyQueued(DeployJob.fromJson(jobJson));
    } catch (_) {
      return null;
    }
  }

  DeployAlreadyRunning? _deployAlreadyRunningFromConflict(
    http.Response response,
  ) {
    try {
      final payload = jsonDecode(response.body) as Map<String, dynamic>;
      final jobJson = payload['job'];
      if (jobJson is! Map<String, dynamic>) return null;
      final job = DeployJob.fromJson(jobJson);
      return DeployAlreadyRunning(
        projectName: job.projectName,
        jobId: job.jobId,
        statusName: job.status.name,
        job: job,
      );
    } catch (_) {
      return null;
    }
  }

  Future<DeployJob> fetchJob(String jobId) async {
    final response = await _read('/jobs/$jobId', timeout: _statusPollTimeout);
    _throwIfFailed(response, 'Failed to load job');
    return _readAnswer(response, _jobFromAnswer);
  }

  Future<DeployJob?> fetchActiveJob() async {
    final response = await _read('/jobs/active', timeout: _statusPollTimeout);
    if (response.statusCode == 404) return null;
    _throwIfFailed(response, 'Failed to load active job');
    return _readAnswer(response, _jobFromAnswer);
  }

  Future<DeployQueue> fetchDeployQueue() async {
    final response = await _read('/deploy/queue', timeout: _statusPollTimeout);
    _throwIfFailed(response, 'Failed to load deploy queue');
    final DeployQueue queue = _readAnswer(response, DeployQueue.fromJson);
    return DeployQueue(
      waiting: queue.waiting,
      active: queue.active,
      restartAfterQueue:
          queue.restartAfterQueue || await _restartAfterQueueScheduled(),
    );
  }

  Future<bool> _restartAfterQueueScheduled() async {
    final response = await _read('/daemon/restart');
    if (response.statusCode != 200) return false;
    return _readAnswer(response, (json) => json['scheduled'] == true);
  }

  Future<void> cancelQueuedDeploy(String jobId) async {
    final response = await _command('DELETE', '/deploy/queue/$jobId');
    _throwIfFailed(response, 'Failed to cancel queued deploy');
  }

  Future<void> cancelDeployJob(String jobId) async {
    final response = await _command(
      'DELETE',
      '/jobs/${Uri.encodeComponent(jobId)}/cancel',
    );
    _throwIfFailed(response, 'Failed to cancel deploy');
  }

  Future<void> cancelOngoingDeploy() async {
    final response = await _command('DELETE', '/jobs/active');
    if (response.statusCode == 404) return;
    _throwIfFailed(response, 'Failed to cancel deploy');
  }

  Future<void> reorderQueuedDeploy({
    required String jobId,
    required int toIndex,
  }) async {
    final response = await _command(
      'PATCH',
      '/deploy/queue/$jobId',
      body: {'toIndex': toIndex},
    );
    _throwIfFailed(response, 'Failed to reorder queued deploy');
  }

  Future<void> startHeldDeploy(String jobId) async {
    final response = await _command(
      'POST',
      '/deploy/queue/$jobId/start-anyway',
    );
    _throwIfFailed(response, 'Failed to start the held deploy');
  }

  Future<List<DeployRunRecord>> listDeployHistory({
    DateTime? startedBefore,
  }) async {
    final response = await _read(
      startedBefore == null
          ? '/jobs/history'
          : '/jobs/history?startedBefore=${startedBefore.millisecondsSinceEpoch}',
    );
    _throwIfFailed(response, 'Failed to load deploy history');
    return _readAnswer(
      response,
      (json) => (json['runs'] as List<dynamic>? ?? const []).readEach(
        DeployRunRecord.fromJson,
      ),
    );
  }

  Future<BackupReport> fetchBackupReport() async {
    final response = await _read('/backups');
    _throwIfFailed(response, 'Failed to load backups');
    return _readAnswer(response, BackupReport.fromJson);
  }

  /// Has the daemon work [kinds] out and publish what changed.
  Future<void> refreshStatus(Set<MacStatusKind> kinds) => postJson(
    '/status/refresh',
    {
      'kinds': [for (final kind in kinds) kind.name],
    },
    (_) {},
    // Checking every app for changes takes some seconds.
    timeout: const Duration(minutes: 1),
  );

  /// The repos as the daemon last counted them.
  Future<SourceReposSnapshot> fetchRepos() =>
      getJson('/repos', SourceReposSnapshot.fromJson);

  /// Has the daemon count them again.
  Future<SourceReposSnapshot> recountRepos() =>
      postJson('/repos/recount', const {}, SourceReposSnapshot.fromJson);

  Future<FactoryReport> fetchFactoryReport() =>
      getJson('/factory', FactoryReport.fromJson);

  Future<ReleaseTrain> fetchReleaseTrain() =>
      getJson('/factory/release-train', ReleaseTrain.fromJson);

  Future<List<TestRun>> fetchTestRuns() => getJson(
    '/factory/test-runs',
    (json) => (json['testRuns'] as List<dynamic>).readEach(TestRun.fromJson),
  );

  Future<FactoryTimelineRecord> fetchFactoryTimeline({
    required DateTime since,
  }) => getJson(
    '/factory/timeline?since=${since.toUtc().toIso8601String()}',
    FactoryTimelineRecord.fromJson,
  );

  Future<DashboardReport> fetchDashboard() =>
      getJson('/dashboard', DashboardReport.fromJson);

  Future<List<HeldCheckout>> fetchHeldCheckouts() => getJson(
    '/factory/held-checkouts',
    (json) =>
        (json['checkouts'] as List<dynamic>).readEach(HeldCheckout.fromJson),
  );

  Future<void> handOverCheckout(HeldCheckout checkout) => postJson(
    '/factory/hand-over',
    checkout.toJson(),
    (_) {},
    // Making the copy of the code takes a while.
    timeout: const Duration(minutes: 5),
  );

  Future<void> pauseFactory() => _postToFactory('pause');

  Future<void> resumeFactory() => _postToFactory('resume');

  Future<void> stopFactory({String? ownerId}) =>
      _postToFactory('stop', ownerId: ownerId);

  Future<void> _postToFactory(String action, {String? ownerId}) async {
    final response = await _command(
      'POST',
      '/factory/$action',
      body: {'ownerId': ownerId},
    );
    _throwIfFailed(response, 'Failed to $action the factory');
  }

  Future<List<ImplementationPlan>> fetchPlans() => getJson(
    '/plans',
    (json) =>
        (json['plans'] as List<dynamic>).readEach(ImplementationPlan.fromJson),
  );

  Future<OpenAgents> fetchOpenAgents() =>
      getJson('/agents', OpenAgents.fromJson);

  Future<SlowChecks> fetchSlowChecks() =>
      getJson('/checks', SlowChecks.fromJson);

  /// Live job snapshots from `GET /jobs/events` (SSE). Ends when the connection
  /// drops. Queue envelope events (`type: queue`) are skipped here: use
  /// [fetchDeployQueue] / poll.
  Stream<DeployJob> watchJobEvents() => _watchEvents(
    '/jobs/events',
    parse: (payload) =>
        payload['type'] == 'queue' ? null : _jobFromAnswer(payload),
  );

  Future<List<LocalRunState>> fetchLocalRuns() async {
    final response = await _read('/runs');
    _throwIfFailed(response, 'Failed to load local runs');
    return _readAnswer(
      response,
      (json) => (json['runs'] as List<dynamic>? ?? const []).readEach(
        LocalRunState.fromJson,
      ),
    );
  }

  Stream<LocalRunState> watchLocalRunEvents() =>
      _watchEvents('/runs/events', parse: LocalRunState.fromJson);

  Future<LocalRunState> startLocalRun({
    required String projectId,
    required String deviceKey,
  }) {
    return _postLocalRun(
      '/runs/start',
      projectId: projectId,
      deviceKey: deviceKey,
      failureMessage: 'Failed to start local run',
    );
  }

  Future<LocalRunState> stopLocalRun({
    required String projectId,
    required String deviceKey,
  }) {
    return _postLocalRun(
      '/runs/stop',
      projectId: projectId,
      deviceKey: deviceKey,
      failureMessage: 'Failed to stop local run',
    );
  }

  Future<LocalRunState> reloadLocalRun({
    required String projectId,
    required String deviceKey,
  }) {
    return _postLocalRun(
      '/runs/reload',
      projectId: projectId,
      deviceKey: deviceKey,
      failureMessage: 'Failed to reload',
    );
  }

  Future<LocalRunState> restartLocalRun({
    required String projectId,
    required String deviceKey,
  }) {
    return _postLocalRun(
      '/runs/restart',
      projectId: projectId,
      deviceKey: deviceKey,
      failureMessage: 'Failed to restart',
    );
  }

  Future<LocalRunState> rebuildLocalRun({
    required String projectId,
    required String deviceKey,
  }) {
    return _postLocalRun(
      '/runs/rebuild',
      projectId: projectId,
      deviceKey: deviceKey,
      failureMessage: 'Failed to rebuild',
    );
  }

  Future<LocalRunState> setLocalRunInfoLogs({
    required String projectId,
    required String deviceKey,
    required bool enabled,
  }) async {
    final response = await _command(
      'POST',
      '/runs/info-logs',
      body: {
        'projectId': projectId,
        'deviceKey': deviceKey,
        'enabled': enabled,
      },
    );
    _throwIfFailed(response, 'Failed to switch info logs');
    return _readAnswer(response, LocalRunState.fromJson);
  }

  Future<String> evaluateInLocalRun({
    required String projectId,
    required String deviceKey,
    required String expression,
    String? librarySuffix,
  }) async {
    final response = await _command(
      'POST',
      '/runs/eval',
      body: {
        'projectId': projectId,
        'deviceKey': deviceKey,
        'expression': expression,
        'librarySuffix': ?librarySuffix,
      },
    );
    _throwIfFailed(response, 'Failed to evaluate in the app');
    return _readAnswer(response, (json) => json['value'] as String);
  }

  Future<LocalRunState> _postLocalRun(
    String path, {
    required String projectId,
    required String deviceKey,
    required String failureMessage,
  }) async {
    final response = await _command(
      'POST',
      path,
      body: {'projectId': projectId, 'deviceKey': deviceKey},
    );
    _throwIfFailed(response, failureMessage);
    return _readAnswer(response, LocalRunState.fromJson);
  }

  /// The events the daemon sends at [path], until the connection ends. Each
  /// listener has a connection of its own, which cancelling closes.
  Stream<T> _watchEvents<T>(
    String path, {
    required T? Function(Map<String, dynamic> payload) parse,
  }) {
    final http.Client eventsClient = _newHttpClient();
    late final StreamSubscription<T> reading;
    late final StreamController<T> events;
    events = StreamController(
      onListen: () => reading = _readEvents(
        eventsClient,
        path,
        parse: parse,
      ).listen(events.add, onError: events.addError, onDone: events.close),
      onCancel: () {
        // Closing ends the read with an error, which nobody is there to hear.
        eventsClient.close();
        reading.cancel().ignore();
      },
    );
    return events.stream;
  }

  Stream<T> _readEvents<T>(
    http.Client eventsClient,
    String path, {
    required T? Function(Map<String, dynamic> payload) parse,
  }) async* {
    // A phone that changed networks can hold a connection that is dead and will
    // never say so. Closing the client ends the read below.
    var silence = Timer(_eventsSilenceLimit, eventsClient.close);
    try {
      final http.StreamedResponse answer = await eventsClient.send(
        http.Request('GET', _urlOf(path))
          ..headers.addAll({..._headers, 'Accept': 'text/event-stream'}),
      );
      silence.cancel();
      if (answer.statusCode != 200) {
        _throwIfFailed(
          await http.Response.fromStream(answer),
          'The Mac could not answer',
        );
      }
      // A daemon from before [DeployHttpSse] sent signs of life has none, and
      // its silence means nothing.
      var sendsSignsOfLife = false;
      await for (final line
          in answer.stream
              .transform(utf8.decoder)
              .transform(const LineSplitter())) {
        if (line.startsWith(':')) sendsSignsOfLife = true;
        if (sendsSignsOfLife) {
          silence.cancel();
          silence = Timer(_eventsSilenceLimit, eventsClient.close);
        }
        if (!line.startsWith('data:')) continue;
        final T? event;
        try {
          event = VersionSkewWatch.ofThisApp.read(
            AnswerWriter.mac,
            () => parse(
              jsonDecode(line.substring('data:'.length))
                  as Map<String, dynamic>,
            ),
          );
        } on Object catch (error, stackTrace) {
          _log.warn('An event of $path cannot be read', error, stackTrace);
          continue;
        }
        if (event != null) yield event;
      }
    } finally {
      silence.cancel();
      eventsClient.close();
    }
  }

  /// What [read] makes of the JSON object at [path]. Throws
  /// [ServerRequestException], also when the Mac gave no answer within
  /// [timeout], and [UnreadableAnswer].
  Future<T> getJson<T>(
    String path,
    T Function(Map<String, dynamic> json) read, {
    Map<String, String>? query,
    Duration timeout = _readTimeout,
  }) async => _jsonAnswer(
    await _read(
      query == null ? path : '$path?${Uri(queryParameters: query).query}',
      timeout: timeout,
    ),
    read,
  );

  /// As [getJson], sending [body]. A command: see [_command].
  Future<T> postJson<T>(
    String path,
    Map<String, Object?> body,
    T Function(Map<String, dynamic> json) read, {
    Duration timeout = _readTimeout,
  }) async => _jsonAnswer(
    await _command('POST', path, body: body, timeout: timeout),
    read,
  );

  /// What [read] makes of each JSON object the Mac streams at [path], until it
  /// ends the stream. Cancelling the subscription closes the connection.
  Stream<T> watchJson<T>(
    String path,
    T Function(Map<String, dynamic> json) read, {
    required Map<String, String> query,
  }) => _watchEvents(
    Uri(path: path, queryParameters: query).toString(),
    parse: read,
  );

  T _jsonAnswer<T>(
    http.Response response,
    T Function(Map<String, dynamic> json) read,
  ) {
    _throwIfFailed(response, 'The Mac could not answer');
    return _readAnswer(response, read);
  }

  void _throwIfFailed(http.Response response, String fallbackMessage) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    String message = fallbackMessage;
    try {
      final payload = jsonDecode(response.body);
      final errorMessage = payload is Map<String, dynamic>
          ? payload['error']
          : null;
      if (errorMessage is String && errorMessage.isNotEmpty) {
        message = errorMessage;
      }
    } on FormatException {
      // Non-JSON error body: keep the caller's fallback message.
    }
    throw ServerRequestException(message, statusCode: response.statusCode);
  }

  /// Event streams close with their listeners.
  void close() => _requests.close();
}
