import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../checks/test_run_log.dart';
import '../dashboard/dashboard_report.dart';
import '../factory/factory_hold.dart';
import '../feedback/received_feedback.dart';
import '../feedback_service/feedback_service_client.dart';
import '../feedback_service/session_contract.dart';
import '../power/mac_power_reading.dart';
import '../projects/workbench_project.dart';
import '../release_train/mac_load.dart';
import 'improvement_figures.dart';
import 'self_improvement.dart';

/// The daemon's [SelfImprovement], over this Mac's records, its `claude` and
/// the feedback service.
class MacSelfImprovement({
  required final String flutterRoot,
  required final Future<List<WorkbenchProject>> Function() listProjects,
  required final Future<List<MeasureSeries>> Function(DateTime now) readSeries,
  required final Future<List<ReceivedFeedback>> Function() fetchFeedback,

  /// Asked for only when a pass is filed: making the client needs the home
  /// server's addresses, which a server may be built without.
  required final FeedbackServiceClient Function() feedbackService,

  /// The daemon's chip sample.
  required final MacPowerReading Function() readPower,
  final FactoryHold? factoryHold,
}) {
  /// A read takes some seconds; past this it hangs.
  static const _usageReadWithin = Duration(seconds: 60);

  late final FactoryHold _hold = factoryHold ?? FactoryHold.onThisMac();

  late final selfImprovement = SelfImprovement(
    stateFile: File(path.join(_hold.folder, 'self-improvement.json')),
    figures: ImprovementFigures(
      listApps: _listApps,
      flutterRoot: flutterRoot,
      readSeries: readSeries,
      readTestRuns: TestRunLog.onThisMac().runsSince,
    ),
    fetchFeedback: fetchFeedback,
    fileFeedback: _fileFeedback,
    readUsage: _readUsage,
    reasonMacIsNotFree: _reasonMacIsNotFree,
  );

  Future<List<String>> _listApps() async => {
    for (final project in await listProjects())
      if (path.isWithin(flutterRoot, project.path))
        path.split(path.relative(project.path, from: flutterRoot)).first,
  }.toList();

  Future<void> _fileFeedback({
    required String id,
    required String app,
    required String message,
    required DateTime sentAt,
  }) => feedbackService().put('/feedback/$id', {
    'app': app,
    'message': message,
    'sentAt': sentAt.toUtc().toIso8601String(),
    'platform': selfImprovementPlatform,
    'ownSession': true,
  });

  /// `/usage` is answered by the CLI itself, so it costs no tokens. It saves no
  /// session and loads no settings, hooks or MCP servers.
  Future<String> _readUsage() async {
    final installed = File(
      path.join(Platform.environment['HOME']!, '.local', 'bin', 'claude'),
    );
    final Process claude = await Process.start(
      installed.existsSync() ? installed.path : 'claude',
      [
        '-p',
        '/usage',
        '--output-format',
        'json',
        '--no-session-persistence',
        '--strict-mcp-config',
        '--setting-sources',
        '',
      ],
      workingDirectory: _hold.folder,
    );
    await claude.stdin.close();
    final Future<String> printed = claude.stdout.transform(utf8.decoder).join();
    unawaited(claude.stderr.drain<void>());
    final int exitCode = await claude.exitCode.timeout(
      _usageReadWithin,
      onTimeout: () {
        claude.kill();
        return claude.exitCode;
      },
    );
    if (exitCode != 0) {
      throw ProcessException('claude', ['/usage'], await printed, exitCode);
    }
    return (jsonDecode(await printed) as Map<String, dynamic>)['result']
        as String;
  }

  Future<String?> _reasonMacIsNotFree() async {
    if (await _hold.reason() case final reason?) return reason;
    final ProcessResult power = await Process.run('/usr/bin/pmset', [
      '-g',
      'batt',
    ]);
    if (!'${power.stdout}'.contains('AC Power')) {
      return 'The Mac is not on mains power.';
    }
    if (MacLoad.now().isMemoryShort) return 'Memory is short.';
    if (readPower().thermalPressure case final pressure?
        when pressure.index >= ThermalPressure.heavy.index) {
      return 'The Mac is hot: ${pressure.label.toLowerCase()}.';
    }
    return null;
  }
}
