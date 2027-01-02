import 'package:shelf/shelf.dart';

/// How a request got to the daemon, as its log names it.
enum RequestRoute({required final String logName}) {
  thisMac(logName: 'on this Mac'),
  homeServer(logName: 'through the home server');

  static const _contextKey = 'workbench.request_route';

  /// For a [Request] made from one that came over the Mac link.
  static const Map<String, Object> relayedContext = {_contextKey: homeServer};

  /// The daemon's own port listens on loopback only, so what does not say that
  /// it was relayed was asked on this Mac.
  static RequestRoute of(Request request) =>
      request.context[_contextKey] as RequestRoute? ?? thisMac;
}
