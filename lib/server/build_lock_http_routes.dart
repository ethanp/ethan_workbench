import 'package:ethan_utils/ethan_utils.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../build/build_locks.dart';
import 'json_http.dart';

/// Who holds each build lock and who waits for it.
class BuildLockHttpRoutes({required final BuildLocks buildLocks}) {
  void mount(Router router) {
    router.get('/builds', _listBuildLocks);
  }

  Future<Response> _listBuildLocks(Request request) async {
    return jsonOk({
      'buildLocks': buildLocks.statuses.mapL((status) => status.toJson()),
    });
  }
}
