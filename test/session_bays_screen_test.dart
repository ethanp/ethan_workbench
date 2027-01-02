import 'dart:async';
import 'dart:io';

import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/factory/factory_timeline_record.dart';
import 'package:workbench/factory/session_bays/session_bays_chart.dart';
import 'package:workbench/factory/session_bays/session_bays_screen.dart';
import 'package:workbench/factory/session_bays/session_bays_totals.dart';
import 'package:workbench/factory/session_bays/time_rail.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/feedback/received_feedback_feed.dart';
import 'package:workbench/projects/project_app_icon_tile.dart';
import 'package:workbench/projects/workbench_project.dart';

import 'support/feedback_service_sample.dart';
import 'support/projects_screen_sample.dart';

void main() {
  DateTime ago(int minutes) =>
      screenshotMoment.subtract(Duration(minutes: minutes));

  const apps = ['books', 'finances', 'health', 'workbench', 'workouts'];

  final List<WorkbenchProject> projects = [
    for (final app in apps)
      WorkbenchProject(
        projectId: app,
        name: app,
        path: '/code/Flutter/$app',
        platforms: const {DeployPlatform.ios, DeployPlatform.macos},
        iconPngBytes: File('test/support/app_icons/$app.png').readAsBytesSync(),
      ),
  ];

  // Each stretch of work: its bay, item, app, what was asked, and the minutes
  // ago it began and ended.
  const work = [
    (1, 'lane0010', 'finances', 'Payee search', 640, 530),
    (0, 'lane0011', 'workbench', 'Queue order on the phone', 600, 440),
    (2, 'lane0012', 'health', 'Weekly averages', 560, 480),
    (1, 'lane0013', 'books', 'Cover on the lock screen', 470, 300),
    (2, 'lane0014', 'workouts', 'Warm up sets', 400, 260),
    (0, 'lane0001', 'workouts', 'Rest timer under the sets', 330, 205),
    (1, 'lane0002', 'books', 'Shelf by series', 240, 190),
    (2, 'lane0003', 'finances', 'FIRE age on the header', 215, 130),
    (0, 'lane0004', 'health', 'Trend line for sleep', 180, 118),
    (1, 'lane0006', 'workouts', 'Hang grip in the log', 140, 84),
    (2, 'lane0007', 'books', 'Sort by last read', 100, 52),
    (0, 'lane0008', 'finances', 'Rule from a payee', 74, null),
    (1, 'lane0009', 'health', 'Note tags', 46, null),
  ];

  InstallRun install(
    String jobId,
    String app,
    DeployPlatform platform, {
    required int at,
    DeployJobStatus status = DeployJobStatus.succeeded,
  }) => InstallRun(
    jobId: jobId,
    projectId: app,
    platform: platform,
    status: status,
    startedAt: ago(at),
    endedAt: ago(at - 1),
    requestedAt: ago(at),
    requestedBy: 'iPhone app',
  );

  TrainRun train(
    int from,
    int to,
    List<String> idStarts, {
    List<String> deployJobIds = const [],
    List<String> jobIdsAfterWorkout = const [],
  }) => TrainRun(
    startedAt: ago(from),
    endedAt: ago(to),
    itemIdStarts: idStarts,
    deployJobIds: deployJobIds,
    jobIdsAfterWorkout: jobIdsAfterWorkout,
    testRuns: [TimelineSpan(from: ago(from - 2), to: ago(to + 4))],
  );

  /// Six weeks with fewer sessions the further back.
  final List<SessionRun> earlierSessions = [
    for (int day = 1; day <= 42; day++)
      for (int bay = 0; bay < 3; bay++)
        for (int slot = 0; slot < 4 - day ~/ 12; slot++)
          SessionRun(
            bay: bay,
            itemIds: ['old${(day + bay * 2 + slot) % 5}0000-0000-0000-0000'],
            startedAt: ago(day * 1440 - slot * 300 - bay * 40),
            endedAt: ago(
              day * 1440 - slot * 300 - bay * 40 - 90 - (day * 37 + slot) % 150,
            ),
            testRuns: const [],
          ),
  ]..sort((left, right) => left.startedAt.compareTo(right.startedAt));

  final record = FactoryTimelineRecord(
    earliest: ago(42 * 1440),
    sessions: [
      ...earlierSessions.where(
        (session) => session.endedAt!.isBefore(ago(650)),
      ),
      for (final (bay, id, _, _, from, to) in work)
        SessionRun(
          bay: bay,
          itemIds: ['$id-0000-0000-0000'],
          startedAt: ago(from),
          endedAt: to == null ? null : ago(to),
          testRuns: [TimelineSpan(from: ago(from - 12), to: ago(from - 22))],
        ),
    ],
    trains: [
      for (int day = 42; day >= 1; day--)
        train(day * 1440 - 300, day * 1440 - 325, const []),
      train(520, 490, ['lane0010']),
      train(430, 405, ['lane0011', 'lane0012']),
      train(250, 228, ['lane0013', 'lane0014']),
      train(112, 88, ['lane0003', 'lane0004']),
      train(
        48,
        30,
        ['lane0006'],
        deployJobIds: ['held'],
        jobIdsAfterWorkout: ['held'],
      ),
    ],
    installs: [
      for (int day = 42; day >= 1; day--)
        for (final platform in DeployPlatform.values)
          install(
            'old-$day-${platform.name}',
            apps[day % 5],
            platform,
            at: day * 1440 - 330,
          ),
      install('finances-mac', 'finances', DeployPlatform.macos, at: 488),
      install('health-phone', 'health', DeployPlatform.ios, at: 400),
      install('health-mac', 'health', DeployPlatform.macos, at: 398),
      install(
        'books-phone',
        'books',
        DeployPlatform.ios,
        at: 226,
        status: DeployJobStatus.failed,
      ),
      install('books-mac', 'books', DeployPlatform.macos, at: 221),
      install('finances-phone', 'finances', DeployPlatform.ios, at: 86),
      install('held', 'workouts', DeployPlatform.ios, at: 12),
      install('workouts-mac', 'workouts', DeployPlatform.macos, at: 10),
      install('by-hand', 'workouts', DeployPlatform.macos, at: 7),
    ],
  );

  final List<ReceivedFeedback> received = [
    for (int app = 0; app < apps.length; app++)
      ReceivedFeedback(
        id: 'old${app}0000-0000-0000-0000',
        app: apps[app],
        message: 'Something earlier',
        sentAt: ago(43 * 1440),
        platform: 'iOS 430x932',
        status: FeedbackStatus.resolved,
        hasScreenshot: false,
      ),
    for (final (_, id, app, asked, from, to) in work)
      ReceivedFeedback(
        id: '$id-0000-0000-0000',
        app: app,
        message: id == 'lane0006'
            ? 'Show which grip I used when I look back at a hang.'
            : asked,
        summary: asked,
        sentAt: ago(from + 1),
        platform: 'iOS 430x932',
        status: to == null ? FeedbackStatus.working : FeedbackStatus.resolved,
        hasScreenshot: false,
        startedAt: ago(from),
        resolvedAt: to == null ? null : ago(to - 10),
      ),
  ];

  Future<void> showBays(
    WidgetTester tester, {
    required Future<void> Function(ERenderedScreen rendered) body,
    EScreenFixture screen = EScreenFixture.ethansIphone,
    FactoryTimelineRecord? timeline,
    Future<void> Function(DateTime since)? onTimelineRead,
    ValueChanged<String>? onFeedbackSelected,
    ValueNotifier<bool>? isOnScreen,
  }) async {
    final feedback = ReceivedFeedbackFeed(
      sampleFeedbackService(received: received),
    );
    // The app colors are read from the icons in real time.
    await tester.runAsync(
      () => Future.wait([
        for (final project in projects)
          ProjectAppIconTile.titleColor(project.iconPngBytes!),
      ]),
    );
    if (screen == EScreenFixture.ethansIphone) {
      tester.view.padding = const FakeViewPadding(top: 177, bottom: 102);
      addTearDown(tester.view.resetPadding);
    }
    final bays = SessionBaysScreen(
      trigger: sampleDeployTrigger(
        projects,
        factoryTimeline: timeline ?? record,
        onTimelineRead: onTimelineRead,
      ),
      feedback: feedback,
      onFeedbackSelected: onFeedbackSelected ?? (_) {},
    );
    await ERenderedScreen.show(
      tester,
      screen: screen,
      home: ValueListenableBuilder(
        valueListenable: isOnScreen ?? ValueNotifier(true),
        builder: (_, isEnabled, _) =>
            TickerMode(enabled: isEnabled, child: bays),
      ),
      body: body,
    );
    await tester.pumpWidget(const SizedBox());
    feedback.dispose();
  }

  TimeRail rail(WidgetTester tester) =>
      tester.widget<TimeRail>(find.byType(TimeRail));

  for (final (name, screen) in [
    ('phone', EScreenFixture.ethansIphone),
    ('mac', EScreenFixture.macWindow(width: 1200, height: 800)),
  ]) {
    testWidgetsAtScreenshotMoment(
      'each quick range shows that long until now, on the $name',
      (tester) async {
        await showBays(
          tester,
          screen: screen,
          body: (rendered) async {
            await rendered.capture('bays_12h_$name');
            for (final (label, length) in [
              ('3h', const Duration(hours: 3)),
              ('24h', const Duration(hours: 24)),
              ('72h', const Duration(hours: 72)),
              ('1w', const Duration(days: 7)),
              ('1m', const Duration(days: 30)),
              // No further back than the record goes.
              ('1y', const Duration(days: 42)),
              ('All', const Duration(days: 42)),
            ]) {
              await tester.tap(find.text(label));
              await rendered.settle();
              // A read moves now on by the moment it takes.
              expect(
                rail(tester).shown.length.inMinutes,
                length.inMinutes,
                reason: label,
              );
              expect(find.text('now'), findsOneWidget);
              expect(
                find.byType(SessionBaysTotals),
                length > const Duration(days: 2)
                    ? findsOneWidget
                    : findsNothing,
              );
              expect(tester.takeException(), isNull);
              await rendered.capture('bays_${label.toLowerCase()}_$name');
            }
          },
        );
      },
    );
  }

  testWidgetsAtScreenshotMoment(
    'the rail’s handles set how much shows, and its middle slides it',
    (tester) async {
      await showBays(
        tester,
        body: (rendered) async {
          final Rect track = tester.getRect(find.byType(TimeRail));
          double yOf(DateTime time) =>
              track.top +
              track.height *
                  rail(tester).span.to.difference(time).inSeconds /
                  rail(tester).span.length.inSeconds;
          Future<void> dragFrom(DateTime time, double distance) async {
            final gesture = await tester.startGesture(
              Offset(track.center.dx, yOf(time)),
            );
            final spanHeld = rail(tester).span;
            for (int step = 0; step < 5; step++) {
              await gesture.moveBy(Offset(0, distance / 5));
              await tester.pump();
              expect(rail(tester).span, spanHeld);
            }
            await gesture.up();
            await rendered.settle();
          }

          final before = rail(tester).shown;
          final Duration perPixel =
              rail(tester).span.length * (1 / track.height);
          void expectNear(DateTime actual, DateTime expected) =>
              expect(actual.difference(expected).abs(), lessThan(perPixel * 2));

          await dragFrom(before.from, 50);
          final longer = rail(tester).shown;
          expectNear(longer.to, before.to);
          expectNear(longer.from, before.from.subtract(perPixel * 50));

          final Duration perPixelLonger =
              rail(tester).span.length * (1 / track.height);
          await dragFrom(longer.middle, 60);
          final slid = rail(tester).shown;
          expect(slid.length, longer.length);
          expectNear(slid.to, longer.to.subtract(perPixelLonger * 60));
          expect(find.text('now'), findsNothing);
          await rendered.capture('bays_slid_phone');

          // Dragged past the other handle, it stops short of it.
          await dragFrom(slid.to, 2000);
          expect(rail(tester).shown.length, const Duration(hours: 1));
          expect(rail(tester).shown.from, slid.from);

          // The chart itself slides too, and no further than now.
          await tester.dragFrom(
            tester.getRect(find.byType(SessionBaysChart)).center,
            const Offset(0, 300),
          );
          await rendered.settle();
          expect(rail(tester).shown.length, const Duration(hours: 1));
          expect(rail(tester).shown.from.isAfter(slid.from), isTrue);
        },
      );
    },
  );

  testWidgetsAtScreenshotMoment('selecting a row of totals shows that stretch '
      'alone', (tester) async {
    await showBays(
      tester,
      body: (rendered) async {
        await tester.tap(find.text('1w'));
        await rendered.settle();
        await tester.tapAt(tester.getCenter(find.byType(SessionBaysTotals)));
        await rendered.settle();
        expect(rail(tester).shown.length, const Duration(hours: 24));
        expect(find.byType(SessionBaysChart), findsOneWidget);
      },
    );
  });

  testWidgetsAtScreenshotMoment(
    'reads further back only once the rail reaches there',
    (tester) async {
      final List<int> hoursAsked = [];
      await showBays(
        tester,
        onTimelineRead: (since) async =>
            hoursAsked.add(screenshotMoment.difference(since).inHours),
        body: (rendered) async {
          expect(hoursAsked, [72]);
          await tester.tap(find.text('3h'));
          await rendered.settle();
          expect(hoursAsked, [72]);
          await tester.tap(find.text('All'));
          await rendered.settle();
          expect(hoursAsked, [72, 42 * 24]);
          await tester.tap(find.text('1w'));
          await rendered.settle();
          expect(hoursAsked, hasLength(2));
        },
      );
    },
  );

  testWidgetsAtScreenshotMoment(
    'reads only while on screen, and a later read that fails keeps the chart',
    (tester) async {
      var reads = 0;
      var isAnswering = true;
      final isOnScreen = ValueNotifier(false);
      await showBays(
        tester,
        isOnScreen: isOnScreen,
        onTimelineRead: (_) async {
          reads++;
          if (!isAnswering) throw const SocketException('asleep');
        },
        body: (rendered) async {
          await tester.pump(const Duration(minutes: 20));
          expect(reads, 0);
          expect(find.text('Reading what the bays did'), findsOneWidget);

          isOnScreen.value = true;
          await rendered.settle();
          expect(reads, 1);

          for (final state in [
            AppLifecycleState.inactive,
            AppLifecycleState.hidden,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(state);
          }
          await tester.pump(const Duration(minutes: 20));
          expect(reads, 1);
          // The states an app passes through on its way back.
          for (final state in [
            AppLifecycleState.inactive,
            AppLifecycleState.resumed,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(state);
          }

          isAnswering = false;
          await tester.pump(const Duration(minutes: 5));
          await rendered.settle();
          expect(reads, 2);
          expect(find.textContaining('Could not read again'), findsOneWidget);
          expect(find.byType(SessionBaysChart), findsOneWidget);
          await rendered.capture('bays_unread_phone');
        },
      );
    },
  );

  testWidgetsAtScreenshotMoment(
    'a session, its train and its install each tell about themselves',
    (tester) async {
      final List<String> opened = [];
      await showBays(
        tester,
        onFeedbackSelected: opened.add,
        body: (rendered) async {
          await tester.tap(find.byTooltip('Workouts: Hang grip in the log'));
          await rendered.settle();
          expect(
            find.textContaining('56m · 10m of it testing'),
            findsOneWidget,
          );
          await rendered.capture('bays_session_phone');
          await tester.tap(find.text('Open in Feedback ›'));
          await rendered.settle();
          expect(opened, ['lane0006-0000-0000-0000']);
          expect(find.text('Open in Feedback ›'), findsNothing);

          await tester.tap(find.byTooltip(RegExp(r'train\nWorkouts: Hang')));
          await rendered.settle();
          expect(find.text('18m · 1 aboard'), findsOneWidget);
          await tester.tapAt(const Offset(5, 300));
          await rendered.settle();
          expect(find.text('18m · 1 aboard'), findsNothing);

          await tester.tap(find.byTooltip('Workouts on iPhone: Succeeded'));
          await rendered.settle();
          expect(find.text('Installed on iPhone'), findsOneWidget);
          expect(find.textContaining('which grip I used'), findsOneWidget);
          expect(
            find.textContaining('18m after the train, as no install runs'),
            findsOneWidget,
          );
          tester.state<NavigatorState>(find.byType(Navigator)).pop();
          await rendered.settle();

          // Two within minutes share a mark.
          await tester.tap(find.byTooltip('2 installs'));
          await rendered.settle();
          expect(find.text('2 installs on Mac'), findsOneWidget);
          await rendered.capture('bays_installs_phone');
          await tester.tap(find.text('Workouts').first);
          await rendered.settle();
          expect(find.text('Installed on Mac'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    },
  );

  testWidgetsAtScreenshotMoment('sessions past the limit get lanes too', (
    tester,
  ) async {
    await showBays(
      tester,
      timeline: FactoryTimelineRecord(
        trains: const [],
        sessions: [
          for (int bay = 0; bay < 6; bay++)
            SessionRun(
              bay: bay,
              itemIds: ['${work[bay].$2}-0000-0000-0000'],
              startedAt: ago(300 - bay * 20),
              endedAt: ago(100 + bay * 7),
              testRuns: const [],
            ),
        ],
      ),
      body: (rendered) async {
        expect(find.text('Over 3'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await rendered.capture('bays_over_limit_phone');
      },
    );
  });
}
