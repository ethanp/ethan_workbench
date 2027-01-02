import 'dart:async';

import 'package:clock/clock.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../dashboard/dashboard_recorder.dart';
import '../claude_limits/claude_limits_reader.dart';
import 'json_http.dart';

/// Whether everything is running smoothly, for the Dashboard tab.
class DashboardHttpRoutes({
  required final DashboardRecorder recorder,

  /// For the Dashboard's room for more work.
  required final ClaudeLimitsReader claudeLimits,
}) {
  void mount(Router router) => router.get('/dashboard', _report);

  Future<Response> _report(Request request) async {
    final DateTime now = clock.now();
    // Read behind the answer, which shows the last reading until then.
    unawaited(claudeLimits.refresh(now));
    return jsonOk((await recorder.report(now)).toJson());
  }
}
