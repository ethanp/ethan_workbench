import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/build/build_requester.dart';
import 'package:workbench/checks/slow_checks.dart';
import 'package:workbench/commit/uncommitted_change_counts.dart';
import 'package:workbench/dashboard/dashboard_report.dart';
import 'package:workbench/deploy/deploy_queue.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/mac_status/mac_status_kind.dart';
import 'package:workbench/phone/deploy_http_client.dart';
import 'package:workbench/phone/mac_notice_strip.dart';
import 'package:workbench/phone/phone_home.dart';
import 'package:workbench/phone/phone_session.dart';
import 'package:workbench/plans/implementation_plan.dart';
import 'package:workbench/projects/source_repos_snapshot.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:workbench/run/local_run_state.dart';

import 'feedback_service_sample.dart';
import 'projects_screen_sample.dart';
import 'route_through_home_server_sample.dart';
import 'synced_workbench_data_sample.dart';

/// Which part of the way to the Mac is missing.
enum SampleReach { connected, macAway, noNetwork }

/// The whole phone app over [synced], with a Mac that answers only what the
/// phone is to ask it for. What was asked is in [askedPaths].
class SamplePhoneApp({
  required final SampleSyncedData synced,
  List<ReceivedFeedback> feedback = const [],
  SampleReach reach = SampleReach.connected,
  DateTime? lastHeardAt,
}) {
  this : _feedback = feedback {
    this.reach = reach;
    lastHeard = SampleLastHeardFile(lastHeardAt);
  }

  /// With something of every kind, a deploy and two local runs under way.
  static SampleSyncedData busyMac(List<WorkbenchProject> projects) {
    final DateTime now = clock.now();
    final data = SampleSyncedData.ofMac(
      projects: projects,
      queue: DeployQueue(
        waiting: SampleFleetActivity.deployQueue().waiting,
        active: [SampleFleetActivity.ongoingDeploy()],
      ),
      history: SampleFleetActivity.deployHistory(),
      runs: const [
        LocalRunState(
          status: LocalRunStatus.running,
          log: 'only the Mac has this line',
          readyForKeyCommands: true,
          projectId: 'books',
          projectName: 'books',
          deviceKey: 'meSim',
          deviceLabel: 'me-sim',
        ),
      ],
      agents: OpenAgents(
        agents: [
          AgentWork(
            sessionId: 'shelf',
            name: 'Sort the shelf by author',
            state: AgentState.working,
            stateSince: now.subtract(const Duration(minutes: 12)),
            changedFiles: const ['/code/books/lib/shelf.dart'],
          ),
          AgentWork(
            sessionId: 'tax',
            name: 'Check the tax table',
            state: AgentState.finished,
            stateSince: now.subtract(const Duration(hours: 1)),
            changedFiles: const ['/code/finances/lib/tax.dart'],
          ),
        ],
      ),
    );
    data.publish(
      MacStatusKind.repos,
      SourceReposSnapshot(
        fleetLineAgeSubtitle: '226.8k',
        agents: const [],
        repos: [
          for (final (index, project) in projects.indexed)
            SourceRepoSnapshot(
              repoId: project.projectId,
              gitRoot: project.path,
              counts: UncommittedChangeCounts(
                added: index.isEven ? 0 : index * 12,
                removed: index.isEven ? 0 : index,
                isClean: index.isEven,
              ),
              lineAgeSubtitle: '${index + 4}.2k',
              projects: [
                SourceProjectSnapshot(
                  projectId: project.projectId,
                  path: project.path,
                  counts: null,
                ),
              ],
            ),
        ],
      ).toJson(),
    );
    data.publish(MacStatusKind.plans, {
      'plans': [
        ImplementationPlan(
          id: 'plan',
          title: 'Shelves by mood',
          objective: 'Find a book for tonight',
          documentPath: 'plans/shelves.md',
          revision: 1,
          updatedAt: now.subtract(const Duration(hours: 2)),
          assignments: const [
            ImplementationAssignment(
              id: 'A',
              title: 'Mood tags',
              track: 'Books',
              prerequisites: [],
              owner: 'Claude',
              state: AssignmentState.inProgress,
            ),
          ],
        ).toJson(),
      ],
    });
    data.publish(
      MacStatusKind.slowChecks,
      const SlowChecks(
        ranked: [
          SlowTestFile(
            project: 'books',
            file: 'test/shelf_test.dart',
            typicalRun: Duration(seconds: 25),
            weekTotal: Duration(minutes: 9),
            slowestTest: 'draws every month',
            slowestTestRun: Duration(seconds: 12),
          ),
        ],
        costliestSuite: null,
        loadAverage: 4,
        coreCount: 8,
        testRunsNow: 0,
      ).toJson(),
    );
    return data;
  }

  final List<ReceivedFeedback> _feedback;
  late SampleReach reach;
  late final SampleLastHeardFile lastHeard;

  /// `POST /status/refresh`, without the relay's `/mac`.
  final List<String> askedPaths = [];

  /// Every kind that the Mac was asked to publish.
  final List<String> refreshedKinds = [];

  /// Called with each command, which then counts as carried out.
  void Function(http.Request command)? onCommand;

  late final session = PhoneSession(
    syncedData: synced,
    lastHeardFile: lastHeard,
    serverClient: DeployServerClient(
      requestedBy: BuildRequester.iphoneApp,
      route: sampleRouteThroughHomeServer(),
      httpClient: MockClient(_answerAsMac),
    ),
  );

  Future<http.Response> _answerAsMac(http.Request request) async {
    final String asked = request.url.path.replaceFirst('/mac', '');
    askedPaths.add('${request.method} $asked');
    switch (reach) {
      case SampleReach.noNetwork:
        throw http.ClientException('HTTP connection timed out');
      case SampleReach.macAway:
        return http.Response(
          jsonEncode({
            'error': 'macAway',
            'reason': 'macAway',
            'lastSeenAt': lastSeenAt.toUtc().toIso8601String(),
          }),
          503,
        );
      case SampleReach.connected:
    }
    if (asked == '/status/refresh') {
      refreshedKinds.addAll(
        (jsonDecode(request.body)['kinds'] as List<dynamic>).cast<String>(),
      );
    }
    if (request.method == 'POST') onCommand?.call(request);
    final Object answer = switch (asked) {
      '/dashboard' => _dashboardAt(clock.now()).toJson(),
      '/factory' => {
        ...SampleSyncedData.emptyFactory,
        'vitalsHistory': [
          {
            'at': clock.now().millisecondsSinceEpoch,
            'load': 1,
            'memoryUsedGB': 8,
            'swapUsedGB': 0,
            'freeDiskGB': 100,
          },
        ],
      },
      '/jobs/job-finances-ios' => SampleFleetActivity.ongoingDeploy().toJson(),
      _ => <String, Object?>{},
    };
    return http.Response.bytes(utf8.encode(jsonEncode(answer)), 200);
  }

  static DashboardReport _dashboardAt(DateTime readAt) => DashboardReport(
    readAt: readAt,
    alerts: const [],
    series: const [],
    sessions: const [],
  );

  /// What the relay says while the Mac is away.
  DateTime lastSeenAt = clock.now().subtract(const Duration(minutes: 20));

  /// The app under [MacNoticeStrip], as `main` puts it.
  Future<void> show(
    WidgetTester tester, {
    required Future<void> Function(ERenderedScreen rendered) body,
  }) => ERenderedScreen.show(
    tester,
    wrapApp: (app) =>
        MacNoticeStrip(lastKnownStatus: session.lastKnownStatus, child: app),
    home: PhoneHome(
      session: session,
      feedbackService: sampleFeedbackService(
        received: _feedback,
        dashboardSnapshot: _dashboardAt(lastSeenAt).toJson(),
        isReachable: () => reach != SampleReach.noNetwork,
      ),
    ),
    body: body,
  );

  static Future<void> selectTab(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(of: find.byType(ETabBar), matching: find.text(label)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// Ends its timers.
  static Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 15));
  }
}
