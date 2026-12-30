import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../checks/test_run_log.dart';
import 'json_http.dart';

/// The slow checks, read afresh from this Mac's timed test runs.
class ChecksHttpRoutes({required final TestRunLog testRunLog}) {
  void mount(Router router) {
    router.get('/checks', _slowChecks);
  }

  Future<Response> _slowChecks(Request request) async =>
      jsonOk((await testRunLog.readSlowChecks()).toJson());
}
