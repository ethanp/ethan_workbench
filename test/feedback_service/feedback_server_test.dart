import 'dart:convert';
import 'dart:io';

import 'package:workbench/dashboard/dashboard_report.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;
import 'package:workbench/feedback_service/server/question_board.dart';
import 'package:workbench/feedback_service/server/session_progress_record.dart';
import 'package:workbench/version_skew/workbench_version.dart';

import '../support/feedback_service_process.dart';

final _png = [
  ...base64Decode(FeedbackServiceProcess.png),
  ...'pixels'.codeUnits,
];
final _markedPng = [..._png, ...'marks'.codeUnits];
final _secondPng = [..._png, ...'second'.codeUnits];
const _designNames = ['A', 'B', 'C', 'D', 'E'];

int _idCount = 0;

/// A new UUID for each thing a test sends.
String _newId() =>
    '00000000-0000-4000-8000-${(++_idCount).toRadixString(16).padLeft(12, '0')}';

void main() {
  late FeedbackServiceProcess service;

  setUp(() async => service = await FeedbackServiceProcess.start());
  tearDown(() => service.stop());

  Future<int> status(String method, String path, [Object? body]) async =>
      (await service.call(method, path, body)).statusCode;

  Future<Map<String, dynamic>> answered(
    String method,
    String path, [
    Object? body,
  ]) async =>
      jsonDecode((await service.call(method, path, body)).body)
          as Map<String, dynamic>;

  Future<int> unauthorized(
    String method,
    String path,
    String authorization,
  ) async {
    final request = http.Request(method, Uri.parse('${service.url}$path'))
      ..headers['Authorization'] = authorization;
    final http.Client client = http.Client();
    addTearDown(client.close);
    return (await client.send(request)).statusCode;
  }

  Future<int> sendStatus(Map<String, Object?> fields, {String? id}) =>
      status('PUT', '/feedback/${id ?? _newId()}', {
        'app': 'workouts',
        'message': 'Rest timer covers the set list',
        'sentAt': '2026-12-24T18:00:00Z',
        'platform': 'ios',
        ...fields,
      });

  Future<List<int>> bytes(String path) async =>
      (await service.call('GET', path)).bodyBytes;

  Future<int> resolve(String id, Map<String, Object?> body) =>
      status('POST', '/feedback/$id/resolve', body);

  Future<List<dynamic>> conversationOf(String id) async =>
      (await service.item(id))['conversation'] as List? ?? const [];

  Future<List<String>> said(String id) async => [
    for (final message in await conversationOf(id))
      '${(message as Map)['from']}: ${message['text']}',
  ];

  Future<int> followUp(String id, String text, {String? messageId}) => status(
    'PUT',
    '/feedback/$id/follow-ups/${messageId ?? _newId()}',
    {'text': text, 'sentAt': DateTime.now().toUtc().toIso8601String()},
  );

  Future<int> unsend(String id, String messageId) =>
      status('DELETE', '/feedback/$id/follow-ups/$messageId');

  Future<void> readAll(String id) async {
    await service.call('POST', '/feedback/$id/read', {
      'messageIds': [
        for (final message in await conversationOf(id)) (message as Map)['id'],
      ],
    });
  }

  Future<List<dynamic>> openQuestions() async =>
      (await service.served('/questions'))['questions'] as List;

  Future<int> answerFirstQuestion(String answer) async {
    final Map<dynamic, dynamic> question = (await openQuestions()).first as Map;
    final Object? asked = (question['questions'] as List).first['question'];
    return status('POST', '/questions/${question['sessionId']}/answer', {
      'id': question['id'],
      'answers': {asked as String: answer},
    });
  }

  Map<String, Object?> designs() => {
    'kind': 'design',
    'question': 'Which design should be built?',
    'context': 'See it at once.',
    'options': [
      for (final name in _designNames) {'label': name},
    ],
    'pictures': [
      for (final name in _designNames)
        {'label': name, 'option': name, 'data': FeedbackServiceProcess.png},
    ],
  };

  Future<void> startIsolated(String id, String claudeSession) => service.call(
    'POST',
    '/feedback/$id/start',
    {'claudeSession': claudeSession, 'isIsolated': true},
  );

  test('every answer states the version, a refusal too', () async {
    addTearDown(() => WorkbenchVersion.running = null);
    WorkbenchVersion.running = WorkbenchVersion.tryParse('1798800000');
    for (final path in ['/feedback?status=all', '/nothing-here']) {
      expect(
        (await service.call('GET', path)).headers[WorkbenchVersion.headerName],
        '1798800000',
      );
    }
  });

  test('a step keeps the time it began while the reports about it go on', () {
    final SessionProgressRecord began = const SessionProgressRecord({})
        .after({'step': 'Running tests'}, '2026-01-01T10:00:00Z');
    final SessionProgressRecord ended = began.after({
      'step': 'Running tests',
    }, '2026-01-01T10:04:00Z');
    expect(ended.json['stepStartedAt'], '2026-01-01T10:00:00Z');
    expect(
      ended.after({
        'step': 'Editing a.dart',
      }, '2026-01-01T10:05:00Z').json['stepStartedAt'],
      '2026-01-01T10:05:00Z',
    );
  });

  test(
    'feedback reads back under the app that sent it, screenshot intact',
    () async {
      final String id = _newId();
      expect(
        await sendStatus({'screenshotPngBase64': base64Encode(_png)}, id: id),
        200,
      );

      final Map<String, dynamic> feedback = (await service.listed()).single;
      expect(feedback['app'], 'workouts');
      expect(feedback['message'], 'Rest timer covers the set list');
      expect(feedback['hasScreenshot'], true);
      expect(await bytes('/feedback/$id/screenshot'), _png);
    },
  );

  test('marked-up feedback keeps the clean picture, the marked one and the marks apart', () async {
    final String id = _newId();
    final Map<String, Object?> markup = {
      'imageWidth': 10,
      'imageHeight': 10,
      'marks': [
        {'number': 1, 'kind': 'point', 'x': 1, 'y': 2, 'note': 'here'},
      ],
    };
    expect(
      await sendStatus({
        'screenshotPngBase64': base64Encode(_png),
        'markedScreenshotPngBase64': base64Encode(_markedPng),
        'screenshotMarkup': markup,
      }, id: id),
      200,
    );

    final Map<String, dynamic> feedback = (await service.listed()).single;
    expect(feedback['screenshotMarkup'], markup);
    expect(feedback['hasMarkedScreenshot'], true);
    expect(await bytes('/feedback/$id/screenshot'), _png);
    expect(await bytes('/feedback/$id/marked-screenshot'), _markedPng);
    expect(
      await unauthorized('GET', '/feedback/$id/marked-screenshot', ''),
      401,
    );
    expect(await sendStatus({'screenshotMarkup': markup}), 400);
  });

  test('pictures attached to new feedback are kept and served, and can be all it says', () async {
    final String id = _newId();
    final List<Map<String, Object?>> pictures = [
      {
        'pngBase64': base64Encode(_png),
        'markedPngBase64': null,
        'markup': null,
      },
      {
        'pngBase64': base64Encode(_secondPng),
        'markedPngBase64': base64Encode(_markedPng),
        'markup': {'marks': <Object>[]},
      },
    ];
    expect(
      await sendStatus({'message': '', 'pictures': pictures}, id: id),
      200,
    );

    final Map<String, dynamic> feedback = (await service.listed()).single;
    expect(feedback['hasScreenshot'], false);
    final List<dynamic> kept = feedback['pictures'] as List;
    expect(kept.map((picture) => (picture as Map)['label']), [
      'Picture 1',
      'Picture 2',
    ]);
    expect(await bytes('/feedback/$id/pictures/${kept[0]['file']}'), _png);
    expect(
      await bytes('/feedback/$id/pictures/${kept[1]['file']}'),
      _secondPng,
    );
    expect(
      await bytes('/feedback/$id/pictures/${kept[1]['markedFile']}'),
      _markedPng,
    );
    expect(await sendStatus({'pictures': List.filled(7, pictures.first)}), 400);
    expect(
      await sendStatus({
        'pictures': [
          {'pngBase64': 'aGVsbG8='},
        ],
      }),
      400,
    );
  });

  test(
    'sending the same feedback again changes nothing, even once resolved',
    () async {
      final String id = _newId();
      await service.send(id);
      await resolve(id, {'resolution': 'Moved the timer'});

      expect(await sendStatus({'message': 'other'}, id: id), 200);

      expect(await service.listed(), isEmpty);
      final Map<String, dynamic> resolved = (await service.listed(
        '?status=resolved',
      )).single;
      expect(resolved['message'], 'Rest timer covers the set list');
      expect(resolved['resolution'], 'Moved the timer');
    },
  );

  test(
    'started feedback stays open until resolved, and cannot be started after',
    () async {
      final String id = _newId();
      await service.send(id);
      expect((await service.listed()).single['startedAt'], isNull);

      expect(await status('POST', '/feedback/$id/start'), 200);
      final Map<String, dynamic> started = (await service.listed()).single;
      expect(
        DateTime.now()
            .difference(DateTime.parse(started['startedAt'] as String))
            .inSeconds
            .abs(),
        lessThan(60),
      );

      await resolve(id, {'resolution': 'Moved the timer'});
      final Map<String, dynamic> resolved = (await service.listed(
        '?status=resolved',
      )).single;
      expect(resolved['startedAt'], started['startedAt']);
      expect(await status('POST', '/feedback/$id/start'), 409);
      expect(await status('POST', '/feedback/${_newId()}/start'), 404);
    },
  );

  test('progress keeps what it is not told again, refuses what it does not know, and never undoes a resolve', () async {
    final String id = _newId();
    await service.send(id);
    await service.call('POST', '/feedback/$id/start');
    Future<int> report(Map<String, Object?> body) =>
        status('POST', '/feedback/$id/progress', body);
    await report({
      'step': 'Editing a.dart',
      'note': 'Found it',
      'saidAt': '2026-12-24T18:00:00Z',
      'activity': 'changing',
    });
    await report({
      'step': 'Reading b.dart',
      'note': 'Found it',
      'activity': 'reading',
    });
    await report({'step': 'Reading c.dart', 'activity': 'reading'});
    final Map<dynamic, dynamic> progress =
        (await service.item(id))['progress'] as Map;
    expect(
      [progress['step'], progress['note']],
      ['Reading c.dart', 'Found it'],
    );
    expect(progress['diary'], [
      {'at': '2026-12-24T18:00:00Z', 'text': 'Found it'},
    ]);
    expect(
      (progress['spans'] as List).map((span) => (span as Map)['activity']),
      ['changing', 'reading'],
    );
    for (final wrong in <Map<String, Object?>>[
      {'step': 's', 'activity': 'napping'},
      {'step': 's', 'stage': 'fixing'},
      {'note': 'no step'},
    ]) {
      expect(await report(wrong), 400);
    }
    await Future.wait([
      resolve(id, {'resolution': 'done'}),
      report({'step': 'late'}),
    ]);
    expect((await service.item(id))['status'], 'resolved');
  });

  test(
    'a session has a bay stint on each side of a wait, shared by its items',
    () async {
      final String first = _newId();
      final String second = _newId();
      await service.send(first);
      await service.send(second);
      final String since = DateTime.now()
          .toUtc()
          .subtract(const Duration(seconds: 1))
          .toIso8601String();
      Future<List<Object?>> itemsAndEnds() async => [
        for (final stint
            in (await answered('GET', '/bay-stints?since=$since'))['stints']
                as List<dynamic>)
          if (stint['claudeSession'] == 'bay1')
            [stint['itemIds'], stint['endedAt'] != null],
      ];

      await service.call('POST', '/feedback/$first/start', {
        'claudeSession': 'bay1',
      });
      await service.call('POST', '/feedback/$second/start', {
        'claudeSession': 'bay1',
        'hasJoined': true,
        'joinReason': 'same screen',
      });
      // Not yet read, so none of the session's time is its own.
      expect(await itemsAndEnds(), [
        [
          [first],
          false,
        ],
      ]);
      await service.call('POST', '/feedback/$second/read', {
        'messageIds': <String>[],
      });
      expect(await itemsAndEnds(), [
        [
          [first, second],
          false,
        ],
      ]);

      for (final id in [first, second]) {
        await service.call('POST', '/feedback/$id/resolve', {
          'resolution': 'done',
        });
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await service.call('PUT', '/feedback/$first/follow-ups/${_newId()}', {
        'text': 'again',
        'sentAt': DateTime.now().toUtc().toIso8601String(),
      });
      await service.call('POST', '/feedback/$first/start', {
        'claudeSession': 'bay1',
      });
      expect(await itemsAndEnds(), [
        [
          [first, second],
          true,
        ],
        [
          [first],
          false,
        ],
      ]);
      expect(await status('GET', '/bay-stints?since=yesterday'), 400);
    },
  );

  test('the work record keeps each finished session, through a resolve and a reopening', () async {
    final String id = _newId();
    await service.send(id);
    Future<List<dynamic>> work() async =>
        (await service.served('/feedback/$id/work'))['sessions'] as List;
    Future<void> session(String step) async {
      await service.call('POST', '/feedback/$id/start');
      await service.call('POST', '/feedback/$id/plan', {
        'steps': [step],
        'done': 0,
      });
      await service.call('POST', '/feedback/$id/progress', {
        'step': step,
        'note': step,
        'activity': 'reading',
        'tokens': {'newInput': 10, 'reread': 20, 'written': 5},
      });
    }

    await session('First');
    // The session at work is on screen already, as `progress`.
    expect((await service.item(id))['pastSessionCount'], isNull);
    expect(await work(), isEmpty);
    await session('Second');
    expect((await service.item(id))['pastSessionCount'], 1);
    await resolve(id, {'resolution': 'done'});

    final Map<String, dynamic> resolved = await service.item(id);
    expect(resolved['progress'], isNull);
    expect(resolved['pastSessionCount'], 2);
    expect(
      [for (final each in resolved['sessionTokens'] as List) each['total']],
      [35, 35],
    );
    expect(
      [
        for (final past in await work())
          [
            past['progress']['plan'][0]['title'],
            past['progress']['diary'][0]['text'],
            (past['progress']['spans'] as List).length,
          ],
      ],
      [
        ['First', 'First', 1],
        ['Second', 'Second', 1],
      ],
    );

    await followUp(id, 'again');
    expect((await service.item(id))['pastSessionCount'], 2);
  });

  test('which session had the item outlasts its resolve', () async {
    final String id = _newId();
    await service.send(id);
    await service.call('POST', '/feedback/$id/start', {
      'claudeSession': 'aaaa1111',
    });
    await resolve(id, {'resolution': 'done'});
    expect((await service.item(id))['workedInSession'], 'aaaa1111');
  });

  test(
    'resolving ticks what is left of the plan, and dropping does not',
    () async {
      Future<List<Object?>> planAfterResolving(
        Map<String, Object?> body,
      ) async {
        final String id = _newId();
        await service.send(id);
        await service.call('POST', '/feedback/$id/start');
        Future<int> plan(Map<String, Object?> report) =>
            status('POST', '/feedback/$id/plan', report);
        expect(await plan({'done': 0}), 409);
        expect(
          await plan({
            'steps': ['Fix it', 'Resolve'],
            'done': 0,
          }),
          200,
        );
        expect(await plan({'done': 3}), 409);
        expect(await plan({'done': 1}), 200);
        await resolve(id, {'resolution': 'done', ...body});
        final Map<String, dynamic> work = await service.served(
          '/feedback/$id/work',
        );
        return [
          for (final step in work['sessions'][0]['progress']['plan'] as List)
            [step['title'], step['doneAt'] != null],
        ];
      }

      expect(await planAfterResolving({}), [
        ['Fix it', true],
        ['Resolve', true],
      ]);
      expect(await planAfterResolving({'isDropped': true}), [
        ['Fix it', true],
        ['Resolve', false],
      ]);
    },
  );

  test(
    'resolving ticks the plan of a session another took over from',
    () async {
      final String id = _newId();
      await service.send(id);
      Future<void> work(List<String> steps, int done) async {
        await service.call('POST', '/feedback/$id/start');
        await service.call('POST', '/feedback/$id/plan', {
          'steps': steps,
          'done': done,
        });
      }

      await work(['Fix it', 'Test it'], 1);
      await work(['Test it'], 0);
      await resolve(id, {'resolution': 'done'});

      final Map<String, dynamic> record = await service.served(
        '/feedback/$id/work',
      );
      expect(
        [
          for (final session in record['sessions'] as List)
            for (final step in session['progress']['plan'] as List)
              step['doneAt'] != null,
        ],
        [true, true, true],
      );
    },
  );

  test('a plan keeps when each step was done, and shows before anything else is reported', () async {
    final String id = _newId();
    await service.send(id);
    await service.call('POST', '/feedback/$id/start');
    Future<int> plan(List<String> steps, int done) =>
        status('POST', '/feedback/$id/plan', {'steps': steps, 'done': done});
    Future<List<dynamic>> shown() async =>
        (await service.item(id))['progress']['plan'] as List;

    await plan(['Find it', 'Fix it'], 1);
    final Object? firstDoneAt = (await shown()).first['doneAt'];
    expect(firstDoneAt, isNotNull);
    await plan(['Find it', 'Fix it', 'Ship it'], 2);
    final List<dynamic> later = await shown();
    expect(later.first['doneAt'], firstDoneAt);
    expect(later.map((step) => step['doneAt'] != null), [true, true, false]);
    expect(await plan([], 0), 400);
    expect(await plan(['Find it'], 2), 400);
  });

  test(
    'an edit counts as changing, and landing does not take the files back',
    () async {
      final String id = _newId();
      await service.send(id);
      await service.call('POST', '/feedback/$id/start');
      Future<Map<dynamic, dynamic>> report(Map<String, Object?> body) async {
        await service.call('POST', '/feedback/$id/progress', {
          'step': 's',
          ...body,
        });
        return (await service.item(id))['progress'] as Map;
      }

      await report({
        'files': <String>[],
        'fingerprint': 'none',
        'activity': 'running',
      });
      // A shell script's edit is a change, though the command read as running.
      Map<dynamic, dynamic> progress = await report({
        'files': ['Flutter/workbench/lib/a.dart'],
        'fingerprint': 'one',
      });
      expect((progress['spans'] as List).map((span) => span['activity']), [
        'changing',
      ]);
      // Landing empties the copy, which is not the changes being taken back.
      progress = await report({
        'files': <String>[],
        'fingerprint': 'none',
        'hasLanded': true,
      });
      expect(progress['files'], hasLength(1));
      expect(progress['landedAt'], isNotNull);
    },
  );

  test(
    'a resolve keeps the diff of what landed, which its counts are read from',
    () async {
      final String id = _newId();
      await service.send(id);
      expect(await status('GET', '/feedback/$id/changes'), 404);
      expect(
        await resolve(id, {
          'resolution': 'Done',
          'changes': {'repos': <Object>[]},
        }),
        400,
      );
      final Map<String, Object?> changes = {
        'commits': [
          {'repo': 'Flutter/app', 'base': 'a', 'head': 'b'},
        ],
        'commitCount': 2,
        'repos': [
          {
            'repo': 'Flutter/app',
            'diff': 'diff --git a/x b/x\n--- a/x\n+++ b/x\n@@ -1 +1,2 @@\n--- a comment\n+two\n+three',
          },
        ],
      };
      final Map<String, dynamic> resolved = await answered(
        'POST',
        '/feedback/$id/resolve',
        {'resolution': 'Done', 'changes': changes},
      );
      expect(resolved['changes'], {
        'commitCount': 2,
        'repoCount': 1,
        'added': 2,
        'removed': 1,
      });
      expect(await service.served('/feedback/$id/changes'), changes);
      expect(
        (await answered('POST', '/feedback/$id/resolve', {
          'resolution': 'Reworded',
        }))['changes'],
        resolved['changes'],
      );
    },
  );

  test(
    'the diff of unresolved work is served until a resolve says what landed',
    () async {
      final String id = _newId();
      await service.send(id);
      Future<Map<String, dynamic>> keep(Object? changesSoFar) => answered(
        'POST',
        '/feedback/$id/changes',
        {'changesSoFar': changesSoFar},
      );
      final Map<String, Object?> unlanded = {
        'commits': <Object>[],
        'commitCount': 0,
        'repos': [
          {
            'repo': 'Flutter/app',
            'diff': 'diff --git a/x b/x\n@@ -1 +1 @@\n-one\n+two',
          },
        ],
      };
      expect(
        await status('POST', '/feedback/$id/changes', {
          'changesSoFar': {'repos': <Object>[]},
        }),
        400,
      );
      expect((await keep(unlanded))['changes'], {
        'commitCount': 0,
        'repoCount': 1,
        'added': 1,
        'removed': 1,
      });
      expect(await service.served('/feedback/$id/changes'), unlanded);
      expect((await keep(null))['changes'], isNull);
      expect(await status('GET', '/feedback/$id/changes'), 404);

      await keep(unlanded);
      final Map<String, dynamic> dropped = await answered(
        'POST',
        '/feedback/$id/resolve',
        {'resolution': 'Dropped', 'isDropped': true},
      );
      expect(dropped['changes'], isNull);
      expect((await keep(unlanded))['changes'], isNull);
      expect(await status('GET', '/feedback/$id/changes'), 404);
    },
  );

  test(
    'a resolve says what was done, and keeps the pictures of the fix',
    () async {
      final String id = _newId();
      await service.send(id);
      for (final body in <Map<String, Object?>>[
        {},
        {'resolution': '  '},
        {'note': 'Moved the timer'},
      ]) {
        expect(await resolve(id, body), 400);
      }
      expect(await service.listed(), hasLength(1));

      Future<Map<String, dynamic>> resolved(Map<String, Object?> body) =>
          answered('POST', '/feedback/$id/resolve', body);
      final Map<String, dynamic> first = await resolved({
        'resolution': 'Moved the timer',
        'afterScreenshotPngBase64': base64Encode(_markedPng),
      });
      expect(first['hasAfterScreenshot'], true);
      expect(first['hasBeforeScreenshot'], isNull);
      expect(await bytes('/feedback/$id/after-screenshot'), _markedPng);
      expect(await status('GET', '/feedback/$id/before-screenshot'), 404);
      expect(
        await unauthorized('GET', '/feedback/$id/after-screenshot', ''),
        401,
      );

      final Map<String, dynamic> reworded = await resolved({
        'resolution': 'Moved the timer under the list',
      });
      expect(reworded['resolvedAt'], first['resolvedAt']);
      expect(reworded['hasAfterScreenshot'], true);

      for (final Object changeSummary in ['  ', 'x' * 91, 7]) {
        expect(
          await resolve(id, {
            'resolution': 'Moved it',
            'changeSummary': changeSummary,
          }),
          400,
        );
      }
      expect(
        (await resolved({
          'resolution': 'Moved it',
          'changeSummary': ' Moved the timer. ',
        }))['changeSummary'],
        'Moved the timer.',
      );
      expect(
        (await resolved({'resolution': 'Moved it again'}))['changeSummary'],
        isNull,
      );
    },
  );

  test('lists oldest first and filters by app', () async {
    await sendStatus({
      'message': 'second',
      'sentAt': '2026-12-24T19:00:00+01:00',
    });
    await sendStatus({'message': 'first', 'sentAt': '2026-12-24T17:00:00Z'});
    await sendStatus({'app': 'workbench', 'message': 'mine'});

    expect(
      (await service.listed('?app=workouts')).map((item) => item['message']),
      ['first', 'second'],
    );
    expect(await service.listed(), hasLength(3));
  });

  test(
    'a dismissed alert is listed until a report of the Mac shows it ended',
    () async {
      final Map<String, Object?> alert = const DashboardAlert(
        cause: 'capacity:Disk is short',
        kind: AlertKind.overLimit,
        title: 'New work is held',
        detail: 'Disk is short',
        grain: DashboardGrain.mac,
      ).toJson();
      Future<Map<String, dynamic>> send(
        String method,
        String route, [
        Map<String, Object?>? body,
      ]) async {
        final request = http.Request(method, Uri.parse('${service.url}$route'))
          ..headers['Authorization'] =
              'Bearer ${FeedbackServiceProcess.password}';
        if (body != null) request.body = jsonEncode(body);
        final http.Response response = await http.Response.fromStream(
          await request.send(),
        );
        expect(response.statusCode, 200, reason: response.body);
        return jsonDecode(response.body) as Map<String, dynamic>;
      }

      Future<int> dismissedAfterReportOf(List<Object?> alerts) async {
        await send('PUT', '/dashboard-snapshot', {
          'readAt': DateTime.now()
              .add(const Duration(minutes: 1))
              .toUtc()
              .toIso8601String(),
          'alerts': alerts,
        });
        return ((await send('GET', '/dashboard-dismissals'))['dismissals']
                as List)
            .length;
      }

      await send('PUT', '/dashboard-dismissals', {'dismiss': alert});
      expect(await dismissedAfterReportOf([alert]), 1);
      expect(await dismissedAfterReportOf([]), 0);
    },
  );

  test('nothing but health answers without the password', () async {
    final String id = _newId();
    await service.send(id);
    for (final authorization in [
      '',
      'Bearer ',
      'Bearer guess',
      FeedbackServiceProcess.password,
      'Bearer ${FeedbackServiceProcess.password}x',
    ]) {
      for (final (String method, String route) in [
        ('PUT', '/feedback/${_newId()}'),
        ('GET', '/feedback'),
        ('GET', '/feedback/$id'),
        ('GET', '/feedback/$id/screenshot'),
        ('POST', '/feedback/$id/start'),
        ('POST', '/feedback/$id/resolve'),
      ]) {
        expect(
          await unauthorized(method, route, authorization),
          401,
          reason: '$method $route',
        );
      }
    }
    expect((await service.listed()).single['startedAt'], isNull);
    expect(await unauthorized('GET', '/health', ''), 200);
  });

  test('refuses what is not feedback', () async {
    expect(await sendStatus({'app': ' '}), 400);
    expect(await sendStatus({'message': '  '}), 400);
    expect(await sendStatus({'sentAt': 'yesterday'}), 400);
    expect(await sendStatus({'screenshotPngBase64': 'aGVsbG8='}), 400);
    expect(await sendStatus({}, id: '..%2f..%2fetc'), 404);
    final Object tooLarge = await sendStatus({
      'screenshotPngBase64': 'A' * (101 * 1024 * 1024),
    }).then<Object>((code) => code, onError: (Object error) => error);
    expect(
      tooLarge,
      anyOf(413, isA<http.ClientException>(), isA<IOException>()),
    );
    expect(await status('GET', '/feedback/${_newId()}'), 404);
    expect(await service.listed(), isEmpty);
  });

  test(
    'reviews saved on rounds, before all were kept, still read and answer',
    () async {
      final String id = _newId();
      await service.send(id, {'designFirst': true});
      final Map<String, Object?> designReview = {
        'id': _newId(),
        'askedAt': '2026-12-24T18:00:00Z',
        'question': 'Which?',
        'context': 'Why',
        'options': [
          {'label': 'One'},
        ],
        'pictures': <Object>[],
        'answer': 'One',
        'answeredAt': '2026-12-24T19:00:00Z',
      };
      final Map<String, Object?> buildReview = {
        ...designReview,
        'id': _newId(),
        'question': 'Ship it?',
      }..removeWhere((key, value) => key == 'answer' || key == 'answeredAt');
      final File saved = File(
        path.join(service.root.path, id, 'feedback.json'),
      );
      await service.restart(
        whileStopped: () => saved.writeAsStringSync(
          jsonEncode({
            ...jsonDecode(saved.readAsStringSync()) as Map<String, dynamic>,
            'rounds': [
              {'sessions': <Object>[], 'designReview': designReview},
              {
                'sessions': <Object>[],
                'designReview': designReview,
                'buildReview': buildReview,
              },
            ],
          }),
        ),
      );

      final Map<String, dynamic> listed = (await service.listed()).single;
      expect(listed['designFirstStep'], 'review');
      expect((listed['reviews'] as List).map((review) => review['kind']), [
        'design',
        'build',
      ]);
      expect(
        await resolve(id, {'resolution': 'Shipped'}),
        409,
        reason: 'it was asked about before a pick approved its build',
      );
      expect(await openQuestions(), hasLength(1));
      expect(await answerFirstQuestion('Ship it'), 200);
      expect((await service.listed()).single['designFirstStep'], 'ship');
    },
  );

  test('feedback reads as shipping from a command that ships until code changes again', () async {
    final String id = _newId();
    await service.send(id);
    await startIsolated(id, 'abcd1234');
    Future<Object?> shippingAfter(String activity) async {
      await service.call('POST', '/feedback/$id/progress', {
        'step': 'Working',
        'activity': activity,
      });
      final Map<String, dynamic> item = (await service.listed()).single;
      expect(item['status'], 'working');
      return item['isShipping'];
    }

    expect(await shippingAfter('changing'), isNull);
    expect(await shippingAfter('running'), isNull);
    expect(await shippingAfter('shipping'), true);
    // Waiting for the release train and checking the deploys are part of it.
    expect(await shippingAfter('reading'), true);
    expect(await shippingAfter('running'), true);
    expect(await shippingAfter('changing'), isNull);
  });

  test('a question nobody is waiting on any more is not offered', () {
    DateTime time = DateTime.utc(2026);
    final board = QuestionBoard(now: () => time);
    board.keep('session', {'id': 'q', 'questions': <Object>[]});
    expect(board.open(), hasLength(1));
    time = time.add(const Duration(minutes: 1));
    expect(board.open(), isEmpty);
    expect(board.answer('session', 'q', {}), false);
  });

  test('a follow-up on resolved feedback reopens it for a new session, and keeps the earlier result', () async {
    final String id = _newId();
    await service.send(id);
    await service.call('POST', '/feedback/$id/start');
    await resolve(id, {
      'resolution': 'Moved it',
      'changeSummary': 'Moved it.',
      'afterScreenshotPngBase64': base64Encode(_png),
    });
    expect(await followUp(id, ''), 400);
    await followUp(id, 'Now it covers the title');

    final Map<String, dynamic> reopened = (await service.listed()).single;
    expect(reopened['id'], id);
    for (final field in [
      'startedAt',
      'resolvedAt',
      'resolution',
      'changeSummary',
      'hasAfterScreenshot',
    ]) {
      expect(reopened[field], isNull, reason: field);
    }
    expect(await said(id), [
      'claude: Moved it',
      'user: Now it covers the title',
    ]);
    final Object? after = (await conversationOf(id))
        .first['pictures'][0]['file'];
    expect(await status('GET', '/feedback/$id/pictures/$after'), 200);
    expect((await service.served('/next'))['feedback']['id'], id);

    // The next fix shows its own picture, and the earlier one stays in the
    // conversation.
    await service.call('POST', '/feedback/$id/start');
    await readAll(id);
    await resolve(id, {
      'resolution': 'Moved again',
      'afterScreenshotPngBase64': base64Encode(_secondPng),
    });
    expect(await bytes('/feedback/$id/after-screenshot'), _secondPng);
    expect(await bytes('/feedback/$id/pictures/$after'), _png);
  });

  test('a follow-up answers an open design review, and the picks stay in the conversation', () async {
    final String id = _newId();
    await service.send(id, {'designFirst': true});
    Future<int> review() => status('POST', '/feedback/$id/review', designs());
    expect(await review(), 200);
    await followUp(id, 'B, but with the bar of D');
    expect(await openQuestions(), isEmpty);
    expect((await service.listed()).single['designFirstStep'], 'build');
    expect(await review(), 409, reason: 'the follow-up is unread');
    await readAll(id);
    await review();
    await answerFirstQuestion('C');

    expect(
      [
        for (final message in await conversationOf(id))
          [message['text'], (message['pictures'] as List?)?.length],
      ],
      [
        ['See it at once.\n\nWhich design should be built?', 5],
        ['B, but with the bar of D', null],
        ['See it at once.\n\nWhich design should be built?', 1],
        ['C', null],
      ],
    );
  });

  test(
    'unsending the follow-up that answered a review asks it again',
    () async {
      final String id = _newId();
      await service.send(id, {'designFirst': true});
      expect(await status('POST', '/feedback/$id/review', designs()), 200);
      final String messageId = _newId();
      await followUp(id, 'B, but with the bar of D', messageId: messageId);
      expect(await unsend(id, messageId), 200);
      expect(await openQuestions(), hasLength(1));
      expect((await service.item(id))['status'], 'review');
      expect(await said(id), isEmpty);
    },
  );

  test(
    'the summary a session gives names the feedback after the session too',
    () async {
      final String id = _newId();
      await service.send(id);
      await service.call('POST', '/feedback/$id/start');
      Future<int> plan(Map<String, Object?> body) =>
          status('POST', '/feedback/$id/plan', {
            'steps': ['Fix it'],
            'done': 0,
            ...body,
          });
      expect(await plan({'summary': 'x' * 141}), 400);
      expect(await plan({'shortName': 'x' * 25}), 400);
      await plan({
        'summary': ' The rest timer covers the set list. ',
        'shortName': ' Rest timer ',
      });
      expect((await service.listed()).single['shortName'], 'Rest timer');
      await plan({});
      expect(
        (await service.listed()).single['summary'],
        'The rest timer covers the set list.',
      );

      await resolve(id, {'resolution': 'Moved the timer'});
      expect(
        (await service.listed('?status=resolved')).single['summary'],
        'The rest timer covers the set list.',
      );
    },
  );

  test('design-first feedback resolves without reviews only on words the user sent in a follow-up of this round', () async {
    final String id = _newId();
    await service.send(id, {'designFirst': true});
    await service.call('POST', '/feedback/$id/start');
    Future<int> resolveOn(String quote) =>
        resolve(id, {'resolution': 'Shipped', 'preApprovalQuote': quote});
    Future<void> followUpRead(String text) async {
      await followUp(id, text);
      await readAll(id);
    }

    await service.call('POST', '/feedback/$id/conversation', {
      'from': 'user',
      'text': 'ship it, no review',
    });
    expect(await resolveOn('ship it, no review'), 409);
    await followUpRead('just ship, do not ask me');
    expect(await resolveOn('approved'), 409);
    expect(await resolveOn(' '), 409);
    expect(await resolveOn('just ship'), 200);

    await followUpRead('the colors are wrong');
    await service.call('POST', '/feedback/$id/start');
    expect(await resolveOn('just ship'), 409);
  });

  group('design-first feedback', () {
    late String id;
    setUp(() async {
      id = _newId();
      await service.send(id, {'designFirst': true});
    });
    Future<int> ship([Map<String, Object?> also = const {}]) =>
        status('POST', '/feedback/$id/ship', {
          'apps': ['workouts'],
          'resolution': 'Built',
          ...also,
        });
    Future<void> pick(String answer) async {
      await service.call('POST', '/feedback/$id/review', designs());
      await answerFirstQuestion(answer);
    }

    Future<int> askAboutBuild() => status('POST', '/feedback/$id/review', {
      'kind': 'build',
      'question': 'No room for labels. Ship it without?',
      'options': [
        {'label': 'Ship it'},
      ],
      'pictures': <Object>[],
    });
    Future<Object?> step() async => (await service.item(id))['designFirstStep'];

    test('sent back over a conflict ships again with no question', () async {
      await pick('C');
      expect(await ship(), 200);
      final shipment = (await service.item(id))['shipment'] as Map;
      await service.call('POST', '/feedback/$id/send-back', {
        'shipmentId': shipment['id'],
        'reason': 'It conflicts with another change',
      });
      expect(await step(), 'build');
      expect(await ship(), 200);
      expect(await openQuestions(), isEmpty);
    });

    test('answered in words ships only on the words that settle it', () async {
      await pick('B, but with the bar of D');
      expect(await ship(), 409);
      expect(await ship({'preApprovalQuote': 'B as it is'}), 409);
      expect(await ship({'preApprovalQuote': 'B, but with the bar of D'}), 200);
    });

    test('drawn again waits for the new pick', () async {
      await pick('None of these');
      await service.call('POST', '/feedback/$id/review', designs());
      expect(await ship({'preApprovalQuote': 'None of these'}), 409);
      await answerFirstQuestion('A');
      expect(await ship(), 200);
    });

    test('whose build asked something waits for the answer, whatever was '
        'said before', () async {
      await followUp(id, 'just ship it');
      await readAll(id);
      await pick('C');
      expect(await askAboutBuild(), 200);
      expect(await ship(), 409);
      expect(await ship({'preApprovalQuote': 'just ship it'}), 409);
      expect(await step(), 'review');
      expect(await answerFirstQuestion('Put them in a list'), 200);
      expect(await ship(), 200);
    });

    test('reopened by a follow-up ships again on its pick', () async {
      await pick('C');
      await resolve(id, {'resolution': 'Built'});
      await followUp(id, 'Bigger title');
      await readAll(id);
      expect(await step(), 'build');
      expect(await ship(), 200);
    });
  });

  test('a question asked after resolving reopens the item until it is resolved again', () async {
    final String id = _newId();
    final String session = _newId();
    await service.send(id);
    await startIsolated(id, session);
    await resolve(id, {
      'resolution': 'Moved the timer',
      'afterScreenshotPngBase64': base64Encode(_png),
    });
    final Object? resolvedAt = (await service.listed('?status=all'))
        .single['resolvedAt'];

    // A permission prompt is about a command, so it reopens nothing.
    const question = 'Should I fix the other thing too?';
    Future<int> ask(String questionId, String header, String asked) =>
        status('PUT', '/questions/$session', {
          'id': questionId,
          'title': 'Feedback',
          'questions': [
            {'header': header, 'question': asked},
          ],
        });
    await ask('permission', 'Permission', 'Allow this in its session');
    expect((await service.listed('?status=all')).single['status'], 'resolved');

    await ask('question', 'Question', question);
    final Map<String, dynamic> reopened = (await service.listed()).single;
    expect(reopened['status'], 'working');
    expect(reopened['resolvedAt'], isNull);
    expect(
      [
        for (final message in reopened['conversation'] as List)
          [message['kind'], message['text']],
      ],
      [
        ['result', 'Moved the timer'],
      ],
    );

    await service.call('POST', '/questions/$session/answer', {
      'id': 'question',
      'answers': {question: 'Yes, fix it'},
    });
    expect((await service.listed()).single['status'], 'working');

    expect(
      await resolve(id, {
        'resolution': 'Moved the timer and fixed the other thing',
      }),
      200,
    );
    // The hook's last post of an answered question does not reopen it again.
    await ask('question', 'Question', question);
    final Map<String, dynamic> resolved = (await service.listed('?status=all'))
        .single;
    expect(resolved['status'], 'resolved');
    expect(resolved['resolvedAt'], resolvedAt);
    expect(resolved['resolution'], 'Moved the timer and fixed the other thing');
    expect(resolved['hasAfterScreenshot'], true);
  });

  test('a session with other feedback still open asks under that, and reopens nothing', () async {
    final String closed = _newId();
    final String open = _newId();
    final String session = _newId();
    for (final id in [closed, open]) {
      await service.send(id);
      await startIsolated(id, session);
    }
    await resolve(closed, {'resolution': 'Done'});

    await service.call('PUT', '/questions/$session', {
      'id': 'question',
      'questions': [
        {'question': 'Which color?'},
      ],
    });
    expect(
      {
        for (final item in await service.listed('?status=all'))
          item['id']: item['status'],
      },
      {closed: 'resolved', open: 'working'},
    );
  });

  test(
    'an unsent follow-up, not yet read, is gone, and stays gone when retried',
    () async {
      final String id = _newId();
      final String messageId = _newId();
      await service.send(id);
      await service.call('POST', '/feedback/$id/start', {
        'claudeSession': _newId(),
      });
      await followUp(id, 'Never mind this', messageId: messageId);
      expect(await unsend(id, messageId), 200);
      expect(await unsend(id, messageId), 200);
      expect(await followUp(id, 'Never mind this', messageId: messageId), 200);
      expect(await said(id), isEmpty);
      expect(await resolve(id, {'resolution': 'Done'}), 200);
    },
  );

  test('a follow-up a session has read cannot be unsent', () async {
    final String id = _newId();
    final String messageId = _newId();
    await service.send(id);
    await followUp(id, 'Also the footer', messageId: messageId);
    await service.call('POST', '/feedback/$id/read', {
      'messageIds': [messageId],
    });
    expect(await unsend(id, messageId), 409);
    expect(await said(id), ['user: Also the footer']);
  });

  test(
    'unsending the follow-up that reopened an item resolves it again',
    () async {
      final String id = _newId();
      final String first = _newId();
      final String second = _newId();
      await service.send(id);
      await service.call('POST', '/feedback/$id/start');
      await resolve(id, {'resolution': 'Moved it'});
      await followUp(id, 'Not quite', messageId: first);
      await followUp(id, 'Lower', messageId: second);
      await unsend(id, first);
      expect((await service.item(id))['status'], isNot('resolved'));
      expect(await said(id), ['claude: Moved it', 'user: Lower']);
      await unsend(id, second);
      expect((await service.item(id))['status'], 'resolved');
      expect(await said(id), isEmpty);
    },
  );

  test('an item worked as one with another takes no session, and resolves before it', () async {
    final String lead = _newId();
    final String joined = _newId();
    await service.send(lead);
    await service.send(joined);
    await startIsolated(lead, 'aaaa1111');
    await startIsolated(joined, 'bbbb2222');
    Future<int> post(String id, String action, Map<String, Object?> body) =>
        status('POST', '/feedback/$id/$action', body);

    expect(await post(joined, 'join', {'withId': joined}), 409);
    expect(
      await post(joined, 'join', {'withId': lead, 'reason': 'Merged into one'}),
      200,
    );
    final Map<String, dynamic> served = await service.item(joined);
    expect(served['status'], 'working');
    expect(served['joint']['withId'], lead);
    expect(served['joint']['isUnread'], true);
    expect(served['claudeSession'], isNull);
    expect(served['workedInSession'], 'aaaa1111');
    expect(served['canStop'], isNull);
    expect((await service.served('/next'))['feedback'], isNull);
    expect(await post(joined, 'start', {}), 409);
    expect(
      await post(joined, 'plan', {
        'steps': ['Fix it'],
        'done': 0,
      }),
      409,
    );
    // No third level: what joins one already joined is told where to go.
    expect(await post(lead, 'join', {'withId': joined}), 409);

    await post(lead, 'plan', {
      'steps': [
        'Read both',
        {'title': 'Fix the other', 'item': joined},
      ],
      'done': 0,
    });
    await post(lead, 'plan', {'done': 1});
    expect(
      ((await service.item(lead))['progress']['plan'] as List).map(
        (step) => step['item'],
      ),
      [null, joined],
    );

    expect(await post(lead, 'resolve', {'resolution': 'Done'}), 409);
    expect(await post(joined, 'resolve', {'resolution': 'Done with it'}), 200);
    expect(await post(lead, 'resolve', {'resolution': 'Done'}), 200);
  });

  test('an item split off, or left by dropped work, waits for a session of its own', () async {
    final String lead = _newId();
    final String joined = _newId();
    await service.send(lead);
    await service.send(joined);
    await startIsolated(lead, 'aaaa1111');
    Future<void> join() =>
        service.call('POST', '/feedback/$joined/join', {'withId': lead});

    await join();
    await service.call('POST', '/feedback/$joined/split', {'byUser': true});
    expect((await service.item(joined))['status'], 'waiting');
    expect((await service.item(joined))['joint'], isNull);
    // The session at work may hold its part already, so it is told.
    expect(
      (await said(lead)).last,
      matches(r'^user: I split .* leave its part out'),
    );

    await join();
    await readAll(lead);
    await resolve(lead, {'resolution': 'Not doing it', 'isDropped': true});
    expect((await service.item(joined))['status'], 'waiting');
  });

  test('what is joined ships before the one it is joined to, and the factory resolves both', () async {
    final String lead = _newId();
    final String joined = _newId();
    await service.send(lead);
    await service.send(joined);
    await startIsolated(lead, 'aaaa1111');
    await service.call('POST', '/feedback/$joined/join', {'withId': lead});
    Future<int> post(String id, String action, Map<String, Object?> body) =>
        status('POST', '/feedback/$id/$action', body);
    const shipment = {
      'apps': ['workbench'],
      'resolution': 'Done',
      'changeSummary': 'Done.',
    };

    expect(await post(lead, 'ship', shipment), 409);
    expect(await post(joined, 'ship', shipment), 200);
    expect(await post(lead, 'ship', shipment), 200);
    expect(await post(lead, 'resolve', {'resolution': 'Done'}), 200);
    expect((await service.item(joined))['status'], 'working');

    // Sent back with nobody left to do it along with, it gets a session of its
    // own.
    final Object? shipmentId = (await service.item(joined))['shipment']['id'];
    await post(joined, 'send-back', {
      'shipmentId': shipmentId,
      'reason': 'It did not install',
    });
    expect((await service.item(joined))['joint'], isNull);
    expect((await service.item(joined))['status'], 'waiting');
  });
}
