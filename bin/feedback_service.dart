// The feedback service: see lib/feedback_service/server/feedback_server.dart for
// what it serves, and feedback_service/README.md for how it runs.

import 'dart:async';
import 'dart:io';

import 'package:workbench/feedback_service/server/feedback_server.dart';
import 'package:workbench/feedback_service/server/feedback_store.dart';
import 'package:workbench/feedback_service/server/home_server_backups.dart';
import 'package:workbench/version_skew/workbench_version.dart';

Future<void> main() async {
  WorkbenchVersion.running = WorkbenchVersion.ofCompiledProgram();
  final Map<String, String> environment = Platform.environment;
  final String? password = environment['FEEDBACK_PASSWORD'];
  if (password == null || password.isEmpty) {
    stderr.writeln('Set FEEDBACK_PASSWORD');
    exit(1);
  }
  final String? backupStatusFolder = environment['BACKUP_STATUS_DIR'];
  final feedbackServer = FeedbackServer(
    store: await FeedbackStore.open(
      environment['FEEDBACK_ROOT'] ?? '/data',
      log: stdout.writeln,
    ),
    password: password,
    backups: backupStatusFolder == null
        ? null
        : HomeServerBackups(backupStatusFolder),
    log: stdout.writeln,
  );
  // The Mac's reports push too; this is for while it sleeps.
  if (backupStatusFolder != null) {
    Timer.periodic(const Duration(minutes: 15), (_) async {
      try {
        await feedbackServer.deliverPhoneAlerts();
      } on Exception catch (error) {
        stdout.writeln('Could not deliver phone alerts: $error');
      }
    });
  }
  final HttpServer server = await feedbackServer.listen(
    InternetAddress.anyIPv6,
    int.parse(environment['PORT'] ?? '3005'),
  );
  stdout.writeln('App feedback listening on port ${server.port}');
  // As the first process of its container, it gets no default handling, and
  // Docker would wait out its grace period and kill it.
  for (final signal in [ProcessSignal.sigterm, ProcessSignal.sigint]) {
    signal.watch().listen((_) => exit(0));
  }
}
