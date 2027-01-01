import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/checks/timed_test_run_record.dart';
import 'package:workbench/dashboard/dashboard_report.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/feedback_service/campaign.dart';
import 'package:workbench/idle_cycle/factory_records.dart';
import 'package:workbench/idle_cycle/idle_cycles.dart';
import 'package:workbench/idle_cycle/idle_cycles_status.dart';
import 'package:workbench/idle_cycle/improvement_figures.dart';

/// Read on January 10: two days into the week that ends on January 15.
const _usage = '''You are currently using your subscription

Current session: 15% used · 2h 6m of 5h · resets Jan 8 at 2:30pm (America/Chicago)
Current week (all models): 2% used · day 3 of 7 · resets Jan 15 at 10am (America/Chicago)
Current week (Fable): 0% used · resets Jan 15 at 10am (America/Chicago)''';

final _start = DateTime(2027, 1, 10, 10);
const _day = Duration(days: 1);

void main() {
  late Directory folder;
  late List<ReceivedFeedback> feedback;
  late _Campaigns campaigns;
  late String usage;
  late int usageReads;
  String? macReason;
  String? shipping;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('idle_cycles');
    feedback = [];
    campaigns = _Campaigns();
    usage = _usage;
    usageReads = 0;
    macReason = null;
    shipping = null;
    // `books` has the longer files and `workouts` the literal styles.
    for (final (file, source) in [
      ('books/lib/shelf.dart', 'int a;\n' * 700),
      ('workouts/lib/timer.dart', 'final gap = SizedBox(height: 8);\n'),
      ('viant/lib/gallery.dart', 'final gap = SizedBox(height: 8);\n' * 9),
    ]) {
      File(path.join(folder.path, file))
        ..createSync(recursive: true)
        ..writeAsStringSync(source);
    }
  });
  tearDown(() => folder.deleteSync(recursive: true));

  IdleCycles idleCycles() => IdleCycles(
    stateFile: File(path.join(folder.path, 'state.json')),
    figures: ImprovementFigures(
      listApps: () async => ['books', 'workouts', 'viant'],
      flutterRoot: folder.path,
      readSeries: (_) async => const <MeasureSeries>[],
      readTestRuns: (_) async => const [],
      listTrackedFiles: (appFolder) async => [
        for (final entry in Directory(
          appFolder,
        ).listSync(recursive: true).whereType<File>())
          path.relative(entry.path, from: appFolder),
      ],
    ),
    fetchFeedback: () async => feedback,
    campaigns: campaigns,
    readRecords: (feedback, since) async => FactoryRecords(
      feedback: feedback,
      testRuns: const [],
      deploys: const [],
      trains: const [],
    ),
    readUsage: () async {
      usageReads++;
      return usage;
    },
    whatIsShipping: () async => shipping,
    reasonFactoryIsHeld: () async => null,
    reasonMacIsNotFree: () async => macReason,
  );

  /// The newest cycle's campaign ends, its change shipped or not.
  void endNewest(DateTime at, {required bool hasShipped}) {
    final String id = campaigns.commissioned.last.id;
    campaigns.all[id] = _campaign(
      id,
      CampaignState.done,
      changed: hasShipped ? OpportunityProgress.evaluating : null,
    );
    if (!hasShipped) return;
    feedback.add(
      _item(
        'change of $id',
        FeedbackStatus.resolved,
        campaignId: id,
        resolvedAt: at,
      ),
    );
  }

  test('off, it reads no limits and starts nothing', () async {
    await idleCycles().tick(_start);
    expect(campaigns.commissioned, isEmpty);
    expect(campaigns.reads, 0);
    expect(usageReads, 0);
  });

  test('on and idle, it starts one cycle and no second while that is under '
      'way', () async {
    final cycles = idleCycles()..switchTo(isOn: true, now: _start);
    await cycles.tick(_start);
    await cycles.tick(_start.add(_day * 3));
    final started = campaigns.commissioned.single;
    expect(started.app, 'books');
    expect(started.objective, 'Idle cycle: files over 600 lines in books');
    expect(started.brief, contains('files over 600 lines is 1.'));
    expect(started.brief, contains("Leave campaigns' own steps"));
    expect(cycles.status.holdingBack, 'A cycle is under way.');
    expect(idleCycles().status.cycles.single.campaignId, started.id);
  });

  test('anything that keeps the factory or the Mac busy, and short or '
      'unreadable limits, each hold it back', () async {
    Future<String?> holdingBack() async {
      final cycles = idleCycles()..switchTo(isOn: true, now: _start);
      await cycles.tick(_start);
      expect(campaigns.commissioned, isEmpty);
      File(path.join(folder.path, 'state.json')).deleteSync();
      return cycles.status.holdingBack;
    }

    feedback = [_item('mine', FeedbackStatus.waiting)];
    expect(await holdingBack(), contains('Your feedback goes first'));
    feedback = [_item('mine', FeedbackStatus.working)];
    expect(await holdingBack(), contains('being worked on'));
    feedback = [];
    shipping = 'the release train';
    expect(await holdingBack(), contains('the release train is under way'));
    shipping = null;
    macReason = 'The Mac is not on mains power.';
    expect(await holdingBack(), macReason);
    expect(usageReads, 0, reason: 'the limits are read only when all allows');
    macReason = null;
    usage = _usage.replaceFirst('models): 2%', 'models): 60%');
    expect(await holdingBack(), contains('weekly use (60%)'));
    usage = _usage.replaceFirst('session: 15%', 'session: 50%');
    expect(await holdingBack(), contains('5-hour limit is 50% used'));
    usage = 'Not signed in';
    expect(await holdingBack(), contains('could not be read'));
  });

  test('a Mac that is not free holds the cycle under way, and takes it up only '
      'once its session has stopped', () async {
    final cycles = idleCycles()..switchTo(isOn: true, now: _start);
    await cycles.tick(_start);
    final String id = campaigns.commissioned.single.id;
    macReason = 'Memory is short.';
    await cycles.tick(_start);
    expect(campaigns.calls, ['hold $id: Memory is short.']);

    macReason = null;
    campaigns.all[id] = _campaign(
      id,
      CampaignState.paused,
      isHeldForMac: true,
      workingStep: CampaignStep.investigate,
    );
    await cycles.tick(_start);
    expect(campaigns.calls, hasLength(1));

    campaigns.all[id] = _campaign(id, CampaignState.paused, isHeldForMac: true);
    await cycles.tick(_start);
    expect(campaigns.calls.last, 'resume $id');

    campaigns.all[id] = _campaign(id, CampaignState.paused);
    await cycles.tick(_start);
    expect(campaigns.calls, hasLength(2), reason: 'the user paused this one');
  });

  test('24 hours later it takes another area, and never one of '
      'my private apps', () async {
    final cycles = idleCycles()..switchTo(isOn: true, now: _start);
    await cycles.tick(_start);
    endNewest(_start, hasShipped: true);
    await cycles.tick(_start.add(const Duration(hours: 23)));
    expect(cycles.status.holdingBack, 'One a day at most.');
    await cycles.tick(_start.add(_day));
    expect(campaigns.commissioned.map((each) => each.app), [
      'books',
      'workouts',
    ]);
  });

  test('no area has a figure of Viant or Tagger, however bad', () async {
    const List<String> apps = ['books', 'tagger', 'viant'];
    for (final app in apps) {
      File(path.join(folder.path, app, 'lib/long.dart'))
        ..createSync(recursive: true)
        ..writeAsStringSync('final gap = SizedBox(height: 8);\n' * 700);
    }
    final figures = ImprovementFigures(
      listApps: () async => apps,
      flutterRoot: folder.path,
      readSeries: (_) async => [
        for (final app in apps)
          MeasureSeries(
            measure: DashboardMeasure.appStartup,
            subject: app,
            limit: 1,
            hours: const [],
            days: [MeasurePoint(_start, 9)],
          ),
      ],
      readTestRuns: (_) async => [
        for (final app in apps)
          TimedTestRun(
            project: 'Flutter/$app',
            startedAt: _start.subtract(const Duration(hours: 2)),
            endedAt: _start.subtract(const Duration(hours: 1)),
            isWholeSuite: true,
            files: const [],
            load: null,
            memoryPressure: null,
          ),
      ],
      listTrackedFiles: (_) async => ['lib/long.dart'],
    );
    for (final area in ImprovementArea.values) {
      expect(
        [for (final figure in await figures.of(area, now: _start)) figure.app],
        ['books'],
        reason: area.name,
      );
    }
  });

  test('a week after it shipped, its figure is read once and the campaign told '
      'how it went', () async {
    final cycles = idleCycles()..switchTo(isOn: true, now: _start);
    await cycles.tick(_start);
    endNewest(_start, hasShipped: true);
    // Only what is open is followed from here on.
    cycles.switchTo(isOn: false, now: _start);
    File(path.join(folder.path, 'books/lib/shelf.dart')).writeAsStringSync('');
    await cycles.tick(_start.add(_day * 6));
    expect(campaigns.calls, isEmpty);
    await cycles.tick(_start.add(_day * 7));
    await cycles.tick(_start.add(_day * 8));
    expect(campaigns.calls, [
      'outcome ${campaigns.commissioned.single.id} worked: 1 to 0',
    ]);
    expect(
      cycles.status.accountAt(_start.add(_day * 8)),
      'Past 4 weeks: 1 cycle · 2.0M tokens · 1 improved its figure',
    );
  });

  test(
    'two cycles that change nothing halve the pace and four turn it off',
    () async {
      final cycles = idleCycles()..switchTo(isOn: true, now: _start);
      var at = _start;
      Future<void> emptyCycle() async {
        usage = _usage.replaceFirst('Jan 15', 'Jan ${at.day + 2}');
        await cycles.tick(at);
        endNewest(at, hasShipped: false);
      }

      await emptyCycle();
      at = at.add(_day);
      await emptyCycle();
      await cycles.tick(at.add(_day));
      expect(campaigns.commissioned, hasLength(2));
      expect(cycles.status.holdingBack, contains('One every 2 days'));
      at = at.add(_day * 2);
      await emptyCycle();
      at = at.add(_day * 2);
      await emptyCycle();
      await cycles.tick(at.add(_day * 2));
      expect(campaigns.commissioned, hasLength(4));
      expect(cycles.status.isOn, isFalse);
      expect(cycles.status.holdingBack, contains('Turned itself off'));
    },
  );

  test('it is poor value once fewer than half improved over four weeks', () {
    final DateTime now = _start.add(_day * 30);
    IdleCycle cycle(int daysAgo, {double? after}) => IdleCycle(
      campaignId: '$daysAgo',
      area: ImprovementArea.testValue,
      app: 'books',
      measure: 'test time a day',
      unit: 'min',
      before: 10,
      after: after,
      startedAt: now.subtract(_day * daysAgo),
      finishedAt: now.subtract(_day * daysAgo),
      hasShipped: true,
      isOutcomeReported: after != null,
    );
    bool isPoor(List<IdleCycle> cycles, {int onForDays = 28}) =>
        IdleCyclesStatus(
          isOn: true,
          turnedOnAt: now.subtract(_day * onForDays),
          cycles: cycles,
        ).isPoorValueAt(now);

    // The one of 2 days ago is not known yet, so it counts for neither.
    final List<IdleCycle> halfImproved = [
      cycle(2),
      cycle(10, after: 8),
      cycle(12, after: 11),
    ];
    expect(isPoor(halfImproved), isFalse);
    expect(isPoor([...halfImproved, cycle(14, after: 10)]), isTrue);
    expect(
      isPoor([...halfImproved, cycle(14, after: 10)], onForDays: 27),
      isFalse,
    );
  });

  test('a week reset without a date, and one past the new year, are read as '
      'still to come, however the day of the week is said', () {
    final DateTime now = DateTime(2026, 12, 30, 9);
    DateTime? resetsAt(String when, {String day = ''}) =>
        ClaudePlanLimits.parse(
          'Current session: 0% used\n'
          'Current week (all models): 1% used$day · resets $when '
          '(America/Chicago)',
          now: now,
        )?.weeklyResetsAt;
    expect(resetsAt('10am'), DateTime(2026, 12, 30, 10));
    expect(
      resetsAt('Jan 2 at 12:15pm', day: ' · day 4 of 7'),
      DateTime(2027, 1, 2, 12, 15),
    );
    expect(resetsAt('Dec 31 at 12am'), DateTime(2026, 12, 31));
  });
}

class _Campaigns implements IdleCycleCampaigns {
  final Map<String, Campaign> all = {};
  final List<({String id, String app, String objective, String brief})>
  commissioned = [];
  final List<String> calls = [];
  int reads = 0;

  @override
  Future<List<Campaign>> fetchAll() async {
    reads++;
    return all.values.toList();
  }

  @override
  Future<void> commissionCycle({
    required String id,
    required String app,
    required bool isFactory,
    required String objective,
    required String brief,
  }) async {
    commissioned.add((id: id, app: app, objective: objective, brief: brief));
    all[id] = _campaign(id, CampaignState.running);
  }

  @override
  Future<void> holdForMac(String id, String reason) async =>
      calls.add('hold $id: $reason');

  @override
  Future<void> resume(String id) async => calls.add('resume $id');

  @override
  Future<void> reportOutcome(
    String id,
    String opportunityId, {
    required bool worked,
    required String why,
    required String before,
    required String after,
  }) async => calls.add(
    'outcome $id ${worked ? 'worked' : 'did not work'}: $before to $after',
  );
}

Campaign _campaign(
  String id,
  CampaignState state, {
  OpportunityProgress? changed,
  bool isHeldForMac = false,
  CampaignStep? workingStep,
}) => Campaign(
  id: id,
  objective: 'Sample',
  app: 'books',
  isFactory: false,
  createdAt: _start,
  level: CampaignLevel.improve,
  isIdleCycle: true,
  isHeldForMac: isHeldForMac,
  itemId: 'investigation of $id',
  state: state,
  workingStep: workingStep,
  tokens: 2000000,
  rounds: 1,
  holdReason: null,
  opportunities: [
    if (changed != null)
      Opportunity(
        id: 'opportunity',
        kind: OpportunityKind.fix,
        title: 'Split the shelf',
        problem: 'It is long.',
        filedItemId: 'change of $id',
        progress: changed,
      ),
  ],
  learned: '',
);

ReceivedFeedback _item(
  String id,
  FeedbackStatus status, {
  String? campaignId,
  DateTime? resolvedAt,
}) => ReceivedFeedback(
  id: id,
  app: 'books',
  message: 'Sample',
  sentAt: _start,
  platform: 'iOS',
  campaignId: campaignId,
  campaignStep: campaignId == null ? null : CampaignStep.change,
  status: status,
  hasScreenshot: false,
  resolvedAt: resolvedAt,
  shippedAt: resolvedAt,
);
