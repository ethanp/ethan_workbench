import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../mac_status/mac_status_kind.dart';
import '../mac_status/mac_status_publisher.dart';
import 'json_http.dart';

/// Has the daemon publish its status now. An open screen asks this of the kinds
/// it shows, then reads what syncs down.
class MacStatusHttpRoutes({
  /// Null while the synced database is not open.
  required final MacStatusPublisher? Function() publisher,
}) {
  void mount(Router router) => router.post('/status/refresh', _refresh);

  /// Takes `{"kinds": ["agents"]}`. Answers once each has been worked out and
  /// any change is on its way, with those that could not be.
  Future<Response> _refresh(Request request) async {
    final Object? names;
    try {
      names = switch (jsonDecode(await request.readAsString())) {
        {'kinds': final Object? kinds} => kinds,
        _ => null,
      };
    } on FormatException {
      return jsonError('Expected a JSON object', status: 400);
    }
    if (names is! List<dynamic> || names.isEmpty) {
      return jsonError('kinds must list at least one', status: 400);
    }
    final kinds = <MacStatusKind>{};
    for (final name in names) {
      final MacStatusKind? kind = MacStatusKind.named(name);
      if (kind == null) return jsonError('No such kind: $name', status: 400);
      kinds.add(kind);
    }
    final MacStatusPublisher? openPublisher = publisher();
    if (openPublisher == null) {
      return jsonError('The synced database is not open', status: 503);
    }
    final failed = <String>[];
    await Future.wait([
      for (final kind in kinds)
        openPublisher.refresh(kind).then((isPublished) {
          if (!isPublished) failed.add(kind.name);
        }),
    ]);
    return jsonOk({'failed': failed});
  }
}
