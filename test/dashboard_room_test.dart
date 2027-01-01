import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/dashboard/dashboard_alerts.dart';
import 'package:workbench/dashboard/dashboard_report.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/factory/bay_hold.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/feedback_service/server/dashboard_looks.dart';
import 'package:workbench/self_improvement/self_improvement_status.dart';

void main() {
  final now = DateTime(2027, 1, 10, 15);

  ReceivedFeedback item(
    String id, {
    FeedbackStatus status = FeedbackStatus.working,
    DateTime? resolvedAt,
    String? baySession,
    bool hasAfterScreenshot = false,
  }) => ReceivedFeedback(
    id: '$id-0000-0000-0000-000000000000',
    app: 'books',
    message: id,
    sentAt: now.subtract(const Duration(days: 1)),
    platform: 'ios',
    status: status,
    hasScreenshot: false,
    baySession: baySession,
    resolvedAt: resolvedAt,
    shippedAt: resolvedAt,
    hasAfterScreenshot: hasAfterScreenshot,
  );

  test('the room line names the one thing that holds new work', () {
    final twoBusy = [
      item('aaaaaaaa', baySession: 'one'),
      item('bbbbbbbb', baySession: 'two'),
    ];
    String? holdup({
      List<ReceivedFeedback>? feedback,
      bool isIntakeClosed = false,
      double freeDiskGB = 100,
      double sessionUsed = 10,
      List<BayHold> bayHolds = const [],
    }) => DashboardCircumstances(
      now: now,
      feedback: feedback ?? twoBusy,
      isIntakeClosed: isIntakeClosed,
      freeDiskGB: freeDiskGB,
      bayHolds: bayHolds,
      claudeLimits: ClaudePlanLimits(
        sessionUsed: sessionUsed,
        weeklyUsed: 20,
        weeklyResetsAt: now.add(const Duration(days: 2)),
        readAt: now,
      ),
    ).room!.holdup;

    expect(holdup(), isNull);
    expect(
      holdup(
        feedback: [
          ...twoBusy,
          item('cccccccc', baySession: 'three'),
        ],
      ),
      'all 3 bays are busy',
    );
    expect(
      holdup(
        bayHolds: const [
          BayHold(BayHoldCause.releaseTrain, 'the release train'),
        ],
      ),
      'the free bay is held for the release train',
    );
    expect(holdup(isIntakeClosed: true), 'intake is closed');
    expect(holdup(freeDiskGB: 12.4), 'only 12 GB of disk is free');
    expect(holdup(sessionUsed: 97), "Claude's 5-hour limit is 97% used");
  });

  DeployRunRecord deploy(DeployJobStatus status, int hoursAgo) {
    final DateTime at = now.subtract(Duration(hours: hoursAgo));
    return DeployRunRecord(
      runId: '$hoursAgo',
      projectId: 'books',
      projectName: 'books',
      platform: DeployPlatform.ios,
      force: false,
      status: status,
      startedAt: at,
      finishedAt: at,
    );
  }

  test('a repaired deploy is news until it fails again', () {
    List<DashboardChange> changes(List<DeployRunRecord> newestFirst) =>
        DashboardCircumstances(now: now, deploys: newestFirst).changes;

    final repaired = [
      deploy(DeployJobStatus.succeeded, 1),
      deploy(DeployJobStatus.succeeded, 2),
      deploy(DeployJobStatus.failed, 3),
    ];
    final DashboardChange repair = changes(repaired).single;
    expect(repair.failedAt, now.subtract(const Duration(hours: 3)));
    expect(repair.at, now.subtract(const Duration(hours: 2)));
    expect(repair.isSince(now.subtract(const Duration(hours: 4))), isTrue);
    expect(repair.isSince(now.subtract(const Duration(minutes: 150))), isFalse);

    expect(changes([deploy(DeployJobStatus.failed, 0), ...repaired]), isEmpty);
  });

  test('shipped feedback is news, under the hood without a picture', () {
    final List<DashboardChange> changes = DashboardCircumstances(
      now: now,
      feedback: [
        item(
          'aaaaaaaa',
          status: FeedbackStatus.resolved,
          resolvedAt: now.subtract(const Duration(hours: 2)),
          hasAfterScreenshot: true,
        ),
        item(
          'bbbbbbbb',
          status: FeedbackStatus.resolved,
          resolvedAt: now.subtract(const Duration(hours: 1)),
        ),
        item('cccccccc'),
      ],
    ).changes;

    expect(
      [for (final change in changes) (change.title, change.isUnderTheHood)],
      [('bbbbbbbb', true), ('aaaaaaaa', false)],
    );
  });

  test('a look within 30 minutes of the last keeps its mark', () async {
    final Directory folder = Directory.systemTemp.createTempSync('looks');
    addTearDown(() => folder.deleteSync(recursive: true));
    final looks = DashboardLooks(folder: folder.path);
    final DateTime first = DateTime.utc(2027, 1, 10, 9);
    DateTime after(int minutes) => first.add(Duration(minutes: minutes));

    expect(await looks.look(first), isNull);
    expect(await looks.look(after(20)), isNull);
    expect(await looks.markAt(after(90)), after(20));
    expect(await looks.look(after(90)), after(20));
    expect(await looks.look(after(100)), after(20));
    expect(await looks.look(after(160)), after(100));
  });
}
