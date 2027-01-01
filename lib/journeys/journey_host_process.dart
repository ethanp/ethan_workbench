import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../factory/factory_hold.dart';
import '../factory/test_run_slot.dart';
import 'journey.dart';

/// The `flutter test` process that shows the real screens on a sample world,
/// holding one test slot while it lives.
class JourneyHostProcess._(
  final Process _process,
  final TestRunSlot _slot,
  final int port,
  final Directory _scratch,
) {
  /// A host that has not answered by now is broken.
  static const _startLimit = Duration(minutes: 4);

  /// Its pictures go to `<runFolder>/pictures`, and whatever it leaves in the
  /// temporary folder is removed with it.
  static Future<JourneyHostProcess> start({
    required String appFolder,
    required String runFolder,
    required String world,
    required JourneySize size,
  }) async {
    final TestRunSlot slot = await TestRunSlots(FactoryHold.onThisMac().folder)
        .take(
          isForTrain: false,
          runFolder: appFolder,
          sessionId: Platform.environment['CLAUDE_CODE_SESSION_ID'],
          log: stderr.writeln,
        );
    final portFile = File(path.join(runFolder, 'host_port'));
    if (portFile.existsSync()) portFile.deleteSync();
    // Outside the app, where the renderer may write.
    final Directory scratch = Directory.systemTemp.createTempSync('journey');
    final pictures = Directory(path.join(runFolder, 'pictures'))
      ..createSync(recursive: true);
    final Process process = await Process.start(
      '/opt/homebrew/share/flutter/bin/flutter',
      ['test', 'test/journeys/journey_host.dart'],
      workingDirectory: appFolder,
      environment: {
        'JOURNEY_PORT_FILE': portFile.path,
        'JOURNEY_WORLD': world,
        'JOURNEY_SIZE': size.name,
        'RENDER_DIR': scratch.path,
        'JOURNEY_PICTURE_DIR': pictures.path,
        'TMPDIR': scratch.path,
      },
    );
    final IOSink log = File(path.join(runFolder, 'host.log')).openWrite();
    var isExited = false;
    unawaited(
      Future.wait([
        process.stdout.forEach(log.add),
        process.stderr.forEach(log.add),
      ]).then((_) => log.close()),
    );
    unawaited(process.exitCode.then((_) => isExited = true));
    final waited = Stopwatch()..start();
    while (!portFile.existsSync() || portFile.readAsStringSync().isEmpty) {
      if (isExited || waited.elapsed > _startLimit) {
        process.kill();
        await slot.release();
        scratch.deleteSync(recursive: true);
        throw StateError(
          'The journey host did not start: see $runFolder/host.log',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return JourneyHostProcess._(
      process,
      slot,
      int.parse(portFile.readAsStringSync()),
      scratch,
    );
  }

  static Future<Map<String, dynamic>> send(
    int port,
    Map<String, Object?> command,
  ) async {
    final Socket socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      port,
    );
    try {
      socket.writeln(jsonEncode(command));
      final String answer = await utf8.decoder
          .bind(socket)
          .join()
          .timeout(const Duration(minutes: 1));
      final reply = jsonDecode(answer) as Map<String, dynamic>;
      if (reply['error'] case final String problem) throw StateError(problem);
      return reply;
    } finally {
      socket.destroy();
    }
  }

  Future<void> close() async {
    try {
      await send(port, {'do': 'quit'});
      await _process.exitCode.timeout(const Duration(seconds: 30));
    } on Object {
      _process.kill(ProcessSignal.sigkill);
    } finally {
      await _slot.release();
      if (_scratch.existsSync()) _scratch.deleteSync(recursive: true);
    }
  }
}
