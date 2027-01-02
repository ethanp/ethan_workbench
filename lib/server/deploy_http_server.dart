import '../checks/test_run_log.dart';
import 'checks_http_routes.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

import '../backups/backup_report_reader.dart';
import '../dashboard/dashboard_recorder.dart';
import '../claude_limits/claude_limits_reader.dart';
import '../factory/factory_command.dart';
import '../build/build_locks.dart';
import '../deploy/deploy_pipeline.dart';
import '../mac_status/mac_status_kind.dart';
import '../mac_status/mac_status_publisher.dart';
import '../run/local_run_registry.dart';
import 'agent_http_routes.dart';
import 'backups_http_routes.dart';
import 'dashboard_http_routes.dart';
import 'factory_http_routes.dart';
import 'build_lock_http_routes.dart';
import 'daemon_restart_after_queue.dart';
import 'deploy_http_routes.dart';
import 'claude_limits_http_routes.dart';
import 'json_http.dart';
import 'listening_tcp_port.dart';
import 'local_run_http_routes.dart';
import 'mac_status_http_routes.dart';
import 'password_auth_middleware.dart';
import 'repo_http_routes.dart';
import 'request_logging.dart';
import 'request_origin.dart';
import 'server_config.dart';
import 'version_header_middleware.dart';

/// The daemon's HTTP API: projects, deploys, local runs, backups, and the repos
/// to commit. Programs on this Mac ask it on loopback, the only address it
/// listens on. The phone's requests come down the Mac link to [buildHandler].
class DeployHttpServer({
  required final ServerConfig config,
  required final DeployPipeline deployPipeline,
  required final LocalRunRegistry localRunRegistry,
  required final BuildLocks buildLocks,
  required final BackupReportReader backupReportReader,
  required final FactoryCommand factoryCommand,
  required final DashboardRecorder dashboardRecorder,
  required final ClaudeLimitsReader claudeLimits,
  required final DaemonRestartAfterQueue restartAfterQueue,
  required final RepoHttpRoutes repoRoutes,
  required final AgentHttpRoutes agentRoutes,
  required final RequestOrigin requestOrigin,

  /// Null while the synced database is not open.
  required final MacStatusPublisher? Function() macStatusPublisher,
}) {
  HttpServer? _httpServer;

  bool get isRunning => _httpServer != null;
  int? get boundPort => _httpServer?.port;

  Handler buildHandler() => Pipeline()
      .addMiddleware(quietRequestLog())
      .addMiddleware(versionHeaderMiddleware())
      .addMiddleware(passwordAuthMiddleware())
      .addHandler(_router.call);

  /// What the API answers for [kind], asked from inside the daemon, so that
  /// what is published is the same report. Throws when it answers an error.
  Future<Map<String, dynamic>> reportOf(MacStatusKind kind) async {
    if (kind.rereadEndpoint case final rereadEndpoint?) {
      await _answerInside('POST', rereadEndpoint);
    }
    return jsonDecode(await _answerInside(kind.method, kind.endpoint))
        as Map<String, dynamic>;
  }

  Future<String> _answerInside(String method, String endpoint) async {
    final Response response = await _router.call(
      Request(method, Uri.http('daemon', endpoint)),
    );
    final String body = await response.readAsString();
    if (response.statusCode == HttpStatus.ok) return body;
    throw HttpException('$endpoint answered ${response.statusCode}: $body');
  }

  late final Router _router = _buildRouter();

  Router _buildRouter() {
    final router = Router()..get('/health', _health);
    DeployHttpRoutes(
      deployPipeline: deployPipeline,
      restartAfterQueue: restartAfterQueue,
      requestOrigin: requestOrigin,
    ).mount(router);
    LocalRunHttpRoutes(
      localRunRegistry: localRunRegistry,
      deployPipeline: deployPipeline,
      requestOrigin: requestOrigin,
    ).mount(router);
    BuildLockHttpRoutes(buildLocks: buildLocks).mount(router);
    BackupsHttpRoutes(backupReportReader: backupReportReader).mount(router);
    FactoryHttpRoutes(factoryCommand: factoryCommand).mount(router);
    DashboardHttpRoutes(
      recorder: dashboardRecorder,
      claudeLimits: claudeLimits,
    ).mount(router);
    ClaudeLimitsHttpRoutes(claudeLimits).mount(router);
    ChecksHttpRoutes(testRunLog: TestRunLog.onThisMac()).mount(router);
    repoRoutes.mount(router);
    agentRoutes.mount(router);
    MacStatusHttpRoutes(publisher: macStatusPublisher).mount(router);
    return router;
  }

  Future<void> start({bool takeOverOccupiedPort = false}) async {
    if (_httpServer != null) return;
    try {
      await _bindHttp();
    } on SocketException catch (error) {
      if (!error.isAddressInUse) rethrow;
      if (!takeOverOccupiedPort) rethrow;
      await config.port.asListeningTcpPort.killOtherListenersTillExit();
      await _bindHttp();
    }
  }

  Future<void> _bindHttp() async {
    try {
      _httpServer = await shelf_io
          .serve(
            buildHandler(),
            InternetAddress.loopbackIPv4,
            config.port,
            shared: true,
          )
          .timeout(const Duration(seconds: 5));
    } on TimeoutException {
      throw TimeoutException('Timed out binding server port ${config.port}');
    }
  }

  Future<void> stop() async {
    final server = _httpServer;
    _httpServer = null;
    await server?.close(force: true);
  }

  Future<Response> _health(Request request) async {
    return jsonOk({
      'ok': true,
      'activeJobId': deployPipeline.activeJob?.jobId,
      'activeLocalRunCount': localRunRegistry.activeCount,
      'restartAfterQueue': restartAfterQueue.scheduled,
    });
  }
}
