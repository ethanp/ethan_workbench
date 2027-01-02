import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:ethan_sync/ethan_sync.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:powersync/sqlite_async.dart';
import 'package:workbench/build/build_requester.dart';
import 'package:workbench/mac_status/mac_status_kind.dart';
import 'package:workbench/mac_status/mac_status_publisher.dart';
import 'package:workbench/phone/deploy_http_client.dart';
import 'package:workbench/phone/last_known_status.dart';
import 'package:workbench/phone/published_status_tables.dart';
import 'package:workbench/phone/server_request_exception.dart';
import 'package:workbench/phone/status_from_home_server.dart';
import 'package:workbench/phone/synced_status.dart';
import 'package:workbench/sync/powersync_schema.dart';

import 'support/route_through_home_server_sample.dart';
import 'support/synced_workbench_data_sample.dart';

void main() {
  final DateTime noon = DateTime(2027, 1, 5, 12);

  group('asking the Mac to refresh', () {
    late List<Set<String>> asked;
    late bool doesMacAnswer;
    late StatusFromHomeServer statusUpdates;

    /// Runs [body] on a fake clock that starts at [noon].
    void onFakeClock(void Function(FakeAsync time) body) => fakeAsync((time) {
      asked = [];
      doesMacAnswer = true;
      final synced = SampleSyncedData();
      final server = DeployServerClient(
        requestedBy: BuildRequester.iphoneApp,
        route: sampleRouteThroughHomeServer(),
        httpClient: MockClient((request) async {
          expect(request.url.path, '/mac/status/refresh');
          asked.add({...(jsonDecode(request.body)['kinds'] as List).cast()});
          return doesMacAnswer
              ? http.Response('{}', 200)
              : http.Response('{"reason": "macAway", "error": "away"}', 503);
        }),
      );
      final lastKnown = LastKnownStatusWatch(
        whyMacIsUnreachable: server.whyMacIsUnreachable,
        lastAnsweredAt: server.lastAnsweredAt,
        syncedData: synced,
        lastHeardFile: SampleLastHeardFile(),
      );
      statusUpdates = StatusFromHomeServer(
        server: server,
        syncedData: synced,
        lastKnownStatus: lastKnown,
      );
      body(time);
      statusUpdates.close();
      lastKnown.dispose();
    }, initialTime: noon);

    test('asks at once and again while a screen shows it, for nothing that no '
        'screen shows', () {
      onFakeClock((time) {
        time.elapse(const Duration(minutes: 5));
        expect(asked, isEmpty);

        statusUpdates.startShowing({MacStatusKind.agents});
        statusUpdates.startShowing({MacStatusKind.deployQueue});
        time.elapse(const Duration(milliseconds: 10));
        expect(asked, [
          {'agents', 'deployQueue'},
        ]);

        time.elapse(const Duration(minutes: 1));
        expect(asked.length, inInclusiveRange(4, 6));

        statusUpdates.stopShowing({MacStatusKind.agents});
        asked.clear();
        time.elapse(const Duration(minutes: 1));
        expect(asked, isNotEmpty);
        expect(asked.expand((kinds) => kinds).toSet(), {'deployQueue'});

        statusUpdates.stopShowing({MacStatusKind.deployQueue});
        asked.clear();
        time.elapse(const Duration(minutes: 5));
        expect(asked, isEmpty);
      });
    });

    test('stays quiet while the app is off the screen, and asks at once when '
        'it is back', () {
      onFakeClock((time) {
        statusUpdates.startShowing({MacStatusKind.backups});
        time.elapse(const Duration(seconds: 1));
        statusUpdates.pause();
        asked.clear();
        time.elapse(const Duration(hours: 1));
        expect(asked, isEmpty);
        statusUpdates.resume();
        time.elapse(const Duration(milliseconds: 10));
        expect(asked, hasLength(1));
      });
    });

    test('tries again within 10 s of a Mac that did not answer', () {
      onFakeClock((time) {
        doesMacAnswer = false;
        statusUpdates.startShowing({MacStatusKind.backups});
        time.elapse(const Duration(seconds: 1));
        expect(asked, hasLength(1));
        doesMacAnswer = true;
        time.elapse(const Duration(seconds: 10));
        expect(asked, hasLength(2));
      });
    });
  });

  group('how old the status is', () {
    final whyMacIsUnreachable = ValueNotifier<ServerUnreachableException?>(
      null,
    );
    final lastAnsweredAt = ValueNotifier<DateTime?>(null);

    void watching(
      SampleSyncedData synced,
      SampleLastHeardFile lastHeardFile,
      void Function(FakeAsync time, LastKnownStatusWatch watch) body,
    ) => fakeAsync((time) {
      whyMacIsUnreachable.value = null;
      lastAnsweredAt.value = null;
      final watch = LastKnownStatusWatch(
        whyMacIsUnreachable: whyMacIsUnreachable,
        lastAnsweredAt: lastAnsweredAt,
        syncedData: synced,
        lastHeardFile: lastHeardFile,
      );
      time.flushMicrotasks();
      body(time, watch);
      watch.dispose();
    }, initialTime: noon);

    test('the time the home server last saw the Mac, once it is away', () {
      watching(SampleSyncedData(), SampleLastHeardFile(), (time, watch) {
        lastAnsweredAt.value = noon;
        expect(watch.value, isNull);
        whyMacIsUnreachable.value = ServerUnreachableException(
          cause: ServerUnreachableCause.macAway,
          lastSeenAt: noon.add(const Duration(minutes: 14)),
        );
        expect(
          watch.value!.line,
          'As of 12:14 PM. The MacBook is asleep or offline.',
        );
        whyMacIsUnreachable.value = null;
        expect(watch.value, isNull);
      });
    });

    test('kept across launches, with the day once that is not today', () {
      final lastHeard = SampleLastHeardFile(
        noon.subtract(const Duration(days: 1)),
      );
      watching(SampleSyncedData(isConnected: false), lastHeard, (time, watch) {
        whyMacIsUnreachable.value = ServerUnreachableException(
          cause: ServerUnreachableCause.homeServerNotReached,
        );
        expect(watch.value!.line, startsWith('As of Mon, Jan 4, 12:00 PM. '));
      });
    });

    test('what has not synced yet does not count as known', () {
      final synced = SampleSyncedData();
      final DateTime oneHourAgo = noon.subtract(const Duration(hours: 1));
      watching(synced, SampleLastHeardFile(oneHourAgo), (time, watch) {
        synced.isCaughtUp.value = false;
        lastAnsweredAt.value = noon;
        whyMacIsUnreachable.value = ServerUnreachableException(
          cause: ServerUnreachableCause.macAway,
          lastSeenAt: noon,
        );
        expect(watch.value!.asOf, oneHourAgo);
        synced.isCaughtUp.value = true;
        expect(watch.value!.asOf, noon);
      });
    });

    test('sync that stays down is said, and is not the Mac being away', () {
      final synced = SampleSyncedData();
      watching(synced, SampleLastHeardFile(noon), (time, watch) {
        synced.setConnected(false);
        time.elapse(const Duration(seconds: 5));
        expect(watch.value, isNull);
        time.elapse(const Duration(seconds: 6));
        expect(watch.value!.isMacAway, isFalse);
        expect(watch.value!.line, contains('not sending updates'));
        synced.setConnected(true);
        expect(watch.value, isNull);
      });
    });
  });

  group('the synced tables', () {
    late Directory emptySnapshot;
    late SqliteDatabase database;
    late Map<String, dynamic> projectsReport;
    late Map<String, dynamic> trainReport;

    setUp(() async {
      emptySnapshot = await Directory.systemTemp.createTemp('synced_status');
      database = await RealDataSnapshot(emptySnapshot)
          .openWith(workbenchSchema);
      trainReport = {'riders': <Object>[]};
      projectsReport = {
        'projects': [
          {
            'projectId': 'books',
            'name': 'books',
            'path': '/code/books',
            'platforms': ['ios'],
            MacStatusKind.projectIconKey: base64Encode([1, 2, 3]),
          },
        ],
      };
    });

    tearDown(() async {
      await database.close();
      await emptySnapshot.delete(recursive: true);
    });

    test('hold what the daemon published, icons too, and name what was '
        'written', () async {
      final publisher = MacStatusPublisher(
        database: database,
        readReport: (kind) async => switch (kind) {
          MacStatusKind.projects => projectsReport,
          MacStatusKind.releaseTrain => trainReport,
          _ => SampleSyncedData.emptyFactory,
        },
      );
      addTearDown(publisher.stop);
      Future<void> publishAt(DateTime moment, MacStatusKind kind) =>
          withClock(Clock.fixed(moment), () => publisher.refresh(kind));
      final tables = PublishedStatusTables(database);
      final status = SyncedStatus(SampleSyncedTables(tables));

      await expectLater(status.projects(), throwsA(isA<Exception>()));

      await publishAt(noon, MacStatusKind.projects);
      await publishAt(noon, MacStatusKind.factory);
      expect(await tables.kindsWrittenSinceLastAsked(), {
        MacStatusKind.projects,
        MacStatusKind.factory,
      });
      expect((await status.projects()).single.iconPngBytes, [1, 2, 3]);
      expect((await status.factory()).releaseTrain.riders, isEmpty);

      trainReport = {
        'riders': [
          {
            'feedbackIds': ['covers01'],
            'queuedAt': noon.toIso8601String(),
            'isOnTrain': false,
          },
        ],
      };
      await publishAt(
        noon.add(const Duration(seconds: 5)),
        MacStatusKind.releaseTrain,
      );
      expect(await tables.kindsWrittenSinceLastAsked(), {
        MacStatusKind.releaseTrain,
      });
      expect(
        (await status.factory()).releaseTrain.riders,
        hasLength(1),
        reason: 'the newer of the two reports of the train',
      );
    });
  });
}
