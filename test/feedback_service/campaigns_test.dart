import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/feedback_service/campaign.dart';

import '../support/feedback_service_process.dart';

const _campaign = '22222222-2222-4222-8222-222222222222';
const _mine = '11111111-1111-4111-8111-111111111111';

const _fix = {
  'kind': 'fix',
  'title': 'Link a failed deploy to its retry',
  'problem': 'Nothing says it was retried.',
  'task': 'find why a deploy failed',
  'effortNow': '9 actions',
  'effortAfter': '3 actions',
  'benefit': 'attention 2-5 min a week',
  'cost': 'low',
  'confidence': 'medium',
};

void main() {
  late FeedbackServiceProcess service;

  setUp(() async => service = await FeedbackServiceProcess.start());
  tearDown(() => service.stop());

  Future<Map<String, dynamic>> post(
    String path, [
    Object? body,
    String method = 'POST',
  ]) async {
    final response = await service.call(method, path, body);
    expect(response.statusCode, 200, reason: response.body);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Campaign> commission() async => Campaign.fromJson(
    await post('/campaigns/$_campaign', {
      'objective': 'Make a failed deploy easy to diagnose',
      'app': 'workbench',
    }, 'PUT'),
  );

  Future<void> clear([String? reason]) =>
      post('/campaigns/clearance', {'reason': reason}, 'PUT');

  Future<String?> nextId() async =>
      ((await service.served('/next'))['feedback'] as Map?)?['id'] as String?;

  Future<Campaign> campaign() async =>
      Campaign.fromJson(await service.served('/campaigns/$_campaign'));

  test('its investigation waits for room, and for my own feedback', () async {
    final Campaign commissioned = await commission();
    expect(await nextId(), isNull, reason: 'nothing has said there is room');

    await clear('Claude is 60% through its 5 hours.');
    expect(await nextId(), isNull);
    expect((await campaign()).holdReason, startsWith('Claude is 60%'));

    await clear();
    expect(await nextId(), commissioned.itemId);

    await service.send(_mine);
    expect(await nextId(), _mine);
    expect((await service.item(commissioned.itemId))['ownSession'], true);
  });

  test('it changes no code, and its result says what it found', () async {
    final String itemId = (await commission()).itemId;
    await post('/feedback/$itemId/start', {'claudeSession': 's-1'});

    final shipped = await service.call('POST', '/feedback/$itemId/ship', {
      'apps': ['workbench'],
      'resolution': 'Fixed it.',
      'changeSummary': 'Fixed it.',
    });
    expect(shipped.statusCode, 409);

    final unnamed = await service.call(
      'PUT',
      '/campaigns/$_campaign/opportunities',
      {
        'opportunities': [
          {..._fix}..remove('task'),
        ],
      },
    );
    expect(unnamed.statusCode, 400);

    await post('/campaigns/$_campaign/opportunities', {
      'opportunities': [
        _fix,
        {
          ..._fix,
          'kind': 'designQuestion',
          'title': 'Where to look first?',
          'serves': 'one verdict',
          'strains': 'the project list as home',
        },
      ],
    }, 'PUT');
    await post('/feedback/$itemId/resolve', {
      'resolution': 'Found two.',
      'changeSummary': 'Found two.',
    });

    final Campaign done = await campaign();
    expect(done.state, CampaignState.done);
    expect(done.opportunities.first.kind, OpportunityKind.designQuestion);
    expect(
      (await service.item(itemId))['changeSummary'],
      '2 opportunities: Make a failed deploy easy to diagnose',
    );
  });

  test('what I decide holds, and filing twice files once', () async {
    await commission();
    Future<Campaign> report() async => Campaign.fromJson(
      await post('/campaigns/$_campaign/opportunities', {
        'opportunities': [_fix],
      }, 'PUT'),
    );
    final String opportunityId = (await report()).opportunities.single.id;
    final String path = '/campaigns/$_campaign/opportunities/$opportunityId';

    await post('$path/file');
    await post('$path/file');
    final Opportunity filed = (await report()).opportunities.single;

    expect(filed.id, opportunityId);
    final items = await service.listed();
    expect(items, hasLength(2));
    final Map<String, dynamic> mine = items.singleWhere(
      (item) => item['id'] == filed.filedItemId,
    );
    expect(mine['message'], contains('Link a failed deploy'));
  });

  test('stopped, its item is dropped once no session is on it', () async {
    final String itemId = (await commission()).itemId;
    await post('/feedback/$itemId/start', {'claudeSession': 's-1'});

    await post('/campaigns/$_campaign/stop');
    expect((await service.item(itemId))['stopRequestedAt'], isNotNull);

    await post('/feedback/$itemId/stopped');
    expect((await service.item(itemId))['status'], 'resolved');
    expect((await campaign()).state, CampaignState.stopped);
  });

  test(
    'a session past the token cap is stopped and the campaign paused',
    () async {
      final String itemId = (await commission()).itemId;
      await post('/feedback/$itemId/start', {'claudeSession': 's-1'});

      await post('/feedback/$itemId/progress', {
        'step': 'Reading',
        'tokens': {
          'reread': CampaignStep.investigate.tokenCap,
          'newInput': 1,
          'written': 0,
        },
      });

      expect((await service.item(itemId))['stopRequestedAt'], isNotNull);
      expect((await campaign()).state, CampaignState.paused);
      expect((await campaign()).holdReason, contains('token cap'));
    },
  );

  group('an improving campaign', () {
    Map<String, Object> fix(int number) => {
      ..._fix,
      'title': 'Fix number $number',
    };

    /// Commissions, reports [opportunities] and resolves the investigation.
    Future<Campaign> investigated(
      List<Map<String, Object>> opportunities, {
      String id = _campaign,
    }) async {
      final Campaign commissioned = Campaign.fromJson(
        await post('/campaigns/$id', {
          'objective': 'Make a failed deploy easy to diagnose',
          'app': 'workbench',
          'level': 'improve',
        }, 'PUT'),
      );
      await post('/campaigns/$id/opportunities', {
        'opportunities': opportunities,
      }, 'PUT');
      await post('/feedback/${commissioned.itemId}/resolve', {
        'resolution': 'Found some.',
        'changeSummary': 'Found some.',
      });
      return Campaign.fromJson(await service.served('/campaigns/$id'));
    }

    Future<void> resolve(String itemId) => post('/feedback/$itemId/resolve', {
      'resolution': 'Done.',
      'changeSummary': 'Done.',
    });

    Future<Map<String, dynamic>> evaluationOf(Opportunity opportunity) async =>
        (await service.listed()).singleWhere(
          (item) =>
              item['campaignStep'] == 'evaluate' &&
              (item['message'] as String).contains(opportunity.title),
        );

    test('files three at a time, each with an evaluation that waits', () async {
      final Campaign started = await investigated([
        for (var number = 1; number <= 4; number++) fix(number),
      ]);

      expect(started.state, CampaignState.running);
      expect(
        [for (final each in started.opportunities) each.progress],
        [
          OpportunityProgress.building,
          OpportunityProgress.building,
          OpportunityProgress.building,
          null,
        ],
      );
      final Opportunity first = started.opportunities.first;
      expect((await evaluationOf(first))['status'], 'blocked');

      await resolve(first.filedItemId!);
      final Campaign after = await campaign();
      expect((await evaluationOf(first))['status'], 'waiting');
      expect(
        after.opportunities.first.progress,
        OpportunityProgress.evaluating,
      );
      expect(after.opportunities.last.progress, OpportunityProgress.building);

      await post('/campaigns/$_campaign/opportunities/${first.id}/outcome', {
        'worked': false,
        'why': 'The wide table got cramped.',
      });
      await resolve((await evaluationOf(first))['id'] as String);
      expect((await campaign()).didNotWorkCount, 1);
    });

    test('never files again what was dismissed or did not work', () async {
      final Campaign started = await investigated([fix(1)]);
      final Opportunity opportunity = started.opportunities.single;
      await post(
        '/campaigns/$_campaign/opportunities/${opportunity.id}/dismiss',
        {'reason': 'I like it as it is.'},
      );

      final Campaign dismissed = await campaign();
      expect(dismissed.state, CampaignState.done);
      expect(
        dismissed.opportunities.single.dismissedReason,
        'I like it as it is.',
      );

      final Campaign later = await investigated([
        fix(1),
      ], id: '33333333-3333-4333-8333-333333333333');
      expect(later.opportunities.single.filedItemId, isNull);
    });

    group('one to ask about', () {
      const session = '44444444-4444-4444-8444-444444444444';
      const question = 'It migrates.\n\nShould it ship?';
      late String itemId;

      setUp(() async {
        final Campaign started = await investigated([
          {...fix(1), 'approval': 'question', 'approvalReason': 'It migrates.'},
        ]);
        itemId = started.opportunities.single.filedItemId!;
        await post('/feedback/$itemId/start', {'claudeSession': session});
      });

      Future<int> ship() async =>
          (await service.call('POST', '/feedback/$itemId/ship', {
            'apps': ['workbench'],
            'resolution': 'Did it.',
            'changeSummary': 'Did it.',
          })).statusCode;

      /// As the session's progress hook reports an answered dialog.
      Future<void> reportAnswer(String asked, String answer) => post(
        '/feedback/$itemId/conversation',
        {'from': 'user', 'question': asked, 'text': answer},
      );

      Future<void> answerInWorkbench(
        String header,
        String asked,
        String answer,
      ) async {
        await post('/questions/$session', {
          'id': header,
          'title': 'Feedback ${itemId.substring(0, 8)}',
          'questions': [
            {'header': header, 'question': asked},
          ],
        }, 'PUT');
        await post('/questions/$session/answer', {
          'id': header,
          'answers': {asked: answer},
        });
      }

      Future<List<dynamic>> conversation() async =>
          (await service.item(itemId))['conversation'] as List? ?? const [];

      test('ships only once I have answered', () async {
        expect(await ship(), 409);

        await reportAnswer(question, 'Ship it');

        expect((await service.item(itemId))['hasAnsweredQuestion'], isTrue);
        expect(await ship(), 200);
      });

      test('ships on an answer told by Workbench and its session', () async {
        await answerInWorkbench('Question', question, 'Ship it');
        await reportAnswer(question, 'Ship it');

        expect(await conversation(), hasLength(2));
        expect(await ship(), 200);
      });

      test('does not ship on words I typed or a prompt I answered', () async {
        await post('/feedback/$itemId/conversation', {
          'from': 'user',
          'text': 'Ship it',
        });
        for (final header in ['Permission', 'Plan']) {
          await answerInWorkbench(header, 'Turn it down\n\nrm build', 'Yes');
        }
        expect(await conversation(), hasLength(5));
        expect(await ship(), 409);

        // The same answer, to a question this time.
        await reportAnswer('rm build', 'Yes');
        expect(await ship(), 200);
      });
    });

    test('none may be about my private apps, at any level', () async {
      for (final app in ['viant', 'Tagger', 'viant/apps/viant_ios']) {
        for (final level in CampaignLevel.values) {
          for (final isIdleCycle in [false, true]) {
            final response = await service.call(
              'PUT',
              '/campaigns/$_campaign',
              {
                'objective': 'Make it faster',
                'app': app,
                'level': level.name,
                'isIdleCycle': isIdleCycle,
              },
            );
            expect(response.statusCode, 400);
            expect(response.body, contains('never improve themselves'));
          }
        }
      }
      expect(await service.listed(), isEmpty);
    });

    test('only Workbench and the factory can be changed', () async {
      final response = await service.call('PUT', '/campaigns/$_campaign', {
        'objective': 'Make spending clearer',
        'app': 'finances',
        'level': 'improve',
      });
      expect(response.statusCode, 400);
    });
  });

  group('an idle cycle', () {
    Future<Campaign> commissionCycle() async => Campaign.fromJson(
      await post('/campaigns/$_campaign', {
        'objective': 'Idle cycle: test time a day in books',
        'brief': 'Figure: test time a day is 30 min.',
        'app': 'books',
        'level': 'improve',
        'isIdleCycle': true,
      }, 'PUT'),
    );

    Future<void> resolve(String itemId) => post('/feedback/$itemId/resolve', {
      'resolution': 'Done.',
      'changeSummary': 'Done.',
    });

    /// Reports [opportunities] and resolves the investigation.
    Future<Campaign> investigated(
      List<Map<String, Object>> opportunities,
    ) async {
      final Campaign commissioned = await commissionCycle();
      await post('/campaigns/$_campaign/opportunities', {
        'opportunities': opportunities,
      }, 'PUT');
      await resolve(commissioned.itemId);
      return campaign();
    }

    test('makes one change, in any app, and leaves design to me', () async {
      final Campaign started = await investigated([
        {
          ..._fix,
          'kind': 'designQuestion',
          'title': 'Is the shelf still home?',
          'serves': 'one look',
          'strains': 'the guide',
        },
        {..._fix, 'title': 'Merge two tests'},
        {..._fix, 'title': 'Merge two more'},
      ]);

      expect(
        [for (final each in started.opportunities) each.progress],
        [null, OpportunityProgress.building, null],
      );
      expect(
        (await service.listed()).where(
          (item) => item['campaignStep'] == 'evaluate',
        ),
        isEmpty,
      );
      final String changeId = started.opportunities[1].filedItemId!;
      final shipped = await service.call('POST', '/feedback/$changeId/ship', {
        'apps': ['books'],
        'resolution': 'Did it.',
        'changeSummary': 'Did it.',
      });
      expect(shipped.statusCode, 409, reason: 'I have not been asked');

      // I said no, so it resolves with nothing shipped.
      await resolve(changeId);
      final Campaign over = await campaign();
      expect(over.state, CampaignState.done);
      expect(over.opportunities[1].progress, OpportunityProgress.dropped);
      expect(over.opportunities[2].filedItemId, isNull);
    });

    test('files nothing that an open item already says', () async {
      await service.call('PUT', '/feedback/$_mine', {
        'app': 'books',
        'message': 'Merge two tests',
        'sentAt': '2026-12-24T17:00:00Z',
        'platform': 'iOS',
      });
      final Campaign started = await investigated([
        {..._fix, 'title': 'Merge two tests'},
      ]);
      expect(started.state, CampaignState.done);
      expect(started.opportunities.single.filedItemId, isNull);
    });

    test('held for the Mac, its session stops and later goes on, after my own '
        'feedback', () async {
      final String itemId = (await commissionCycle()).itemId;
      await clear();
      await post('/feedback/$itemId/start', {'claudeSession': 's-1'});
      await post('/campaigns/$_campaign/hold', {'reason': 'Memory is short.'});
      expect((await service.item(itemId))['stopRequestedAt'], isNotNull);
      await post('/feedback/$itemId/stopped');

      final Campaign held = await campaign();
      expect((held.standing, held.holdReason), ('held', 'Memory is short.'));
      expect((await service.item(itemId))['status'], 'waiting');
      expect(await nextId(), isNull);

      await post('/campaigns/$_campaign/resume');
      await service.send(_mine);
      expect(await nextId(), _mine);
      await resolve(_mine);
      expect(await nextId(), itemId);
      expect((await service.item(itemId))['bumpedSession'], 's-1');
    });
  });

  group('a campaign of rounds', () {
    Map<String, Object> fix(String title) => {..._fix, 'title': title};

    Future<String> commissionRounds() async => Campaign.fromJson(
      await post('/campaigns/$_campaign', {
        'objective': 'Make a failed deploy easy to diagnose',
        'app': 'workbench',
        'level': 'campaign',
      }, 'PUT'),
    ).itemId;

    Future<void> resolve(String itemId) => post('/feedback/$itemId/resolve', {
      'resolution': 'Done.',
      'changeSummary': 'Done.',
    });

    Future<Campaign> report(
      List<Map<String, Object>> opportunities, {
      String? objectiveMet,
    }) async {
      await post('/campaigns/$_campaign/opportunities', {
        'opportunities': opportunities,
        'objectiveMet': ?objectiveMet,
      }, 'PUT');
      final String itemId = (await campaign()).itemId;
      // As a session does before it may resolve.
      await post('/feedback/$itemId/read', {
        'messageIds': [
          for (final message
              in (await service.item(itemId))['conversation'] as List? ??
                  const [])
            if (message['kind'] == 'followUp') message['id'],
        ],
      });
      await resolve(itemId);
      return campaign();
    }

    Map<String, Object> run(int actions, {required int minute}) => {
      'journey': 'failed_deploy',
      'size': 'phone',
      'at': DateTime.utc(2027, 1, 1, 12, minute).toIso8601String(),
      'actions': actions,
      'screens': 2,
      'estimatedPersonSeconds': 20,
      'right': true,
      'answer': 'left out of the record',
    };

    /// Ships the change called [title] and evaluates it.
    Future<void> shipAndEvaluate(
      String title, {
      bool worked = true,
      Map<String, Object> also = const {},
    }) async {
      final Opportunity opportunity = (await campaign()).opportunities
          .singleWhere((each) => each.title == title);
      await resolve(opportunity.filedItemId!);
      await post(
        '/campaigns/$_campaign/opportunities/${opportunity.id}/outcome',
        {'worked': worked, 'why': 'Seen on the phone.', ...also},
      );
      await resolve(
        (await service.listed()).singleWhere(
              (item) =>
                  item['campaignStep'] == 'evaluate' &&
                  (item['message'] as String).contains('evaluate: $title\n'),
            )['id']
            as String,
      );
    }

    List<String> accountOf(Campaign campaign) => [
      for (final line in campaign.account) '${line.kind.said}: ${line.text}',
    ];

    test('builds the best three, then looks again', () async {
      await commissionRounds();
      await report([for (final name in 'abcd'.split('')) fix(name)]);
      for (final title in ['a', 'b']) {
        await shipAndEvaluate(title);
      }
      expect((await campaign()).rounds, 1);
      await shipAndEvaluate('c');

      final Campaign second = await campaign();
      expect(second.rounds, 2);
      expect(second.state, CampaignState.running);
      expect(second.opportunities.last.filedItemId, isNull);
      expect((await service.item(second.itemId))['status'], 'waiting');
    });

    test('ends as met, with figures that are the runs\' own', () async {
      await commissionRounds();
      await report([
        {
          ...fix('a'),
          'runs': [run(9, minute: 0)],
        },
      ]);
      await shipAndEvaluate(
        'a',
        also: {
          'runs': [run(3, minute: 30)],
          'objectiveMet': 'failed_deploy takes 3 actions.',
        },
      );

      final Campaign met = await campaign();
      expect(met.ending, CampaignEnding.met);
      expect(met.state, CampaignState.done);
      expect(
        accountOf(met),
        containsAll([
          'Met: failed_deploy takes 3 actions.',
          'Measured: failed deploy, phone: 9 actions → 3, right both times',
        ]),
      );
      expect(
        (await service.item(met.itemId))['changeSummary'],
        startsWith('Campaign over, met:'),
      );
    });

    test('ends when nothing is worth its cost', () async {
      await commissionRounds();
      final Campaign over = await report([
        {'kind': 'notWorthDoing', 'title': 'a', 'problem': 'Saves seconds.'},
      ]);
      expect(over.ending, CampaignEnding.notWorthMore);
      expect(accountOf(over), ['Left out: 1 not worth its cost']);
    });

    test('ends after two rounds that improved nothing', () async {
      await commissionRounds();
      await report([fix('a')]);
      await shipAndEvaluate('a', worked: false);
      expect((await campaign()).rounds, 2);
      await report([fix('b')]);
      await shipAndEvaluate('b', worked: false);
      expect((await campaign()).ending, CampaignEnding.notWorking);
    });

    test('ends after its rounds, until I allow one more', () async {
      await commissionRounds();
      for (final title in ['a', 'b', 'c']) {
        await report([fix(title)]);
        await shipAndEvaluate(title);
      }
      expect((await campaign()).ending, CampaignEnding.limitReached);

      await post('/campaigns/$_campaign/limits', {'rounds': 4, 'hours': 8});
      final Campaign raised = await campaign();
      expect(raised.ending, isNull);
      expect(raised.rounds, 4);
    });

    test('a design waiting for me stops nothing else', () async {
      await commissionRounds();
      await report([
        {
          ...fix('design'),
          'kind': 'designQuestion',
          'serves': 'one verdict',
          'strains': 'the project list as home',
        },
        fix('a'),
      ]);
      final String design = (await campaign()).opportunities.first.filedItemId!;
      await post('/feedback/$design/start', {'claudeSession': 's-1'});
      final review = await service.call('POST', '/feedback/$design/review', {
        'kind': 'design',
        'question': 'Which one?',
        'options': [
          for (var number = 1; number <= 5; number++) {'label': '$number'},
        ],
        'pictures': [
          for (var number = 1; number <= 5; number++)
            {
              'label': '$number',
              'option': '$number',
              'data': FeedbackServiceProcess.png,
            },
        ],
      });
      expect(review.statusCode, 200, reason: review.body);

      await shipAndEvaluate('a');
      expect((await campaign()).rounds, 2);
      final Campaign over = await report([]);
      expect(over.ending, CampaignEnding.notWorthMore);
      expect(over.state, CampaignState.done);
      expect(accountOf(over), contains('Waits for you: design'));
    });

    test('what I say midway is heard by the next round', () async {
      await commissionRounds();
      await report([fix('a')]);
      final Map<String, Object> note = {
        'id': _mine,
        'text': 'Look at the phone first.',
      };
      await post('/campaigns/$_campaign/note', note);
      await post('/campaigns/$_campaign/note', note);
      expect((await campaign()).rounds, 1);
      expect((await campaign()).notes, ['Look at the phone first.']);

      await shipAndEvaluate('a', also: {'objectiveMet': 'It is met.'});
      expect((await campaign()).ending, isNull);
      expect((await campaign()).rounds, 2);
    });

    test('a step whose session dies is taken up again, filed once', () async {
      final String itemId = await commissionRounds();
      await post('/feedback/$itemId/start', {'claudeSession': 's-1'});
      await post('/feedback/$itemId/progress', {
        'step': 'Its session ended without finishing',
        'hasStopped': true,
      });
      service.setClockAhead(const Duration(minutes: 5));
      expect((await service.item(itemId))['status'], 'waiting');

      await report([fix('a')]);
      await report([fix('a')]);
      expect(await service.listed(), hasLength(2));
    });

    test('a step cannot end without saying what it found', () async {
      final String itemId = await commissionRounds();
      final refused = await service.call('POST', '/feedback/$itemId/resolve', {
        'resolution': 'Done.',
        'changeSummary': 'Done.',
      });
      expect(refused.statusCode, 409);
      expect(refused.body, contains('report_opportunities'));
    });

    test('only what came since I opened it is new', () async {
      await commissionRounds();
      await report([fix('a')]);
      await post('/campaigns/$_campaign/seen');
      await shipAndEvaluate('a');
      final Campaign changed = await campaign();
      expect(changed.account, isNotEmpty);
      expect(changed.account.every((line) => line.isNew), isTrue);
      await post('/campaigns/$_campaign/seen');
      expect((await campaign()).account.any((line) => line.isNew), isFalse);
    });
  });
}
