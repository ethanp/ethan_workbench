import 'dart:async';

import 'package:clock/clock.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../dashboard/dashboard_recorder.dart';
import '../idle_cycle/idle_cycles.dart';
import 'json_http.dart';

/// Whether everything is running smoothly, for the Dashboard tab.
class DashboardHttpRoutes({
  required final DashboardRecorder recorder,

  /// Which reads Claude's plan limits, for the Dashboard's room for more work.
  required final IdleCycles idleCycles,
}) {
  void mount(Router router) => router.get('/dashboard', _report);

  Future<Response> _report(Request request) async {
    final DateTime now = clock.now();
    // Read behind the answer, which shows the last reading until then.
    unawaited(idleCycles.refreshLimits(now));
    return jsonOk((await recorder.report(now)).toJson());
  }
}
