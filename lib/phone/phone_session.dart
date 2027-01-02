import 'package:flutter/foundation.dart';

import '../build/build_requester.dart';
import '../deploy/deploy_platform.dart';
import '../deploy/deploy_trigger.dart';
import '../run/local_run_registry.dart';
import '../server/daemon_session.dart';
import 'deploy_http_client.dart';
import 'route_to_daemon.dart';
import 'server_request_exception.dart';

/// What the phone asks of the daemon, through the home server.
class PhoneSession({DeployServerClient? serverClient}) {
  this {
    _daemonSession = DaemonSession(deployServerClient: _deployServerClient);
  }

  final DeployServerClient _deployServerClient =
      serverClient ??
      DeployServerClient(
        requestedBy: BuildRequester.iphoneApp,
        route: RouteThroughHomeServer.fromEnv(),
      );
  late final DaemonSession _daemonSession;

  LocalRunRegistry get localRunRegistry => _daemonSession.localRunRegistry;

  ValueListenable<ServerUnreachableException?> get whyMacIsUnreachable =>
      _deployServerClient.whyMacIsUnreachable;

  DeployTrigger get deployTrigger => _daemonSession.deployTrigger(
    preferredPlatforms: const [DeployPlatform.ios, DeployPlatform.macos],
  );

  void startListening() => _daemonSession.startListening();

  /// For when the app is back on screen: iOS can end its connections while it
  /// is away without telling it.
  void reopenEventStreams() => _daemonSession.reopenEventStreams();

  void close() => _daemonSession.close();
}
