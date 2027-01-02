import 'dart:io';

import 'package:shelf/shelf.dart';

/// How a request got to the daemon, as its log names it.
enum RequestRoute({required final String logName}) {
  thisMac(logName: 'on this Mac'),
  homeServer(logName: 'through the home server'),

  /// On the daemon's own port, as phone apps did before they went through the
  /// home server.
  anotherDevice(logName: 'directly from another device');

  static const _contextKey = 'workbench.request_route';

  /// For a [Request] made from one that came over the Mac link.
  static const Map<String, Object> relayedContext = {_contextKey: homeServer};

  static RequestRoute of(Request request) {
    final Object? stated = request.context[_contextKey];
    if (stated is RequestRoute) return stated;
    return addressOfCaller(request)?.isLoopback ?? true
        ? thisMac
        : anotherDevice;
  }

  /// Null when the request did not come over the daemon's own port.
  static InternetAddress? addressOfCaller(Request request) =>
      (request.context['shelf.io.connection_info'] as HttpConnectionInfo?)
          ?.remoteAddress;
}
