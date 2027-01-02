import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:ethan_sync/ethan_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:powersync/sqlite_async.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:workbench/mac_status/mac_status_kind.dart';
import 'package:workbench/mac_status/mac_status_publisher.dart';
import 'package:workbench/server/mac_status_http_routes.dart';
import 'package:workbench/sync/powersync_schema.dart';
import 'package:workbench/version_skew/workbench_version.dart';

import 'support/wait_until.dart';

void main() {
  late Directory emptySnapshot;
  late SqliteDatabase database;
  late Map<MacStatusKind, Map<String, dynamic>> reports;
  late List<MacStatusKind> read;
  late Future<void> Function(MacStatusKind kind) beforeReading;
  late MacStatusPublisher publisher;

  setUp(() async {
    emptySnapshot = await Directory.systemTemp.createTemp('mac_status_test');
    database = await RealDataSnapshot(emptySnapshot).openWith(workbenchSchema);
    reports = {
      for (final kind in MacStatusKind.values) kind: {'says': kind.name},
      MacStatusKind.projects: {'projects': <dynamic>[]},
    };
    read = [];
    beforeReading = (_) async {};
    publisher = MacStatusPublisher(
      database: database,
      readReport: (kind) async {
        read.add(kind);
        await beforeReading(kind);
        return reports[kind]!;
      },
    );
  });

  tearDown(() async {
    publisher.stop();
    await database.close();
    await emptySnapshot.delete(recursive: true);
  });

  /// The moment [kind]'s row was last written, which every write moves on.
  var hour = 0;
  Future<bool> refreshLater(MacStatusKind kind) => withClock(
    Clock.fixed(DateTime.utc(2027, 1, 1).add(Duration(hours: ++hour))),
    () => publisher.refresh(kind),
  );

  Future<({Map<String, dynamic> report, int changedAt})?> published(
    MacStatusKind kind,
  ) async {
    final row = await database.getOptional(
      'SELECT report, changed_at FROM mac_status WHERE id = ?',
      [kind.name],
    );
    if (row == null) return null;
    return (
      report: jsonDecode(row['report'] as String) as Map<String, dynamic>,
      changedAt: row['changed_at'] as int,
    );
  }

  /// Whether [report] is written over the one published before it.
  Future<bool> isWritten(
    MacStatusKind kind,
    Map<String, dynamic> report,
  ) async {
    final int? before = (await published(kind))?.changedAt;
    reports[kind] = report;
    expect(await refreshLater(kind), isTrue);
    return (await published(kind))!.changedAt != before;
  }

  test('a report is written once until it changes', () async {
    const kind = MacStatusKind.plans;
    expect(await isWritten(kind, {'plans': <dynamic>[]}), isTrue);
    expect(await isWritten(kind, {'plans': <dynamic>[]}), isFalse);
    expect(
      await isWritten(kind, {
        'plans': [
          {'id': 'a'},
        ],
      }),
      isTrue,
    );
    expect((await published(kind))!.report, {
      'plans': [
        {'id': 'a'},
      ],
    });
  });

  test('each row states the version that wrote it, so an updated daemon '
      'writes it again', () async {
    addTearDown(() => WorkbenchVersion.running = null);
    const kind = MacStatusKind.plans;
    for (final version in ['1798800000', '1798800060']) {
      WorkbenchVersion.running = WorkbenchVersion.tryParse(version);
      expect(await isWritten(kind, {'plans': <dynamic>[]}), isTrue);
      expect(await isWritten(kind, {'plans': <dynamic>[]}), isFalse);
      expect(
        WorkbenchVersion.writerOf((await published(kind))!.report),
        WorkbenchVersion.running,
      );
    }
  });

  test('a restarted daemon does not write again what is published', () async {
    const kind = MacStatusKind.agents;
    await isWritten(kind, {'agents': <dynamic>[]});
    final int changedAt = (await published(kind))!.changedAt;
    final restarted = MacStatusPublisher(
      database: database,
      readReport: (kind) async => reports[kind]!,
    );
    await restarted.refresh(kind);
    expect((await published(kind))!.changedAt, changedAt);
  });

  test('load, time left and the order they give are no change', () async {
    Map<String, dynamic> factory({
      required double load,
      required List<String> owners,
      bool isPaused = false,
    }) => {
      'isPaused': isPaused,
      'load': load,
      'vitalsHistory': [
        {'load': load},
      ],
      'owners': [
        for (final owner in owners) {'id': owner, 'cpuPercent': load.round()},
      ],
      'releaseTrain': {
        'progress': {
          'left': {'low': load, 'high': load},
        },
      },
    };
    const kind = MacStatusKind.factory;
    await isWritten(kind, factory(load: 2, owners: ['a', 'b']));
    expect(
      await isWritten(kind, factory(load: 9, owners: ['b', 'a'])),
      isFalse,
    );
    expect(
      await isWritten(kind, factory(load: 9, owners: ['b', 'a', 'c'])),
      isTrue,
    );
    expect(
      await isWritten(
        kind,
        factory(load: 9, owners: ['b', 'a', 'c'], isPaused: true),
      ),
      isTrue,
    );
    final Map<String, dynamic> report = (await published(kind))!.report;
    expect(report['load'], 9);
    expect(report, isNot(contains('vitalsHistory')));
  });

  test('logs stay on the Mac, and a new line is no change', () async {
    Map<String, dynamic> queue(String log) => {
      'jobs': <dynamic>[],
      'active': [
        {'jobId': '1', 'status': 'running', 'log': log},
      ],
    };
    const kind = MacStatusKind.deployQueue;
    await isWritten(kind, queue('one line'));
    expect(await isWritten(kind, queue('one line\nanother')), isFalse);
    expect((await published(kind))!.report['active'], [
      {'jobId': '1', 'status': 'running'},
    ]);
  });

  test('a project that is gone leaves the list and the icons', () async {
    Map<String, dynamic> projects(Map<String, String?> icons) => {
      'projects': [
        for (final MapEntry(key: projectId, value: icon) in icons.entries)
          {'projectId': projectId, 'iconPngBase64': ?icon},
      ],
    };
    Future<Map<String, String>> publishedIcons() async => {
      for (final row in await database.getAll(
        'SELECT id, png_base64 FROM project_icons',
      ))
        row['id'] as String: row['png_base64'] as String,
    };
    const kind = MacStatusKind.projects;
    await isWritten(
      kind,
      projects({'books': 'B', 'viant/apps/viant_ios': 'V', 'infra': null}),
    );
    expect(await publishedIcons(), {'books': 'B', 'viant/apps/viant_ios': 'V'});
    expect((await published(kind))!.report['projects'], [
      {'projectId': 'books'},
      {'projectId': 'viant/apps/viant_ios'},
      {'projectId': 'infra'},
    ]);

    // A new icon alone is no change to the list.
    expect(
      await isWritten(
        kind,
        projects({'books': 'B2', 'viant/apps/viant_ios': 'V', 'infra': null}),
      ),
      isFalse,
    );
    expect(await publishedIcons(), {
      'books': 'B2',
      'viant/apps/viant_ios': 'V',
    });

    await isWritten(kind, projects({'books': 'B2'}));
    expect(await publishedIcons(), {'books': 'B2'});
    expect((await published(kind))!.report['projects'], [
      {'projectId': 'books'},
    ]);
  });

  test('a kind that fails keeps its row and the others go on', () async {
    await isWritten(MacStatusKind.agents, {'agents': <dynamic>[]});
    beforeReading = (kind) async {
      if (kind == MacStatusKind.agents) throw StateError('git failed');
    };
    publisher.start();
    await until(() async {
      for (final kind in MacStatusKind.values) {
        if (await published(kind) == null) return false;
      }
      return true;
    }, what: 'every kind has a row');
    expect((await published(MacStatusKind.agents))!.report, {
      'agents': <dynamic>[],
    });
    expect(await publisher.refresh(MacStatusKind.agents), isFalse);
  });

  test('a stopped publisher writes nothing it was still reading', () async {
    final reading = Completer<void>();
    beforeReading = (_) => reading.future;
    final Future<bool> refreshed = publisher.refresh(MacStatusKind.agents);
    publisher.stop();
    reading.complete();
    expect(await refreshed, isFalse);
    expect(await published(MacStatusKind.agents), isNull);
  });

  test('a change noted while its kind is read is read again after', () async {
    final firstReading = Completer<void>();
    beforeReading = (_) => firstReading.future;
    const kind = MacStatusKind.localRuns;
    final Future<bool> first = publisher.refresh(kind);
    publisher
      ..noteChange(kind)
      ..noteChange(kind);
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    expect(read, [kind]);
    firstReading.complete();
    await first;
    await pumpEventQueue();
    expect(read, [kind, kind]);
  });

  group('POST /status/refresh', () {
    Future<Response> post(Object? body, {bool isOpen = true}) {
      final router = Router();
      MacStatusHttpRoutes(publisher: () => isOpen ? publisher : null)
          .mount(router);
      return router.call(
        Request(
          'POST',
          Uri.parse('http://mac/status/refresh'),
          body: jsonEncode(body),
        ),
      );
    }

    test('requests that overlap share one reading', () async {
      final reading = Completer<void>();
      beforeReading = (_) => reading.future;
      final first = post({
        'kinds': ['agents'],
      });
      final second = post({
        'kinds': ['agents', 'plans'],
      });
      await pumpEventQueue();
      reading.complete();
      expect((await first).statusCode, 200);
      expect((await second).statusCode, 200);
      expect(read, [MacStatusKind.agents, MacStatusKind.plans]);
      expect(await published(MacStatusKind.agents), isNotNull);
    });

    test('names the kinds that could not be read', () async {
      beforeReading = (kind) async {
        if (kind == MacStatusKind.agents) throw StateError('git failed');
      };
      final Response response = await post({
        'kinds': ['agents', 'plans'],
      });
      expect(jsonDecode(await response.readAsString()), {
        'failed': ['agents'],
      });
    });

    test('refuses what it cannot do', () async {
      expect((await post({'kinds': <String>[]})).statusCode, 400);
      expect((await post(['agents'])).statusCode, 400);
      expect(
        (await post({
          'kinds': ['dashboard'],
        })).statusCode,
        400,
      );
      expect(
        (await post({
          'kinds': ['agents'],
        }, isOpen: false)).statusCode,
        503,
      );
      expect(read, isEmpty);
    });
  });
}
