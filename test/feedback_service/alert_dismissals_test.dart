import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/dashboard/dashboard_report.dart';
import 'package:workbench/feedback_service/server/alert_dismissals.dart';

void main() {
  late Directory folder;
  setUp(() async {
    folder = await Directory.systemTemp.createTemp('alert_dismissals');
  });
  tearDown(() => folder.delete(recursive: true));

  AlertDismissals dismissals() => AlertDismissals(folder: folder.path);

  DashboardAlert alert(String cause, {String occurrence = ''}) =>
      DashboardAlert(
        cause: cause,
        kind: AlertKind.failed,
        title: cause,
        detail: 'Timed out',
        grain: DashboardGrain.factory,
        occurrence: occurrence,
      );

  final dismissedAt = DateTime.utc(2026, 3, 1, 12);
  final DateTime later = dismissedAt.add(const Duration(minutes: 5));

  Future<Set<String>> drop(
    List<DashboardAlert> raised, {
    DateTime? readAt,
    List<String> unread = const [],
  }) => dismissals().dropEnded(
    raised: raised,
    readAt: readAt ?? later,
    unreadCauseStarts: unread,
  );

  Future<List<String>> kept() async => [
    for (final dismissal in await dismissals().all()) dismissal.alert.cause,
  ];

  test(
    'a dismissal lasts, across restarts, while its happening does',
    () async {
      await dismissals().dismiss(
        alert('deploy:books', occurrence: '1'),
        dismissedAt,
      );
      await dismissals().dismiss(alert('backup:books'), dismissedAt);

      expect(
        await drop([
          alert('deploy:books', occurrence: '1'),
          alert('backup:books'),
        ]),
        isEmpty,
      );
      expect(await kept(), ['deploy:books', 'backup:books']);

      expect(await drop([alert('deploy:books', occurrence: '2')]), {
        'deploy:books',
        'backup:books',
      });
      expect(await kept(), isEmpty);
    },
  );

  test('a report that cannot tell whether it ended drops nothing', () async {
    await dismissals().dismiss(alert('deploy:books'), dismissedAt);

    await drop([], unread: ['deploy:']);
    await drop([], readAt: dismissedAt.subtract(const Duration(minutes: 1)));
    expect(await kept(), ['deploy:books']);

    await dismissals().restore('deploy:books');
    expect(await kept(), isEmpty);
  });
}
