import 'dart:convert';
import 'dart:io';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:http/http.dart' as http;

import '../mac_link/mac_link_frame.dart';
import '../server/server_endpoint.dart';
import 'server_request_exception.dart';

/// How an app's requests get to the daemon, and what lets them in.
sealed class const RouteToDaemon() {
  /// The daemon's own paths follow it.
  Uri get baseUrl;

  Map<String, String> get passwordHeaders;

  /// What it means when nothing takes a connection at [baseUrl].
  ServerUnreachableCause get whenNotConnected;

  /// Whether [baseUrl] now has another host, one that answers.
  Future<bool> switchToHostThatAnswers();

  /// Why this answer is not the daemon's own; null when it is.
  ServerUnreachableException? refusalIn(http.Response answer);
}

/// For the Mac's own app, which runs beside the daemon.
class RouteOnThisMac({String? baseUrl, String? password})
    extends RouteToDaemon {
  @override
  final Uri baseUrl = Uri.parse(baseUrl ?? loopbackServerBaseUrl);
  final String _password = password ?? serverPassword;

  @override
  Map<String, String> get passwordHeaders => {
    HttpHeaders.authorizationHeader: 'Bearer $_password',
  };

  @override
  ServerUnreachableCause get whenNotConnected =>
      ServerUnreachableCause.workbenchNotRunning;

  @override
  Future<bool> switchToHostThatAnswers() async => false;

  @override
  ServerUnreachableException? refusalIn(http.Response answer) => null;
}

/// For the phone, which knows no address of the Mac: the home server passes its
/// requests on over the Mac link.
class RouteThroughHomeServer({
  required final BackendHostResolver _homeServer,
  required final int _port,
  required final String _feedbackPassword,
  required final String _daemonPassword,
}) extends RouteToDaemon {
  /// Long enough for Tailscale to open a path over cellular.
  static const _probeTimeout = Duration(seconds: 3);

  /// At the home server's addresses and with the passwords in the app's
  /// bundled `.env`.
  factory fromEnv() => RouteThroughHomeServer(
    homeServer: BackendHostResolver(
      candidates: HomeServerEnv.hostCandidates(),
      probePort: homeServerServicePort,
      probeTimeout: _probeTimeout,
    ),
    port: homeServerServicePort,
    feedbackPassword: HomeServerEnv.feedbackPassword(),
    daemonPassword: serverPassword,
  );

  @override
  Uri get baseUrl => Uri(
    scheme: 'http',
    host: _homeServer.currentHost,
    port: _port,
    path: MacLinkHttp.relayedPathStart.substring(
      0,
      MacLinkHttp.relayedPathStart.length - 1,
    ),
  );

  @override
  Map<String, String> get passwordHeaders => {
    HttpHeaders.authorizationHeader: 'Bearer $_feedbackPassword',
    MacLinkHttp.daemonPasswordHeader: _daemonPassword,
  };

  @override
  ServerUnreachableCause get whenNotConnected =>
      ServerUnreachableCause.homeServerNotReached;

  @override
  Future<bool> switchToHostThatAnswers() async {
    final String hostBefore = _homeServer.currentHost;
    await _homeServer.refineByTcpProbe();
    return _homeServer.currentHost != hostBefore;
  }

  /// The relay's own answers carry a `reason`, which the daemon's never do.
  @override
  ServerUnreachableException? refusalIn(http.Response answer) {
    Object? told;
    try {
      told = jsonDecode(utf8.decode(answer.bodyBytes));
    } on FormatException {
      // Not the relay, which answers in JSON.
    }
    final Map<String, dynamic> refusal = told is Map<String, dynamic>
        ? told
        : const {};
    final ServerUnreachableCause? cause = switch (refusal['reason']) {
      'macAway' => ServerUnreachableCause.macAway,
      'daemonRestarting' => ServerUnreachableCause.workbenchRestarting,
      'outcomeUnknown' => ServerUnreachableCause.outcomeUnknown,
      'wrongDaemonPassword' => ServerUnreachableCause.daemonPasswordRefused,
      // The relay compares the daemon's password itself, so a refusal without
      // a reason is of the home server's.
      null when answer.statusCode == HttpStatus.unauthorized =>
        ServerUnreachableCause.homeServerPasswordRefused,
      _ => null,
    };
    if (cause == null) return null;
    return ServerUnreachableException(
      cause: cause,
      lastSeenAt: DateTime.tryParse('${refusal['lastSeenAt']}'),
    );
  }
}
