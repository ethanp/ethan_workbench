import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../idle_cycle/idle_cycles.dart';
import 'json_http.dart';

/// The idle cycles and their switch, for the Campaigns card, and whether
/// Claude's own limits leave room for what the factory starts itself.
class const IdleCycleHttpRoutes(final IdleCycles _idleCycles) {
  void mount(Router router) {
    router.get('/idle-cycles', _status);
    router.post('/idle-cycles', _switch);
    router.get('/claude-limits', _claudeLimits);
  }

  Response _status(Request request) => jsonOk(_idleCycles.status.toJson());

  Future<Response> _switch(Request request) async {
    final Object? isOn = (jsonDecode(
      await request.readAsString(),
    ) as Map<String, dynamic>)['isOn'];
    if (isOn is! bool) {
      return jsonError('isOn must be true or false', status: 400);
    }
    _idleCycles.switchTo(isOn: isOn, now: clock.now());
    return jsonOk(_idleCycles.status.toJson());
  }

  /// Why Claude's own plan limits leave no room for work the factory starts
  /// itself, such as a campaign step; null when they do.
  Future<Response> _claudeLimits(Request request) async {
    final DateTime now = clock.now();
    await _idleCycles.refreshLimits(now);
    return jsonOk({'holdReason': _idleCycles.limitsHoldReason(now)});
  }
}
