import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../checks/test_run_log.dart';
import '../dashboard/dashboard_report.dart';
import '../deploy/deploy_run_record.dart';
import '../factory/bay_hold.dart';
import '../factory/factory_hold.dart';
import '../feedback/received_feedback.dart';
import '../feedback_service/campaign.dart';
import '../feedback_service/feedback_service_client.dart';
import '../power/mac_power_reading.dart';
import '../projects/workbench_project.dart';
import '../release_train/mac_load.dart';
import '../release_train/recorded_train.dart';
import 'factory_records.dart';
import 'idle_cycles.dart';
import 'improvement_figures.dart';

/// The daemon's [IdleCycles], over this Mac's records, its `claude` and
/// the feedback service.
class MacIdleCycles({
  required final String flutterRoot,
  required final Future<List<WorkbenchProject>> Function() listProjects,
  required final Future<List<MeasureSeries>> Function(DateTime now) readSeries,
  required final Future<List<ReceivedFeedback>> Function() fetchFeedback,

  /// Asked for only once a cycle needs it: making the client needs the home
  /// server's addresses, which a server may be built without.
  required final FeedbackServiceClient Function() feedbackService,
  required final Future<List<DeployRunRecord>> Function() listDeploys,
  required final List<RecordedTrain> Function() readTrains,
  required final Future<List<BayHold>> Function() readBayHolds,

  /// The daemon's chip sample.
  required final MacPowerReading Function() readPower,
  final FactoryHold? factoryHold,
}) {
  /// A read takes some seconds; past this it hangs.
  static const _usageReadWithin = Duration(seconds: 60);

  late final FactoryHold _hold = factoryHold ?? FactoryHold.onThisMac();

  late final idleCycles = IdleCycles(
    // Named as it was when it held the switch of the earlier passes, which
    // stays as the user left it.
    stateFile: File(path.join(_hold.folder, 'self-improvement.json')),
    figures: ImprovementFigures(
      listApps: _listApps,
      flutterRoot: flutterRoot,
      readSeries: readSeries,
      readTestRuns: TestRunLog.onThisMac().runsSince,
    ),
    fetchFeedback: fetchFeedback,
    campaigns: _ServiceCampaigns(feedbackService),
    readRecords: (feedback, since) async => FactoryRecords(
      feedback: feedback,
      testRuns: await TestRunLog.onThisMac().runsSince(since),
      deploys: await listDeploys(),
      trains: readTrains(),
    ),
    readUsage: _readUsage,
    whatIsShipping: () async => (await readBayHolds()).firstOrNull?.heldFor,
    reasonFactoryIsHeld: _hold.reason,
    reasonMacIsNotFree: _reasonMacIsNotFree,
  );

  Future<List<String>> _listApps() async => {
    for (final project in await listProjects())
      if (path.isWithin(flutterRoot, project.path))
        path.split(path.relative(project.path, from: flutterRoot)).first,
  }.toList();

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

/// The campaigns as the feedback service keeps them.
class const _ServiceCampaigns(
  final FeedbackServiceClient Function() _feedbackService,
) implements IdleCycleCampaigns {
  @override
  Future<List<Campaign>> fetchAll() async => [
    for (final campaign
        in (await _feedbackService().get('/campaigns'))['campaigns']
            as List<dynamic>)
      Campaign.fromJson(campaign as Map<String, dynamic>),
  ];

  @override
  Future<void> commissionCycle({
    required String id,
    required String app,
    required bool isFactory,
    required String objective,
    required String brief,
  }) async {
    final Map<String, dynamic> commissioned = await _feedbackService().put(
      '/campaigns/$id',
      {
        'objective': objective,
        'brief': brief,
        'app': app,
        'isFactory': isFactory,
        'isIdleCycle': true,
        'level': CampaignLevel.improve.name,
      },
    );
    // A service from before idle cycles takes it for a campaign of the user's,
    // whose changes ship without asking.
    if (commissioned['isIdleCycle'] == true) return;
    await _feedbackService().post('/campaigns/$id/stop', const {});
    throw const FeedbackServiceFailure(
      'The feedback service does not know idle cycles yet.',
    );
  }

  @override
  Future<void> holdForMac(String id, String reason) =>
      _feedbackService().post('/campaigns/$id/hold', {'reason': reason});

  @override
  Future<void> resume(String id) =>
      _feedbackService().post('/campaigns/$id/resume', const {});

  @override
  Future<void> reportOutcome(
    String id,
    String opportunityId, {
    required bool worked,
    required String why,
    required String before,
    required String after,
  }) => _feedbackService().post(
    '/campaigns/$id/opportunities/$opportunityId/outcome',
    {'worked': worked, 'why': why, 'before': before, 'after': after},
  );
}
