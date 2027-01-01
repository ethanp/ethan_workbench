import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../dashboard/dashboard_recorder.dart';
import '../self_improvement/self_improvement.dart';
import 'json_http.dart';

/// Whether everything is running smoothly, for the Dashboard tab, and the
/// **Improve itself** switch on it.
class DashboardHttpRoutes({
  required final DashboardRecorder recorder,
  required final SelfImprovement selfImprovement,
}) {
  void mount(Router router) {
    router.get('/dashboard', _report);
    router.get('/claude-limits', _claudeLimits);
    router.post('/dashboard/self-improvement', _switchSelfImprovement);
  }

  Future<Response> _report(Request request) async {
    final DateTime now = clock.now();
    // Read behind the answer, which shows the last reading until then.
    unawaited(selfImprovement.refreshLimits(now));
    return jsonOk(
      (await recorder.report(now))
          .withSelfImprovement(selfImprovement.status)
          .toJson(),
    );
  }

  /// Why Claude's own plan limits leave no room for work the factory starts
  /// itself, such as a campaign step; null when they do.
  Future<Response> _claudeLimits(Request request) async {
    final DateTime now = clock.now();
    await selfImprovement.refreshLimits(now);
    return jsonOk({'holdReason': selfImprovement.limitsHoldReason(now)});
  }

  Future<Response> _switchSelfImprovement(Request request) async {
    final Object? isOn = (jsonDecode(
      await request.readAsString(),
    ) as Map<String, dynamic>)['isOn'];
    if (isOn is! bool)
      return jsonError('isOn must be true or false', status: 400);
    selfImprovement.switchTo(isOn: isOn, now: clock.now());
    return jsonOk(selfImprovement.status.toJson());
  }
}
