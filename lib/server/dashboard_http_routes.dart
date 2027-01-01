import 'package:clock/clock.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../dashboard/dashboard_recorder.dart';
import 'json_http.dart';

/// Whether everything is running smoothly, for the Dashboard tab.
class DashboardHttpRoutes({required final DashboardRecorder recorder}) {
  void mount(Router router) {
    router.get('/dashboard', _report);
  }

  Future<Response> _report(Request request) async =>
      jsonOk((await recorder.report(clock.now())).toJson());
}
