import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/backups/backup_problem_labels.dart';
import 'package:workbench/dashboard/dashboard_report.dart';
import 'package:workbench/feedback_service/server/apple_push.dart';
import 'package:workbench/feedback_service/server/home_server_backups.dart';
import 'package:workbench/feedback_service/server/phone_alerts.dart';

class const _SentPush(
  final String host,
  final Map<String, String> headers,
  final Map<String, dynamic> payload,
);

void main() {
  late Directory folder;
  late List<_SentPush> pushes;
  late ApnsResponse Function(String host) answer;

  /// As the service starts it: nothing but [folder] carries over.
  PhoneAlerts service() => PhoneAlerts(
    folder: folder.path,
    applePush: ApplePush(
      keyFolder: '${folder.path}/apns',
      now: DateTime.now,
      post:
          ({
            required host,
            required path,
            required headers,
            required body,
          }) async {
            pushes.add(
              _SentPush(
                host,
                headers,
                jsonDecode(utf8.decode(body)) as Map<String, dynamic>,
              ),
            );
            return answer(host);
          },
    ),
    log: (_) {},
  );

  DashboardAlert alert(String cause, {AlertKind kind = AlertKind.failed}) =>
      DashboardAlert(
        cause: cause,
        kind: kind,
        title: '$cause install',
        detail: 'Timed out',
        grain: DashboardGrain.factory,
      );

  Future<void> addKey() async {
    // A throwaway P-256 key, made for this run.
    final ProcessResult made = await Process.run('openssl', [
      'genpkey',
      '-algorithm',
      'EC',
      '-pkeyopt',
      'ec_paramgen_curve:P-256',
    ]);
    await Directory('${folder.path}/apns').create();
    await File('${folder.path}/apns/AuthKey_TESTKEY123.p8')
        .writeAsString(made.stdout as String);
  }

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('phone_alerts');
    pushes = [];
    answer = (_) => const ApnsResponse(200, '');
    await service().registerDevice('a' * 64);
  });
  tearDown(() => folder.delete(recursive: true));

  test('one cause is sent once, across restarts, until it clears', () async {
    await addKey();

    await service().deliver([alert('books')]);
    await service().deliver([alert('books')]);
    expect(pushes, hasLength(1));
    expect(pushes.single.payload['aps']['alert'], {
      'title': 'Failed: books install',
      'body': 'Timed out',
    });

    await service().deliver([]);
    expect(pushes.last.headers['apns-push-type'], 'background');
    expect(pushes.last.payload['withdraw'], [
      pushes.first.headers['apns-collapse-id'],
    ]);

    await service().deliver([alert('books')]);
    expect(pushes, hasLength(3));
  });

  test('a dismissed cause leaves its notification, and does not come back by '
      'being restored', () async {
    await addKey();
    final List<DashboardAlert> both = [alert('books'), alert('health')];
    await service().deliver(both);
    final String? id = pushes.single.headers['apns-collapse-id'];

    await service().deliver(both, dismissed: {'books'});
    expect(pushes, hasLength(2));
    expect(pushes.last.headers['apns-collapse-id'], id);
    expect(pushes.last.payload['aps'], {
      'alert': {'title': 'Failed: health install', 'body': 'Timed out'},
    });

    await service().deliver(both, dismissed: {'books', 'health'});
    expect(pushes, hasLength(3));
    expect(pushes.last.payload['withdraw'], [id]);

    await service().deliver(both, dismissed: {'books', 'health'});
    await service().deliver(both);
    expect(pushes, hasLength(3));

    // A new happening of it is sent.
    await service().forget({'books'});
    await service().deliver(both);
    expect(pushes, hasLength(4));
  });

  test(
    'several at once are one notification, withdrawn when all clear',
    () async {
      await addKey();

      await service().deliver([
        alert('books'),
        alert('item', kind: AlertKind.needsYou),
        alert('disk', kind: AlertKind.overLimit),
      ]);
      expect(pushes.single.payload['aps']['alert']['title'], '2 alerts');

      await service().deliver([alert('books')]);
      expect(pushes, hasLength(1));
    },
  );

  test('a switched off kind is not sent', () async {
    await addKey();
    await service().mute({AlertKind.needsYou});

    await service().deliver([alert('item', kind: AlertKind.needsYou)]);

    expect(pushes, isEmpty);
  });

  test(
    'a missing or refused key is said, and the alert goes once fixed',
    () async {
      expect(
        await service().deliver([alert('books')]),
        contains('no APNs key'),
      );

      await addKey();
      answer = (_) =>
          const ApnsResponse(403, '{"reason":"InvalidProviderToken"}');
      expect(
        await service().deliver([alert('books')]),
        contains('InvalidProviderToken'),
      );

      answer = (_) => const ApnsResponse(200, '');
      expect(await service().deliver([alert('books')]), isNull);
      expect(pushes, hasLength(2));
    },
  );

  test(
    'a token is tried on the other push service before it is dropped',
    () async {
      await addKey();
      answer = (host) => host.contains('sandbox')
          ? const ApnsResponse(400, '{"reason":"BadDeviceToken"}')
          : const ApnsResponse(200, '');

      await service().deliver([alert('books')]);
      await service().deliver([alert('books'), alert('health')]);

      expect(pushes.map((push) => push.host), [
        ApnsEnvironment.sandbox.host,
        ApnsEnvironment.production.host,
        ApnsEnvironment.production.host,
      ]);
    },
  );

  test(
    "the home server's failed backup has the cause the Mac gives it",
    () async {
      await File('${folder.path}/last_dump_status.json').writeAsString(
        jsonEncode({
          'finishedAt': '2027-01-01T09:30:00+00:00',
          'warnings': ['books: dump failed', 'globals: dump failed'],
        }),
      );

      final List<DashboardAlert> alerts = await HomeServerBackups(folder.path)
          .alerts(DateTime.utc(2027, 1, 1, 10));

      expect(alerts.map((alert) => alert.cause), [
        backupAlertCause('books', lastBackupFailed),
        backupAlertCause(null, homeServerWarning),
      ]);
    },
  );
}
