import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/feedback_service/random_id.dart';

import '../support/feedback_session.dart';
import '../support/win_design_sample.dart';

void main() {
  late FeedbackSession session;
  setUp(() async => session = await FeedbackSession.start());
  tearDown(() => session.stop());

  List<Map<String, Object>> fiveDesigns() => [
    for (final name in ['One', 'Two', 'Three', 'Four', 'Five'])
      {
        'name': name,
        'idea': 'Idea $name',
        'imagePath': session.file('designs/$name.png', pictureBytes(name)),
      },
  ];

  List<Map<String, Object>> screenshots() => [
    {
      'label': 'iPhone',
      'imagePath': session.file('built.png', pictureBytes('One')),
    },
  ];

  Future<void> answerTheReview(String text) async =>
      session.answer((await session.openQuestions()).first, text);

  Future<Map<String, dynamic>> firstListed([String query = '']) async =>
      (await session.service.listed(query)).first;

  Map<String, Object> resolution(String id, [String text = 'Shipped']) => {
    'id': id,
    'changeSummary': 'Done.',
    'resolution': text,
  };

  test('feedback filed over MCP arrives as an app sends it, and asks for its own session', () async {
    final filed = await session.tool('send_feedback', {
      'app': 'Workouts',
      'message': 'Show the rest timer',
      'picturePaths': [session.file('timer.png', pictureBytes())],
    });
    await session.tool('send_feedback', {
      'app': 'books',
      'message': 'Sort by author',
    });

    expect(filed.isError, isFalse);
    final [first, second] = await session.service.listed();
    expect(filed.text, startsWith('${first['id']}\nworkouts on MCP'));
    expect(
      [
        for (final item in [first, second])
          [item['app'], item['message'], item['ownSession'], item['status']],
      ],
      [
        ['workouts', 'Show the rest timer', true, 'waiting'],
        ['books', 'Sort by author', true, 'waiting'],
      ],
    );
    final picture = await session.service.call(
      'GET',
      '/feedback/${first['id']}/pictures/${first['pictures'][0]['file']}',
    );
    expect(picture.bodyBytes, pictureBytes());
    expect(
      (await session.tool('send_feedback', {
        'app': 'books',
        'message': ' ',
      })).isError,
      isTrue,
    );
  });

  test(
    'pictures too large to send in one reply are saved to files it names',
    () async {
      final names = ['One', 'Two', 'Three', 'Four'];
      // Typed bytes, filled and compared whole: as plain lists these 16 MB
      // were most of the test's time, and on a loaded Mac it ran out.
      const zeroCount = 4 * 1024 * 1024;
      final picturePaths = [
        for (final name in names)
          session.file(
            '$name.png',
            Uint8List(zeroCount + name.length)
              ..setAll(0, pictureBytes(''))
              ..setAll(zeroCount, name.codeUnits),
          ),
      ];
      await session.tool('send_feedback', {
        'app': 'books',
        'message': 'Too cramped',
        'picturePaths': picturePaths,
      });

      final reply = await session.tool('get_feedback', {
        'id': (await firstListed())['id'],
      });

      // The newest two fit under Claude Code's 16 MB limit for one message.
      expect(
        [for (final image in reply.images) names.firstWhere(image.endsWith)],
        ['Three', 'Four'],
      );
      final saved = [
        for (final match in RegExp(r'Read it: (.*)\)').allMatches(reply.text))
          match[1]!,
      ];
      expect(saved, hasLength(2));
      addTearDown(() => File(saved.first).parent.deleteSync(recursive: true));
      for (final (index, file) in saved.indexed) {
        expect(
          listEquals(
            File(file).readAsBytesSync(),
            File(picturePaths[index]).readAsBytesSync(),
          ),
          isTrue,
          reason: file,
        );
      }
    },
  );

  test('a build that departs from the picked design asks, waits, and ships on the answer', () async {
    final id = randomId();
    final other = randomId();
    await session.service.send(id, {'designFirst': true});
    await session.service.send(other, {'sentAt': '2026-12-24T19:00:00Z'});
    Future<Map<String, dynamic>> listedAs(String wanted) async =>
        (await session.service.listed()).firstWhere(
          (item) => item['id'] == wanted,
        );
    Future<Object?> step() async => (await listedAs(id))['designFirstStep'];
    final designs = fiveDesigns();

    expect(await session.startNext(), id);
    final Object? startedAt = (await firstListed())['startedAt'];
    expect(
      (await session.tool('get_feedback', {'id': id})).text,
      matches(RegExp(r'DESIGN FIRST[\s\S]*Change no app code')),
    );
    final build = {
      'id': id,
      'summary': 'Built',
      'question': 'No room for labels. Ship it with a list below?',
      'screenshots': screenshots(),
    };
    expect((await session.tool('review_build', build)).isError, isTrue);
    final tooFew = {'id': id, 'need': 'Why', 'designs': designs.sublist(1)};
    expect((await session.tool('review_designs', tooFew)).isError, isTrue);
    expect(await step(), 'design');
    final asked = {'id': id, 'need': 'Why', 'designs': designs};
    expect((await session.tool('review_designs', asked)).isError, isFalse);
    expect(await step(), 'pick');

    // The session's own last report must not hide that it waits for the user.
    await session.post('/feedback/$id/progress', {
      'step': 'Stopped',
      'hasStopped': true,
    });
    expect((await firstListed())['status'], 'review');
    expect(await session.post('/feedback/$id/start'), 409);

    final pick = (await session.openQuestions()).first;
    expect(pick['title'], 'Feedback ${id.substring(0, 8)}');
    expect(
      [for (final option in pick['questions'][0]['options']) option['label']],
      ['One', 'Two', 'Three', 'Four', 'Five'],
    );
    final fourth = await session.service.call(
      'GET',
      '/questions/${pick['sessionId']}/pictures/3',
    );
    expect(String.fromCharCodes(fourth.bodyBytes), endsWith('Four'));

    // Other feedback goes on while designs wait, and is not interrupted by the pick.
    expect(await session.startNext(), other);
    expect(await session.answer(pick, 'Four'), 200);
    expect(await session.answer(pick, 'One'), 409);
    expect(await session.openQuestions(), isEmpty);
    expect(await step(), 'build');
    expect(await session.startNext(), isNull);
    expect((await listedAs(id))['blockedOn'], {
      'id': other,
      'isAwaitingReview': false,
      'aheadCount': 0,
    });
    expect((await listedAs(other))['blockedOn'], isNull);
    expect(
      [for (final item in await session.service.listed()) item['status']],
      ['blocked', 'working'],
    );
    await session.post('/feedback/$other/resolve', {'resolution': 'done'});

    Future<Map<String, dynamic>> pickMessage() async =>
        (await session.conversationOf(id)).firstWhere(
          (message) => message['from'] == 'user' && message['text'] == 'Four',
        );
    expect(
      (await pickMessage())['isAwaitingPickUp'],
      isTrue,
      reason: 'the session that asked is over',
    );
    expect(await session.startNext(), id);
    final toBuild = await session.tool('get_feedback', {'id': id});
    expect((await pickMessage())['pickedUpAt'], isNotNull);
    expect(toBuild.text, contains('picked the design "Four": Idea Four'));
    expect(
      [for (final image in toBuild.images) image.endsWith('Four')],
      [true],
    );

    final older = randomId();
    await session.service.send(older, {'sentAt': '2026-12-24T17:00:00Z'});
    await session.tool('review_build', {...build, 'summary': 'Built it'});
    final review = (await session.openQuestions()).first;
    expect(review['questions'][0]['question'], build['question']);
    expect(
      [for (final picture in review['pictures']) picture['label']],
      ['The design you picked', 'iPhone'],
    );
    // Unanswered work is in the checkout, so nothing else may start, however long it waits.
    expect((await listedAs(older))['blockedOn'], {
      'id': id,
      'isAwaitingReview': true,
      'aheadCount': 0,
    });
    expect(await session.startNext(ahead: const Duration(hours: 9)), isNull);
    expect(
      (await session.tool('resolve_feedback', resolution(id))).isError,
      isTrue,
    );

    await session.answer(review, 'Make the title smaller');
    expect(await step(), 'build');
    expect(await session.startNext(), id);
    expect(
      (await session.tool('get_feedback', {'id': id})).text,
      contains('answered: Make the title smaller'),
    );
    // The answer approves what it asks for: no second question.
    expect(
      (await session.tool('resolve_feedback', resolution(id))).isError,
      isFalse,
    );
    expect(
      (await session.service.listed('?status=resolved'))
          .firstWhere((item) => item['id'] == id)['startedAt'],
      startedAt,
    );
  });

  test(
    'a picked design ships with no second question, and its screens are kept',
    () async {
      final id = randomId();
      await session.service.send(id, {'designFirst': true});
      Future<ToolReply> ship() => session.tool('ship_feedback', {
        ...resolution(id, 'Built as drawn, with the button lower.'),
        'apps': ['workouts'],
        'screenshots': screenshots(),
      });
      expect((await ship()).text, contains('not picked a design yet'));
      await session.tool('review_designs', {
        'id': id,
        'need': 'Why',
        'designs': fiveDesigns(),
      });
      expect((await ship()).text, contains('waits for the user'));
      await answerTheReview('Two');
      expect(
        (await session.tool('get_feedback', {'id': id})).text,
        contains('call ship_feedback without asking'),
      );

      final shipped = await ship();
      expect(shipped.isError, isFalse, reason: shipped.text);
      expect(await session.openQuestions(), isEmpty);
      final listed = await firstListed();
      expect(listed['designFirstStep'], 'ship');
      final screen = listed['shippedScreens'][0] as Map;
      expect(screen['label'], 'iPhone');
      final picture = await session.service.call(
        'GET',
        '/feedback/$id/pictures/${screen['file']}',
      );
      expect(picture.bodyBytes, pictureBytes('One'));
    },
  );

  test(
    'a written answer to the designs reaches the session with every design',
    () async {
      final id = randomId();
      await session.service.send(id, {'designFirst': true});
      final asked = {'id': id, 'need': 'Why', 'designs': fiveDesigns()};
      await session.tool('review_designs', asked);
      await answerTheReview('Two, with the list from Five');
      final toBuild = await session.tool('get_feedback', {'id': id});
      expect(toBuild.text, contains('wrote: Two, with the list from Five'));
      expect(toBuild.text, contains('2. Two: Idea Two'));
      expect(toBuild.images, hasLength(5));

      await session.tool('review_designs', asked);
      expect((await firstListed())['designFirstStep'], 'pick');
      final dropped = await session.tool('resolve_feedback', {
        ...resolution(id, 'Not wanted'),
        'isDropped': true,
      });
      expect(dropped.isError, isFalse);
      expect(await session.openQuestions(), isEmpty);
    },
  );

  test(
    'every review stays to be read, through redraws and reopening',
    () async {
      final id = randomId();
      await session.service.send(id, {'designFirst': true});
      final designs = fiveDesigns();
      Future<void> reviewDesigns(String need) => session.tool(
        'review_designs',
        {'id': id, 'need': need, 'designs': designs},
      );
      Future<void> reviewBuild(String summary) => session.tool('review_build', {
        'id': id,
        'summary': summary,
        'question': 'Ship it like this?',
        'screenshots': screenshots(),
      });

      await reviewDesigns('First why');
      await answerTheReview('None of these');
      await reviewDesigns('Second why');
      await answerTheReview('Two');
      await reviewBuild('Built it');
      await answerTheReview('Smaller title');
      await reviewBuild('Smaller');
      await answerTheReview('Ship it');
      await session.tool('resolve_feedback', resolution(id));

      Future<List<List<Object?>>> kept() async => [
        for (final review in (await firstListed('?status=all'))['reviews'])
          [review['kind'], review['context'], review['answer']],
      ];
      const all = [
        ['design', 'First why', 'None of these'],
        ['design', 'Second why', 'Two'],
        ['build', 'Built it', 'Smaller title'],
        ['build', 'Smaller', 'Ship it'],
      ];
      expect(await kept(), all);
      final first = (await firstListed('?status=all'))['reviews'][0];
      final picture = await session.service.call(
        'GET',
        '/feedback/$id/pictures/${first['pictures'][4]['file']}',
      );
      expect(picture.statusCode, 200);

      // Reopened, the pick still holds and nothing is listed twice.
      await session.followUp(id, 'Bigger again');
      expect((await firstListed())['designFirstStep'], 'build');
      expect(await kept(), all);
    },
  );

  test('a session blocks an item on two others and takes one back', () async {
    for (final message in ['Waits', 'First', 'Second']) {
      await session.tool('send_feedback', {'app': 'books', 'message': message});
    }
    final [waiting, first, second] = [
      for (final item in await session.service.listed()) item['id'] as String,
    ];
    Future<String> told() async =>
        (await session.tool('get_feedback', {'id': waiting})).text;
    for (final blocker in [first, second]) {
      await session.tool('block_feedback', {
        'id': waiting,
        'onId': blocker,
        'reason': 'Needs it',
      });
    }

    expect(
      await told(),
      contains('- $first (open): Needs it\n- $second (open): Needs it'),
    );
    await session.tool('unblock_feedback', {'id': waiting, 'onId': first});
    expect(await told(), contains('Blocked on $second until it is resolved'));
  });

  test('steps are filed in order, each waiting for the ones before', () async {
    await session.tool('send_feedback', {'app': 'books', 'message': 'One'});
    final first = (await firstListed())['id'] as String;
    Map<String, String> on(String id) => {'onId': id, 'reason': 'Comes first'};

    final second = await session.tool('send_feedback', {
      'app': 'books',
      'message': 'Two',
      'blockedOn': [on(first)],
    });
    final secondId = second.text.split('\n').first;
    final third = await session.tool('send_feedback', {
      'app': 'books',
      'message': 'Three',
      'blockedOn': [on(first), on(secondId)],
    });

    expect(
      second.text,
      contains('Blocked on $first until it is resolved: Comes first'),
    );
    expect(
      third.text,
      contains('- $first (open): Comes first\n- $secondId (open): Comes first'),
    );

    final refused = await session.tool('send_feedback', {
      'app': 'books',
      'message': 'Four',
      'blockedOn': [on('gone')],
    });
    expect(refused.isError, isTrue);
    expect(refused.text, contains('There is no item gone'));
    expect(await session.service.listed(), hasLength(3));
  });

  test('ordinary feedback asks for no review', () async {
    final id = randomId();
    await session.service.send(id);
    final reply = await session.tool('review_designs', {
      'id': id,
      'need': 'Why',
      'designs': fiveDesigns(),
    });
    expect(reply.isError, isTrue);
    expect((await firstListed())['designFirstStep'], isNull);
  });

  test('a session that hands over for review has finished its plan', () async {
    final id = randomId();
    await session.service.send(id, {'designFirst': true});
    await session.post('/feedback/$id/start');
    await session.post('/feedback/$id/plan', {
      'steps': ['Draw five designs', 'Send them to you'],
      'done': 1,
    });
    final reply = await session.tool('review_designs', {
      'id': id,
      'need': 'Why',
      'designs': fiveDesigns(),
    });
    expect(reply.isError, isFalse);
    // The next session has it, so the one that handed it over is a past one.
    await answerTheReview('Idea One');
    await session.post('/feedback/$id/start');

    final work = await session.service.served('/feedback/$id/work');
    expect(
      [
        for (final step in work['sessions'][0]['progress']['plan'])
          step['doneAt'] != null,
      ],
      [true, true],
    );
  });

  test('an item that has not started is edited, and says so', () async {
    final id = randomId();
    await session.service.send(id, {'message': 'Old words'});

    final edited = await session.tool('edit_feedback', {
      'id': id,
      'message': 'New words',
    });
    expect(edited.isError, isFalse);
    for (final reply in [
      edited,
      await session.tool('get_feedback', {'id': id}),
      await session.tool('list_feedback', {}),
    ]) {
      expect(reply.text, contains('New words'));
      expect(reply.text, isNot(contains('Old words')));
      expect(reply.text, matches(RegExp(r'\nEdited .* by an agent\n')));
    }
  });

  test('once a session has it, an edit is refused and a follow-up is added as an agent’s', () async {
    final id = randomId();
    await session.service.send(id, {'message': 'Old words'});
    await session.post('/feedback/$id/start');

    final refused = await session.tool('edit_feedback', {
      'id': id,
      'message': 'New words',
    });
    expect(refused.isError, isTrue);
    expect(refused.text, contains('Add a follow-up instead'));

    final added = await session.tool('follow_up_feedback', {
      'id': id,
      'text': 'Also the header',
    });
    expect(added.isError, isFalse);
    final read = await session.tool('get_feedback', {'id': id});
    expect(read.text, matches(RegExp(r'Another agent, .*: Also the header')));
    expect(read.text, isNot(contains('\nThe user, ')));
  });

  test("a campaign's list is read, reported and built from over MCP", () async {
    await session.service.call('PUT', '/campaigns/repos', {
      'repos': ['workouts'],
    });
    final campaign =
        ((await session.service.served('/campaigns'))['campaigns'] as List)
                .first
            as Map<String, dynamic>;
    await session.service.call('POST', '/campaigns/${campaign['id']}/run', {
      'dueAt': '2027-01-01T12:00:00Z',
      'heads': {'workouts': 'abc'},
    });
    final update = await firstListed();

    final asked = await session.tool('get_wins', {'id': update['id']});
    expect(asked.text, contains('The list is empty.'));
    final refused = await session.tool('report_wins', {
      'id': update['id'],
      'wins': [
        {
          'title': 'One RestTimer',
          'why': 'Four steps in order',
          'design': {...winDesignSample(), 'benefit': ''},
        },
      ],
    });
    expect(refused.isError, isTrue);
    expect(refused.text, contains('One RestTimer: benefit is needed'));
    final reported = await session.tool('report_wins', {
      'id': update['id'],
      'wins': [
        {
          'title': 'One RestTimer',
          'why': 'Four steps in order',
          'design': winDesignSample(),
        },
      ],
    });
    expect(reported.isError, isFalse, reason: reported.text);
    final resolved = await session.tool(
      'resolve_feedback',
      resolution(update['id'] as String, 'Found one.'),
    );
    expect(resolved.isError, isFalse, reason: resolved.text);

    final listed =
        ((await session.service.served('/campaigns'))['campaigns'] as List)
                .first
            as Map<String, dynamic>;
    final win = listed['lists'][0]['wins'][0] as Map<String, dynamic>;
    final String filedId = randomId();
    await session.service.call('POST', '/campaigns/${campaign['id']}/file', {
      'id': filedId,
      'repo': 'workouts',
      'winIds': [win['id']],
    });
    final filed = await session.tool('get_feedback', {'id': filedId});
    expect(filed.text, contains('get_design_docs'));
    final docs = await session.tool('get_design_docs', {'id': filedId});
    expect(docs.text, contains('restTimer.restAfter(set);'));
    expect(docs.text, contains('RestTimer owns Countdown'));
  });
}
