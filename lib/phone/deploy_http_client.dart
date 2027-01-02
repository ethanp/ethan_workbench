import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../dashboard/dashboard_report.dart';
import '../factory/factory_report.dart';
import '../idle_cycle/idle_cycles_status.dart';
import '../factory/factory_timeline_record.dart';
import '../factory/release_train.dart';
import '../hand_over/held_checkout.dart';
import '../agents/agent_work.dart';
import '../feedback/feedback_deploy_evidence.dart';
import '../plans/implementation_plan.dart';
import '../checks/slow_checks.dart';
import '../backups/backup_report.dart';
import '../build/build_requester.dart';
import '../server/server_endpoint.dart';
import '../deploy/deploy_errors.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy.dart';
import '../deploy/deploy_queue.dart';
import '../deploy/deploy_run_record.dart';
import '../projects/workbench_project.dart';
import '../run/local_run_state.dart';

const _log = ELogger('DeployServerClient');

/// Longer than [_connectTimeout], so a Mac that never answers is reported as
/// unreachable rather than as a bare [TimeoutException].
const _statusPollTimeout = Duration(seconds: 8);

/// A Mac that is off or off-network never answers the TCP handshake; without
/// a bound the OS waits over a minute before failing.
const _connectTimeout = Duration(seconds: 6);

/// How long after a Workbench Mac install was last seen under way or finished
/// that a silent server still counts as restarting for it. A build and a
/// restart fit well inside it; past it, Workbench did not come back.
const _restartAfterMacInstallWindow = Duration(minutes: 5);

class const ServerRequestException(
  final String message, {
  final int? statusCode,
}) implements Exception {
  @override
  String toString() => message;

  bool get isUnauthorized => statusCode == 401;

  bool get isNotFound => statusCode == 404;
}

/// Why the Mac's server gave no whole answer.
enum ServerUnreachableCause({
  required final String message,
  required final List<String> osErrorSigns,

  /// What the strip under every title says while this is the latest finding.
  /// Null when the failure alone does not show the Mac is out of reach: iOS
  /// also drops connections when the app is suspended, so the next attempt to
  /// connect decides.
  ///
  /// It says only what this device found. The Mac can be on and working while
  /// the phone, away from the home network, gets no answer from it.
  required final String? stripMessage,
}) {
  /// The host answered but nothing listens on the port: the Mac is on and
  /// Workbench is not running.
  workbenchNotRunning(
    message: "Workbench isn't running on the Mac.",
    osErrorSigns: ['Connection refused'],
    stripMessage: "Workbench isn't running · retrying",
  ),

  /// The host is off, asleep, off this network, or its `.local` name no
  /// longer resolves.
  macNotFound(
    message: "Can't reach the Mac.",
    osErrorSigns: [
      'Failed host lookup',
      'No route to host',
      'Network is unreachable',
      'Host is down',
      'Connection timed out',
      'Operation timed out',
      // What HttpClient.connectionTimeout itself reports.
      'HTTP connection timed out',
    ],
    stripMessage: "Can't reach the MacBook · retrying",
  ),

  /// An open connection ended early, as when Workbench on the Mac restarts.
  connectionDropped(
    message: 'The Mac dropped the connection.',
    osErrorSigns: [
      'Connection closed before full header was received',
      'Connection closed while receiving data',
      'Connection reset by peer',
      'Broken pipe',
      'Software caused connection abort',
    ],
    stripMessage: null,
  ),

  /// Either of [workbenchNotRunning] or [connectionDropped] soon after this
  /// device saw Workbench being installed on the Mac, which restarts it. No
  /// OS error says so; the client does.
  workbenchRestarting(
    message: 'Workbench is restarting on the Mac.',
    osErrorSigns: [],
    stripMessage: 'Workbench installed · restarting',
  );

  /// `package:http` flattens the underlying `SocketException` into the
  /// [http.ClientException] message, so the cause is read off that text.
  /// Null when the failure is something else.
  static ServerUnreachableCause? fromClientErrorMessage(String message) {
    for (final cause in values) {
      if (cause.osErrorSigns.any(message.contains)) return cause;
    }
    return null;
  }
}

/// The Mac's server could not be reached. Callers that only show
/// [message] stay readable; screens that know about this type show the
/// fuller [ServerUnreachableNotice].
class ServerUnreachableException({
  required final ServerUnreachableCause cause,
  required final Uri address,

  /// Whether the Mac's Tailscale address was tried besides its home one.
  final bool triedTailscale = false,
}) extends ServerRequestException {
  this : super(cause.message);

  bool get isOnThisMac =>
      address.host == 'localhost' || address.host == '127.0.0.1';
}

/// Long enough for Tailscale to open a path over cellular.
const _macProbeTimeout = Duration(seconds: 3);

/// Sends each request to whichever of the Mac's addresses answers: one that
/// does not find the Mac probes [macRoute] and is sent again if that picks
/// another address. Bounds how long connecting may take, and turns an unreachable server into
/// [ServerUnreachableException] instead of the raw
/// `ClientException with SocketException: Failed host lookup …`, both before
/// the answer starts and while its body arrives. [whyMacIsUnreachable] follows
/// what each request finds. While [isRestartExpected], a server that is not
/// there is reported as restarting.
class _ServerUnreachableAwareClient({
  required final BackendHostResolver macRoute,
  required final bool Function() isRestartExpected,
  required final ValueNotifier<ServerUnreachableCause?> whyMacIsUnreachable,
  http.Client? inner,
}) extends http.BaseClient {
  final http.Client _inner =
      inner ?? IOClient(HttpClient()..connectionTimeout = _connectTimeout);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    try {
      final http.StreamedResponse response = await _sendOverMacRoute(request);
      whyMacIsUnreachable.value = null;
      return http.StreamedResponse(
        response.stream.handleError(
          (Object error) => throw _unreachableOr(error, request.url),
        ),
        response.statusCode,
        contentLength: response.contentLength,
        request: response.request,
        headers: response.headers,
        isRedirect: response.isRedirect,
        persistentConnection: response.persistentConnection,
        reasonPhrase: response.reasonPhrase,
      );
    } on http.ClientException catch (error) {
      throw _unreachableOr(error, request.url);
    }
  }

  Future<http.StreamedResponse> _sendOverMacRoute(
    http.BaseRequest request,
  ) async {
    // Resending is safe for this cause alone: the request never reached a Mac.
    // Every request this client is given is an [http.Request].
    final http.Request original = request as http.Request;
    final http.Request routed = _copyFor(macRoute.currentHost, original);
    try {
      return await _inner.send(routed);
    } on http.ClientException catch (error) {
      if (ServerUnreachableCause.fromClientErrorMessage(error.message) !=
              ServerUnreachableCause.macNotFound ||
          macRoute.candidates.length == 1) {
        rethrow;
      }
      await macRoute.refineByTcpProbe();
      if (macRoute.currentHost == routed.url.host) rethrow;
      return _inner.send(_copyFor(macRoute.currentHost, original));
    }
  }

  http.Request _copyFor(String host, http.Request original) =>
      http.Request(original.method, original.url.replace(host: host))
        ..headers.addAll(original.headers)
        ..bodyBytes = original.bodyBytes;

  /// [error] itself when it is not the Mac failing to answer.
  Object _unreachableOr(Object error, Uri requested) {
    if (error is! http.ClientException) return error;
    final ServerUnreachableCause? found =
        ServerUnreachableCause.fromClientErrorMessage(error.message);
    if (found == null) return error;
    // A Mac that is not found at all says nothing about Workbench.
    final ServerUnreachableCause cause =
        found != ServerUnreachableCause.macNotFound && isRestartExpected()
        ? ServerUnreachableCause.workbenchRestarting
        : found;
    if (cause.stripMessage != null) whyMacIsUnreachable.value = cause;
    return ServerUnreachableException(
      cause: cause,
      address: Uri(
        scheme: requested.scheme,
        host: macRoute.currentHost,
        port: requested.port,
      ),
      triedTailscale: macRoute.candidates.length > 1,
    );
  }

  @override
  void close() => _inner.close();
}

/// HTTP client for the Mac deploy server (projects, deploys, local runs), on
/// the home network or over Tailscale.
class DeployServerClient({
  /// How build lock listings name this app; see [BuildRequester].
  required final String requestedBy,
  String? baseUrl,

  /// Where else the Mac answers. Defaults to [macTailscaleHost] when
  /// [baseUrl] is not given.
  String? tailscaleHost,
  TcpProbe macProbe = const SocketTcpProbe(),
  var String? _bearerToken,
  http.Client? httpClient,
}) {
  final Uri _homeAddress = Uri.parse(baseUrl ?? serverBaseUrl);
  late final BackendHostResolver _macRoute;
  final _whyMacIsUnreachable = ValueNotifier<ServerUnreachableCause?>(null);
  late final http.Client _httpClient;

  this {
    final String awayHost =
        tailscaleHost ?? (baseUrl == null ? macTailscaleHost : '');
    _macRoute = BackendHostResolver(
      candidates: [_homeAddress.host, if (awayHost.isNotEmpty) awayHost],
      probePort: _homeAddress.port,
      probeTimeout: _macProbeTimeout,
      probe: macProbe,
    );
    _httpClient = _ServerUnreachableAwareClient(
      inner: httpClient,
      macRoute: _macRoute,
      whyMacIsUnreachable: _whyMacIsUnreachable,
      isRestartExpected: _isRestartExpected,
    );
  }

  /// The Mac at the address that last answered.
  String get _baseUrl => 'http://${_macRoute.currentHost}:${_homeAddress.port}';

  DateTime? _restartExpectedUntil;
  http.Client? _jobEventsClient;
  http.Client? _runEventsClient;

  String? get bearerToken => _bearerToken;

  /// Set from a request finding the Mac out of reach until one is answered.
  /// Only requests move it, so something has to keep asking while it is shown.
  ValueListenable<ServerUnreachableCause?> get whyMacIsUnreachable =>
      _whyMacIsUnreachable;

  void setBearerToken(String? token) {
    _bearerToken = token;
  }

  /// Aborts an in-flight [watchJobEvents] connection, if any.
  void cancelJobEvents() {
    _jobEventsClient?.close();
    _jobEventsClient = null;
  }

  /// Aborts an in-flight [watchLocalRunEvents] connection, if any.
  void cancelRunEvents() {
    _runEventsClient?.close();
    _runEventsClient = null;
  }

  /// A stream gets a connection of its own, so closing it aborts only that
  /// stream.
  http.Client _newStreamClient() => _ServerUnreachableAwareClient(
    macRoute: _macRoute,
    whyMacIsUnreachable: _whyMacIsUnreachable,
    isRestartExpected: _isRestartExpected,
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

  Map<String, String> get _headers {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      BuildRequester.headerName: requestedBy,
    };
    final token = _bearerToken;
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  Map<String, String> get _sseHeaders {
    final headers = <String, String>{'Accept': 'text/event-stream'};
    final token = _bearerToken;
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  /// A Mac that fell asleep behind an open connection never errors, so
  /// silence past [_statusPollTimeout] counts as not found too.
  Future<http.Response> _pollStatus(String url) => _httpClient
      .get(Uri.parse(url), headers: _headers)
      .timeout(
        _statusPollTimeout,
        onTimeout: () {
          _whyMacIsUnreachable.value = ServerUnreachableCause.macNotFound;
          throw TimeoutException('No answer from $url', _statusPollTimeout);
        },
      );

  Future<void> checkHealth() async {
    final response = await _httpClient.get(
      Uri.parse('$_baseUrl/health'),
      headers: _headers,
    );
    _throwIfFailed(response, 'Health check failed');
  }

  Future<List<WorkbenchProject>> listProjects() async {
    final response = await _httpClient.get(
      Uri.parse('$_baseUrl/projects'),
      headers: _headers,
    );
    _throwIfFailed(response, 'Failed to list projects');
    return _parseProjects(response.body);
  }

  Future<List<WorkbenchProject>> evaluateSourceChanges() async {
    final response = await _httpClient.post(
      Uri.parse('$_baseUrl/projects/evaluate-changes'),
      headers: _headers,
    );
    _throwIfFailed(response, 'Failed to check for source changes');
    return _parseProjects(response.body);
  }

  List<WorkbenchProject> _parseProjects(String body) {
    final payload = jsonDecode(body) as Map<String, dynamic>;
    final projectMaps = payload['projects'] as List<dynamic>;
    return projectMaps
        .map(
          (projectMap) =>
              WorkbenchProject.fromJson(projectMap as Map<String, dynamic>),
        )
        .toList();
  }

  Future<List<FeedbackDeployEvidence>> fetchFeedbackDeployEvidence(
    List<FeedbackDeployRequest> requests,
  ) async {
    final response = await _httpClient
        .post(
          Uri.parse('$_baseUrl/deploy/feedback-evidence'),
          headers: _headers,
          body: jsonEncode(
            requests.map((request) => request.toJson()).toList(),
          ),
        )
        .timeout(_statusPollTimeout);
    _throwIfFailed(response, 'Failed to load feedback deploy evidence');
    return (jsonDecode(response.body)['evidence'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .map(FeedbackDeployEvidence.fromJson)
        .toList();
  }

  Future<DeployJob> startDeploy({
    required String projectId,
    required Deploy deploy,
  }) async {
    final response = await _httpClient.post(
      Uri.parse('$_baseUrl/deploy'),
      headers: _headers,
      body: jsonEncode({'projectId': projectId, 'deploy': deploy.toJson()}),
    );
    if (response.statusCode == 409) {
      final alreadyQueued = _deployAlreadyQueuedFromConflict(response);
      if (alreadyQueued != null) throw alreadyQueued;
      final conflict = _deployAlreadyRunningFromConflict(response);
      if (conflict != null) throw conflict;
    }
    _throwIfFailed(response, 'Failed to start deploy');
    return _jobFromAnswer(jsonDecode(response.body) as Map<String, dynamic>);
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
    final response = await _pollStatus('$_baseUrl/jobs/$jobId');
    _throwIfFailed(response, 'Failed to load job');
    return _jobFromAnswer(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<DeployJob?> fetchActiveJob() async {
    final response = await _pollStatus('$_baseUrl/jobs/active');
    if (response.statusCode == 404) return null;
    _throwIfFailed(response, 'Failed to load active job');
    return _jobFromAnswer(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<DeployQueue> fetchDeployQueue() async {
    final response = await _pollStatus('$_baseUrl/deploy/queue');
    _throwIfFailed(response, 'Failed to load deploy queue');
    final queue = DeployQueue.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
    return DeployQueue(
      waiting: queue.waiting,
      active: queue.active,
      restartAfterQueue:
          queue.restartAfterQueue || await _restartAfterQueueScheduled(),
    );
  }

  Future<bool> _restartAfterQueueScheduled() async {
    final response = await _httpClient.get(
      Uri.parse('$_baseUrl/daemon/restart'),
      headers: _headers,
    );
    if (response.statusCode != 200) return false;
    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    return payload['scheduled'] == true;
  }

  Future<void> cancelQueuedDeploy(String jobId) async {
    final response = await _httpClient.delete(
      Uri.parse('$_baseUrl/deploy/queue/$jobId'),
      headers: _headers,
    );
    _throwIfFailed(response, 'Failed to cancel queued deploy');
  }

  Future<void> cancelDeployJob(String jobId) async {
    final response = await _httpClient.delete(
      Uri.parse('$_baseUrl/jobs/${Uri.encodeComponent(jobId)}/cancel'),
      headers: _headers,
    );
    _throwIfFailed(response, 'Failed to cancel deploy');
  }

  Future<void> cancelOngoingDeploy() async {
    final response = await _httpClient.delete(
      Uri.parse('$_baseUrl/jobs/active'),
      headers: _headers,
    );
    if (response.statusCode == 404) return;
    _throwIfFailed(response, 'Failed to cancel deploy');
  }

  Future<void> reorderQueuedDeploy({
    required String jobId,
    required int toIndex,
  }) async {
    final response = await _httpClient.patch(
      Uri.parse('$_baseUrl/deploy/queue/$jobId'),
      headers: _headers,
      body: jsonEncode({'toIndex': toIndex}),
    );
    _throwIfFailed(response, 'Failed to reorder queued deploy');
  }

  Future<void> startHeldDeploy(String jobId) async {
    final response = await _httpClient.post(
      Uri.parse('$_baseUrl/deploy/queue/$jobId/start-anyway'),
      headers: _headers,
    );
    _throwIfFailed(response, 'Failed to start the held deploy');
  }

  Future<List<DeployRunRecord>> listDeployHistory({
    DateTime? startedBefore,
  }) async {
    final response = await _httpClient.get(
      Uri.parse('$_baseUrl/jobs/history').replace(
        queryParameters: startedBefore == null
            ? null
            : {'startedBefore': '${startedBefore.millisecondsSinceEpoch}'},
      ),
      headers: _headers,
    );
    _throwIfFailed(response, 'Failed to load deploy history');
    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    final runMaps = payload['runs'] as List<dynamic>? ?? const [];
    return runMaps.mapL(
      (runMap) => DeployRunRecord.fromJson(runMap as Map<String, dynamic>),
    );
  }

  Future<BackupReport> fetchBackupReport() async {
    final response = await _httpClient.get(
      Uri.parse('$_baseUrl/backups'),
      headers: _headers,
    );
    _throwIfFailed(response, 'Failed to load backups');
    return BackupReport.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  Future<FactoryReport> fetchFactoryReport() async =>
      FactoryReport.fromJson(await getJson('/factory'));

  Future<ReleaseTrain> fetchReleaseTrain() async =>
      ReleaseTrain.fromJson(await getJson('/factory/release-train'));

  Future<List<TestRun>> fetchTestRuns() async => [
    for (final testRun
        in (await getJson('/factory/test-runs'))['testRuns'] as List<dynamic>)
      TestRun.fromJson(testRun as Map<String, dynamic>),
  ];

  Future<FactoryTimelineRecord> fetchFactoryTimeline({
    required DateTime since,
  }) async => FactoryTimelineRecord.fromJson(
    await getJson('/factory/timeline?since=${since.toUtc().toIso8601String()}'),
  );

  Future<DashboardReport> fetchDashboard() async =>
      DashboardReport.fromJson(await getJson('/dashboard'));

  Future<IdleCyclesStatus> fetchIdleCycles() async =>
      IdleCyclesStatus.fromJson(await getJson('/idle-cycles'));

  Future<IdleCyclesStatus> switchIdleCycles(bool isOn) async =>
      IdleCyclesStatus.fromJson(await postJson('/idle-cycles', {'isOn': isOn}));

  Future<List<HeldCheckout>> fetchHeldCheckouts() async => [
    for (final checkout
        in (await getJson('/factory/held-checkouts'))['checkouts']
            as List<dynamic>)
      HeldCheckout.fromJson(checkout as Map<String, dynamic>),
  ];

  Future<void> handOverCheckout(HeldCheckout checkout) => postJson(
    '/factory/hand-over',
    checkout.toJson(),
    // Making the copy of the code takes a while.
    timeout: const Duration(minutes: 5),
  );

  Future<void> pauseFactory() => _postToFactory('pause');

  Future<void> resumeFactory() => _postToFactory('resume');

  Future<void> stopFactory({String? ownerId}) =>
      _postToFactory('stop', ownerId: ownerId);

  Future<void> _postToFactory(String action, {String? ownerId}) async {
    final response = await _httpClient.post(
      Uri.parse('$_baseUrl/factory/$action'),
      headers: _headers,
      body: jsonEncode({'ownerId': ownerId}),
    );
    _throwIfFailed(response, 'Failed to $action the factory');
  }

  Future<List<ImplementationPlan>> fetchPlans() async {
    final json = await getJson('/plans');
    return [
      for (final plan in json['plans'] as List<dynamic>)
        ImplementationPlan.fromJson(plan as Map<String, dynamic>),
    ];
  }

  Future<OpenAgents> fetchOpenAgents() async =>
      OpenAgents.fromJson(await getJson('/agents'));

  Future<SlowChecks> fetchSlowChecks() async =>
      SlowChecks.fromJson(await getJson('/checks'));

  /// Live job snapshots from `GET /jobs/events` (SSE). Completes when the
  /// connection drops; callers should reconnect while still signed in.
  /// Queue envelope events (`type: queue`) are skipped here — use
  /// [fetchDeployQueue] / poll.
  Stream<DeployJob> watchJobEvents() async* {
    cancelJobEvents();
    final eventsClient = _newStreamClient();
    _jobEventsClient = eventsClient;
    _log.log('opening $_baseUrl/jobs/events');
    try {
      yield* _watchSseJson(
        client: eventsClient,
        path: '/jobs/events',
        parse: (payload) {
          final map = payload as Map<String, dynamic>;
          if (map['type'] == 'queue') return null;
          return _jobFromAnswer(map);
        },
        failureMessage: 'Failed to open job events stream',
        onOpened: (statusCode) {
          _log.log('jobs/events opened status=$statusCode');
        },
        onParseError: (error, stackTrace, payloadPreview) {
          _log.warn(
            'jobs/events parse failed preview=$payloadPreview',
            error,
            stackTrace,
          );
        },
      );
    } finally {
      if (identical(_jobEventsClient, eventsClient)) {
        _jobEventsClient = null;
      }
      eventsClient.close();
      _log.log('jobs/events client closed');
    }
  }

  Future<List<LocalRunState>> fetchLocalRuns() async {
    final response = await _httpClient.get(
      Uri.parse('$_baseUrl/runs'),
      headers: _headers,
    );
    _throwIfFailed(response, 'Failed to load local runs');
    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    final runs = payload['runs'] as List<dynamic>? ?? [];
    return runs.mapL(
      (run) => LocalRunState.fromJson(run as Map<String, dynamic>),
    );
  }

  Stream<LocalRunState> watchLocalRunEvents() async* {
    cancelRunEvents();
    final eventsClient = _newStreamClient();
    _runEventsClient = eventsClient;
    try {
      yield* _watchSseJson(
        client: eventsClient,
        path: '/runs/events',
        parse: (payload) =>
            LocalRunState.fromJson(payload as Map<String, dynamic>),
        failureMessage: 'Failed to open local run events stream',
      );
    } finally {
      if (identical(_runEventsClient, eventsClient)) {
        _runEventsClient = null;
      }
      eventsClient.close();
    }
  }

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
    final response = await _httpClient.post(
      Uri.parse('$_baseUrl/runs/info-logs'),
      headers: _headers,
      body: jsonEncode({
        'projectId': projectId,
        'deviceKey': deviceKey,
        'enabled': enabled,
      }),
    );
    _throwIfFailed(response, 'Failed to switch info logs');
    return LocalRunState.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  Future<String> evaluateInLocalRun({
    required String projectId,
    required String deviceKey,
    required String expression,
    String? librarySuffix,
  }) async {
    final response = await _httpClient.post(
      Uri.parse('$_baseUrl/runs/eval'),
      headers: _headers,
      body: jsonEncode({
        'projectId': projectId,
        'deviceKey': deviceKey,
        'expression': expression,
        'librarySuffix': ?librarySuffix,
      }),
    );
    _throwIfFailed(response, 'Failed to evaluate in the app');
    return (jsonDecode(response.body) as Map<String, dynamic>)['value']
        as String;
  }

  Future<LocalRunState> _postLocalRun(
    String path, {
    required String projectId,
    required String deviceKey,
    required String failureMessage,
  }) async {
    final response = await _httpClient.post(
      Uri.parse('$_baseUrl$path'),
      headers: _headers,
      body: jsonEncode({'projectId': projectId, 'deviceKey': deviceKey}),
    );
    _throwIfFailed(response, failureMessage);
    return LocalRunState.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  Stream<T> _watchSseJson<T>({
    required http.Client client,
    required String path,
    required T? Function(Object? payload) parse,
    required String failureMessage,
    void Function(int statusCode)? onOpened,
    void Function(Object error, StackTrace stackTrace, String payloadPreview)?
    onParseError,
  }) async* {
    final request = http.Request('GET', Uri.parse('$_baseUrl$path'));
    request.headers.addAll(_sseHeaders);
    final streamedResponse = await client.send(request);
    if (streamedResponse.statusCode == 401) {
      throw const ServerRequestException('Unauthorized', statusCode: 401);
    }
    if (streamedResponse.statusCode < 200 ||
        streamedResponse.statusCode >= 300) {
      throw ServerRequestException(
        failureMessage,
        statusCode: streamedResponse.statusCode,
      );
    }
    onOpened?.call(streamedResponse.statusCode);

    final lines = streamedResponse.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    await for (final line in lines) {
      if (!line.startsWith('data:')) continue;
      final payload = line.substring(5).trimLeft();
      if (payload.isEmpty || payload == '[DONE]') continue;
      try {
        final parsed = parse(jsonDecode(payload));
        if (parsed != null) yield parsed;
      } catch (error, stackTrace) {
        final preview = payload.length <= 120
            ? payload
            : '${payload.substring(0, 120)}…';
        onParseError?.call(error, stackTrace, preview);
      }
    }
  }

  /// The JSON object at [path]. Throws [ServerRequestException], with a null
  /// status code when the Mac gave no answer within [timeout].
  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, String>? query,
    Duration timeout = const Duration(minutes: 2),
  }) async => _jsonAnswer(
    await _httpClient
        .get(
          Uri.parse('$_baseUrl$path').replace(queryParameters: query),
          headers: _headers,
        )
        .timeout(timeout, onTimeout: _throwNoAnswer),
  );

  /// As [getJson], sending [body].
  Future<Map<String, dynamic>> postJson(
    String path,
    Map<String, Object?> body, {
    Duration timeout = const Duration(minutes: 2),
  }) async => _jsonAnswer(
    await _httpClient
        .post(
          Uri.parse('$_baseUrl$path'),
          headers: _headers,
          body: jsonEncode(body),
        )
        .timeout(timeout, onTimeout: _throwNoAnswer),
  );

  /// The JSON objects the Mac streams at [path], until it ends the stream.
  /// Cancelling the subscription closes the connection.
  Stream<Map<String, dynamic>> watchJson(
    String path, {
    required Map<String, String> query,
  }) async* {
    final eventsClient = _newStreamClient();
    try {
      yield* _watchSseJson(
        client: eventsClient,
        path: Uri(path: path, queryParameters: query).toString(),
        parse: (payload) => payload as Map<String, dynamic>,
        failureMessage: 'The Mac could not answer',
      );
    } finally {
      eventsClient.close();
    }
  }

  static Never _throwNoAnswer() =>
      throw const ServerRequestException('The Mac took too long to answer.');

  Map<String, dynamic> _jsonAnswer(http.Response response) {
    _throwIfFailed(response, 'The Mac could not answer');
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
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

  void close() {
    cancelJobEvents();
    cancelRunEvents();
    _httpClient.close();
  }
}
