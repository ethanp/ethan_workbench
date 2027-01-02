import 'dart:convert';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/agents/agent_board.dart';
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/build/build_requester.dart';
import 'package:workbench/dashboard/dashboard_feed.dart';
import 'package:workbench/dashboard/dashboard_report.dart';
import 'package:workbench/dashboard/dashboard_screen.dart';
import 'package:workbench/deploy/deploy_batch.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/feedback/feedback_queue.dart';
import 'package:workbench/feedback/feedback_reading.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/feedback_status_chip.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/feedback/received_feedback_feed.dart';
import 'package:workbench/phone/deploy_http_client.dart';
import 'package:workbench/phone/route_to_daemon.dart';
import 'package:workbench/phone/server_request_exception.dart';
import 'package:workbench/phone/mac_notice_strip.dart';
import 'package:workbench/version_skew/version_skew_watch.dart';
import 'package:workbench/version_skew/workbench_version.dart';

import '../support/projects_screen_sample.dart';

const _older = '1798000000';
const _newer = '1798800000';

const _phoneIsOlder =
    "This iPhone's Workbench is older than the Mac's, so some things are not "
    'shown. Install the new version.';
const _macIsOlder =
    "The Mac's Workbench is older than this iPhone's, so some things are not "
    'shown. Install the new version on the Mac.';

/// Answers of the Mac and the home server, in versions that can change.
class _OtherPrograms() {
  String? macVersion = _newer;
  String? homeServerVersion = _newer;
  bool macIsReachable = true;

  /// What each path is answered with; anything else is a 404.
  final Map<String, Object?> macAnswers = {};
  final Map<String, Object?> homeServerAnswers = {
    '/dashboard-dismissals': {'dismissals': <Object>[]},
    '/dashboard-look': {'mark': null},
    '/phone-alerts': {'muted': <String>[]},
    '/dashboard-snapshot': {'report': null},
  };
  final List<http.Request> homeServerRequests = [];

  late final mac = DeployServerClient(
    requestedBy: BuildRequester.iphoneApp,
    route: RouteOnThisMac(baseUrl: 'http://mac.test:8787', password: 'pw'),
    httpClient: MockClient((request) async {
      if (!macIsReachable) {
        throw http.ClientException(
          'ClientException with SocketException: Connection refused',
        );
      }
      return _answer(macAnswers[request.url.path], macVersion);
    }),
  );

  late final homeServer = FeedbackService(
    app: 'workbench',
    password: 'password',
    resolveBaseUrl: () async => 'http://home.test:3005',
    httpClient: MockClient((request) async {
      homeServerRequests.add(request);
      return _answer(homeServerAnswers[request.url.path], homeServerVersion);
    }),
  );

  http.Response _answer(Object? answer, String? version) => http.Response.bytes(
    utf8.encode(jsonEncode(answer ?? const {})),
    answer == null ? 404 : 200,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      WorkbenchVersion.headerName: ?version,
    },
  );
}

void main() {
  late _OtherPrograms others;

  void ownVersionIs(String? version) =>
      VersionSkewWatch.ofThisApp = VersionSkewWatch(
        reader: WorkbenchProgram.iphoneApp,
        ownVersion: () => WorkbenchVersion.tryParse(version),
      );

  String? notice() => VersionSkewWatch.ofThisApp.shown.value?.notice;

  /// As the Mac sends it, with a measure and an alert added to its lists.
  Map<String, dynamic> dashboardJson({
    String measure = 'deploysWorked',
    Map<String, Object?>? alert,
  }) {
    final MeasureSeries series = MeasureSeries(
      measure: DashboardMeasure.deployFailures,
      subject: null,
      limit: null,
      hours: const [],
      days: const [],
      evidence: const [],
    );
    final json = jsonDecode(
      jsonEncode(
        DashboardReport(
          readAt: screenshotMoment,
          room: const DashboardRoom(
            busyBays: 1,
            bayLimit: 3,
            freeDiskGB: 44,
            diskSizeGB: 460,
            claude: null,
          ),
          changes: const [],
          alerts: [
            DashboardAlert(
              cause: 'train',
              kind: AlertKind.stuck,
              title: 'The release train',
              detail: 'No progress for 40 minutes',
              grain: DashboardGrain.factory,
              since: screenshotMoment.subtract(const Duration(minutes: 40)),
            ),
          ],
          series: [series],
          sessions: const [],
        ).toJson(),
      ),
    ) as Map<String, dynamic>;
    (json['series'] as List).add({...series.toJson(), 'measure': measure});
    if (alert != null) (json['alerts'] as List).add(alert);
    return jsonDecode(jsonEncode(json)) as Map<String, dynamic>;
  }

  final unknownAlert = {
    'cause': 'disk-failing',
    'kind': 'breaking',
    'title': 'The disk reports errors',
    'detail': '12 blocks could not be read',
    'grain': 'hardware',
    'since': screenshotMoment
        .subtract(const Duration(minutes: 5))
        .toUtc()
        .toIso8601String(),
    'evidence': 'diskReport',
    'feedbackId': null,
    'occurrence': '',
  };

  DashboardFeed dashboard() {
    final feed = DashboardFeed(
      trigger: sampleDeployTrigger(
        const [],
        fetchDashboard: others.mac.fetchDashboard,
      ),
      homeServer: others.homeServer,
    );
    addTearDown(feed.dispose);
    return feed;
  }

  setUp(() {
    final VersionSkewWatch real = VersionSkewWatch.ofThisApp;
    addTearDown(() => VersionSkewWatch.ofThisApp = real);
    others = _OtherPrograms();
    ownVersionIs(_older);
  });

  test('a measure only the newer Mac knows is left out, and the line says '
      'which side is older', () async {
    others.macAnswers['/dashboard'] = dashboardJson(measure: 'deploysMended');

    final DashboardReport report = await others.mac.fetchDashboard();

    expect(report.series.map((series) => series.measure), [
      DashboardMeasure.deployFailures,
    ]);
    expect(report.alerts, hasLength(1));
    expect(notice(), _phoneIsOlder);
  });

  test('a name only the older Mac knows says that the Mac is older', () async {
    ownVersionIs(_newer);
    others
      ..macVersion = _older
      ..macAnswers['/dashboard'] = dashboardJson(measure: 'deploysMended');

    await others.mac.fetchDashboard();

    expect(notice(), _macIsOlder);
  });

  test('an alert of an unknown kind is shown by its text and counts as red, '
      'unless its writer says it is not', () async {
    others.macAnswers['/dashboard'] = dashboardJson(alert: unknownAlert);
    final DashboardFeed feed = dashboard();
    await feed.load();

    final DashboardAlert shown = feed.alerts.last;
    expect(shown.kind, AlertKind.unknown);
    expect(shown.title, 'The disk reports errors');
    expect(feed.redAlertCount, 1);
    expect(notice(), _phoneIsOlder);
    // Dismissing it sends it on as it came.
    expect(shown.toJson()['kind'], 'breaking');

    others.macAnswers['/dashboard'] = dashboardJson(
      alert: {...unknownAlert, 'isRed': false},
    );
    await feed.load();
    expect(feed.alerts, hasLength(2));
    expect(feed.redAlertCount, 0);
  });

  test('a session, a deploy and a feedback item in an unknown state are '
      'there, and claim no other state', () async {
    others.macAnswers
      ..['/agents'] = {
        'agents': [
          {
            'sessionId': 'one',
            'name': 'Fix the chart',
            'state': 'hibernating',
            'changedFiles': <String>[],
            'isRecorded': true,
          },
        ],
      }
      ..['/jobs/history'] = {
        'runs': [
          {
            'runId': 'run',
            'projectId': 'books',
            'projectName': 'books',
            'platform': 'ios',
            'status': 'rollingBack',
            'startedAt': screenshotMoment.toIso8601String(),
          },
        ],
      };
    others.homeServerAnswers['/feedback'] = {
      'feedback': [
        {
          'id': 'aaaa1111-0000-0000-0000',
          'app': 'books',
          'message': 'Show the page count',
          'sentAt': screenshotMoment.toUtc().toIso8601String(),
          'platform': 'iOS',
          'status': 'simmering',
          'hasScreenshot': false,
        },
      ],
    };

    final OpenAgents open = await others.mac.fetchOpenAgents();
    expect(open.agents.single.state, AgentState.unknown);
    expect(SessionStanding.of(open.agents.single), SessionStanding.unknown);
    // Work nobody can say is finished still holds a deploy.
    expect(open.agents.single.state.isUnfinished, isTrue);

    final List<DeployRunRecord> runs = await others.mac.listDeployHistory();
    expect(runs.single.outcome, DeployOutcome.unknown);
    expect(
      DeployBatch.newestFirst(runs).single.verdict,
      'Deploy status unknown',
    );
    expect(notice(), _phoneIsOlder);

    others.macVersion = _older;
    await others.mac.fetchOpenAgents();
    final List<ReceivedFeedback> received = await others.homeServer
        .fetchReceived();
    expect(received.single.status, FeedbackStatus.unknown);
    final queue = FeedbackQueue(received: received);
    expect(queue.open, received);
    expect(queue.stageOf(received.single), isNull);
    expect(
      FeedbackStatusChip(status: received.single.status, stage: null).label,
      'Unknown status',
    );
    expect(
      notice(),
      "This iPhone's Workbench is older than the home server's, so some things "
      'are not shown. Install the new version.',
    );
  });

  test('of equal versions, a broken answer is an ordinary error', () async {
    ownVersionIs(_newer);
    others.macAnswers['/dashboard'] = {'readAt': 7};

    await expectLater(
      others.mac.fetchDashboard(),
      throwsA(
        isA<UnreadableAnswer>()
            .having((error) => error.skew, 'skew', null)
            .having(
              (error) => '$error',
              'text',
              allOf(contains('could not be read'), isNot(contains('older'))),
            ),
      ),
    );
    expect(notice(), isNull);
  });

  for (final (:who, :own, :mac) in [
    (who: "the Mac's", own: _older, mac: null),
    (who: "the app's", own: null, mac: _newer),
    // What pubspec.yaml gives a build that was not stamped.
    (who: "the app's, unstamped,", own: '1', mac: _newer),
  ]) {
    test('when $who version is not known, nothing is blamed on it', () async {
      ownVersionIs(own);
      others
        ..macVersion = mac
        ..macAnswers['/dashboard'] = dashboardJson(measure: 'deploysMended');
      expect((await others.mac.fetchDashboard()).series, hasLength(1));
      expect(notice(), isNull);

      others.macAnswers['/dashboard'] = {'readAt': 7};
      await expectLater(
        others.mac.fetchDashboard(),
        throwsA(
          isA<UnreadableAnswer>().having((error) => error.skew, 'skew', null),
        ),
      );
      expect(notice(), isNull);
    });
  }

  test('different versions alone say nothing', () async {
    others.macAnswers['/dashboard'] = dashboardJson();
    await others.mac.fetchDashboard();
    expect(notice(), isNull);
  });

  test('the line stays through answers that read whole, and goes once the '
      'versions are the same', () async {
    var changes = 0;
    VersionSkewWatch.ofThisApp.shown.addListener(() => changes++);
    for (var poll = 0; poll < 3; poll++) {
      others.macAnswers['/dashboard'] = dashboardJson(
        measure: poll.isEven ? 'deploysMended' : 'deploysWorked',
      );
      await others.mac.fetchDashboard();
      expect(notice(), _phoneIsOlder);
    }
    expect(changes, 1);

    others.macVersion = _older;
    await others.mac.fetchDashboard();
    expect(notice(), isNull);
    expect(changes, 2);
  });

  test('a Dashboard that cannot be read falls back to the saved copy, which '
      'says who wrote it', () async {
    others
      ..macAnswers['/dashboard'] = {'readAt': 7}
      ..homeServerAnswers['/dashboard-snapshot'] = {
        'report': {...dashboardJson(), 'writtenByVersion': _newer},
      };
    final DashboardFeed feed = dashboard();
    await feed.load();

    expect(feed.report, isNotNull);
    expect(
      '${feed.macError}',
      "This iPhone's Workbench is older than the Mac's, so its answer could "
          'not be read. Install the new version.',
    );
  });

  test('with neither report readable, the screen has an error and nothing is '
      'thrown', () async {
    others
      ..macIsReachable = false
      ..homeServerAnswers['/dashboard-snapshot'] = {
        'report': {'readAt': 7, 'writtenByVersion': _newer},
      };
    final DashboardFeed feed = dashboard();
    await feed.load();

    expect(feed.report, isNull);
    expect(feed.macError, isA<ServerUnreachableException>());
    expect(notice(), _phoneIsOlder);
  });

  test('changing one phone switch keeps the kinds this version does not know '
      'switched off', () async {
    others.homeServerAnswers['/phone-alerts'] = {
      'muted': ['breaking'],
    };
    final DashboardFeed feed = dashboard();
    await feed.registerPhone('token');
    expect(feed.mutedOnPhone, isEmpty);
    await feed.switchPhoneAlerts(AlertKind.failed, isOn: false);

    expect(jsonDecode(others.homeServerRequests.last.body), {
      'muted': unorderedEquals(['breaking', 'failed']),
    });
  });

  test('an error report states every version', () async {
    AppError.moreAboutApp = () => VersionSkewWatch.ofThisApp.reportLines;
    addTearDown(() => AppError.moreAboutApp = () => const []);
    others.macAnswers['/dashboard'] = dashboardJson();
    await others.mac.fetchDashboard();

    expect(
      AppError('Load', 'it broke', null).report(title: 'Workbench'),
      allOf(
        contains(RegExp("This iPhone's Workbench: of .*$_older")),
        contains(RegExp("The Mac's Workbench: of .*$_newer")),
        contains("The home server's Workbench: version not known"),
      ),
    );
  });

  for (final (:name, :screen, :reader) in [
    (
      name: 'phone',
      screen: EScreenFixture.ethansIphone,
      reader: WorkbenchProgram.iphoneApp,
    ),
    (
      name: 'mac',
      screen: EScreenFixture.macWindow(width: 1100, height: 700),
      reader: WorkbenchProgram.macApp,
    ),
  ]) {
    testWidgetsAtScreenshotMoment('the notice over a Dashboard that shows the '
        'rest, on the $name', (tester) async {
      VersionSkewWatch.ofThisApp = VersionSkewWatch(
        reader: reader,
        ownVersion: () => WorkbenchVersion.tryParse(_older),
      );
      others.macAnswers['/dashboard'] = dashboardJson(
        measure: 'deploysMended',
        alert: unknownAlert,
      );
      final feed = DashboardFeed(
        trigger: sampleDeployTrigger(
          const [],
          fetchDashboard: others.mac.fetchDashboard,
        ),
        homeServer: others.homeServer,
      );
      final feedback = ReceivedFeedbackFeed(others.homeServer);
      await ERenderedScreen.show(
        tester,
        screen: screen,
        home: MacNoticeStrip(
          child: DashboardScreen(
            dashboard: feed,
            trigger: sampleDeployTrigger(const []),
            feedback: feedback,
            onFeedbackSelected: (_) {},
          ),
        ),
        body: (rendered) async {
          expect(
            find.textContaining('older than', findRichText: true),
            findsOneWidget,
          );
          expect(
            find.textContaining('The disk reports errors'),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await rendered.capture('version_notice_$name');
        },
      );
      await tester.pumpWidget(const SizedBox());
      feed.dispose();
      feedback.dispose();
    });
  }
}
