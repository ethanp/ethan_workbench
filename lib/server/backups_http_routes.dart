import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../backups/backup_report_reader.dart';
import 'json_http.dart';

/// The last nightly round and what each app's backup on this Mac holds.
class BackupsHttpRoutes({
  required final BackupReportReader backupReportReader,
}) {
  void mount(Router router) {
    router.get('/backups', _backupReport);
  }

  Future<Response> _backupReport(Request request) async =>
      jsonOk((await backupReportReader.read()).toJson());
}
