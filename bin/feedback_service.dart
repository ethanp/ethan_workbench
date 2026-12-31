// The feedback service: see lib/feedback_service/server/feedback_server.dart for
// what it serves, and feedback_service/README.md for how it runs.

import 'dart:io';

import 'package:workbench/feedback_service/server/feedback_server.dart';
import 'package:workbench/feedback_service/server/feedback_store.dart';

Future<void> main() async {
  final Map<String, String> environment = Platform.environment;
  final String? password = environment['FEEDBACK_PASSWORD'];
  if (password == null || password.isEmpty) {
    stderr.writeln('Set FEEDBACK_PASSWORD');
    exit(1);
  }
  final HttpServer server = await FeedbackServer(
    store: FeedbackStore(environment['FEEDBACK_ROOT'] ?? '/data'),
    password: password,
    log: stdout.writeln,
  ).listen(InternetAddress.anyIPv6, int.parse(environment['PORT'] ?? '3005'));
  stdout.writeln('App feedback listening on port ${server.port}');
  // As the first process of its container, it gets no default handling, and
  // Docker would wait out its grace period and kill it.
  for (final signal in [ProcessSignal.sigterm, ProcessSignal.sigint]) {
    signal.watch().listen((_) => exit(0));
  }
}
