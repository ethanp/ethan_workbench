import 'package:clock/clock.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../claude_limits/claude_limits_reader.dart';
import 'json_http.dart';

/// Whether Claude's own plan limits leave room for what the factory starts
/// itself, such as a campaign's updates.
class const ClaudeLimitsHttpRoutes(final ClaudeLimitsReader _claudeLimits) {
  void mount(Router router) => router.get('/claude-limits', _holdReason);

  Future<Response> _holdReason(Request request) async {
    final DateTime now = clock.now();
    await _claudeLimits.refresh(now);
    return jsonOk({'holdReason': _claudeLimits.holdReason(now)});
  }
}
