import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:path/path.dart' as path;

import '../campaign.dart';
import '../random_id.dart';
import '../win_design.dart';
import 'feedback_refusal.dart';
import 'feedback_standing.dart';
import 'feedback_store.dart';
import 'stored_feedback.dart';
import 'stored_json.dart';

/// The campaigns and the lists of wins they keep, beside the feedback they
/// file. The Mac says when one is due and what each repo is at, as only it can
/// see the repos; what to file is decided here.
class Campaigns({
  required final FeedbackStore store,
  required final DateTime Function() now,
}) {
  /// How long word that an update may start holds.
  static const _clearanceHolds = Duration(minutes: 15);

  static const _maxNameLength = 60;
  static const _maxWordsLength = 4000;
  static const _maxTitleLength = 90;
  static const _maxWhyLength = 200;

  /// What the user asked for, there from the start.
  static const _firstCampaigns = <Map<String, dynamic>>[
    {
      'id': '5d1d2c9e-7a54-4b0e-9c43-0d6c1f5a8e21',
      'name': 'Deep interfaces',
      'words':
          'Update a document that has the 10 biggest DDD-focused deep '
          'interface wins.',
      'weekdays': [1, 2, 3, 4, 5, 6, 7],
      'minuteOfDay': 6 * 60,
      'isOn': true,
      'lists': <String, dynamic>{},
    },
    {
      'id': 'b0a3f6d4-2c18-4e7b-8d95-61e27c4f9a30',
      'name': 'Product backlog',
      'words':
          'Groom the product backlog, and create a design doc for each of '
          'the 10 items most worth building next.',
      'weekdays': [1, 2, 3, 4, 5, 6, 7],
      'minuteOfDay': 6 * 60,
      'isOn': true,
      'lists': <String, dynamic>{},
    },
  ];

  /// Settles when the latest change has been written.
  Future<void> _changes = Future.value();

  File get _recordFile => File(path.join(store.root, 'campaign_lists.json'));

  Future<Map<String, dynamic>> _read() async => await _recordFile.exists()
      ? jsonDecode(await _recordFile.readAsString()) as Map<String, dynamic>
      : {'campaigns': _firstCampaigns};

  /// One change at a time, so that none is lost under another.
  Future<void> _change(
    Future<void> Function(Map<String, dynamic> record) apply,
  ) {
    final Future<void> changed = _changes.then((_) async {
      final Map<String, dynamic> record = await _read();
      await apply(record);
      await Directory(store.root).create(recursive: true);
      final writing = File('${_recordFile.path}.writing');
      await writing.writeAsString(jsonEncode(record));
      await writing.rename(_recordFile.path);
    });
    _changes = changed.then((_) {}, onError: (_) {});
    return changed;
  }

  Future<void> _changeCampaign(
    String id,
    Future<Map<String, dynamic>> Function(Map<String, dynamic> campaign)
    changed,
  ) => _change((record) async {
    final List<Map<String, dynamic>> campaigns = record.objects('campaigns');
    final int index = campaigns.indexWhere((each) => each['id'] == id);
    if (index < 0) throw FeedbackRefusal(404, 'No campaign $id');
    record['campaigns'] = [...campaigns]
      ..[index] = await changed(campaigns[index]);
  });

  Future<void> _changeList(
    String id,
    String repo,
    Future<Map<String, dynamic>> Function(Map<String, dynamic> list) changed,
  ) => _changeCampaign(
    id,
    (campaign) async => campaign.patched({
      'lists': {
        ...?campaign.object('lists'),
        repo: await changed(_listOf(campaign, repo)),
      },
    }),
  );

  static Map<String, dynamic> _listOf(
    Map<String, dynamic> campaign,
    String repo,
  ) => campaign.object('lists')?.object(repo) ?? const {};

  Future<Map<String, dynamic>?> _find(String id) async => (await _read())
      .objects('campaigns')
      .firstWhereOrNull((each) => each['id'] == id);

  static Set<String> _leftOutRepos(Map<String, dynamic> campaign) =>
      (campaign['leftOutRepos'] as List<dynamic>? ?? const [])
          .cast<String>()
          .toSet();

  /// Every campaign without the designs of its wins, and the repos the Mac
  /// last said it has.
  Future<Map<String, dynamic>> served() async {
    final Map<String, dynamic> record = await _read();
    final List<StoredFeedback> items = await store.all();
    final List<String> repos = (record['repos'] as List<dynamic>? ?? const [])
        .cast<String>();
    return {
      'repos': repos,
      'campaigns': [
        for (final campaign in record.objects('campaigns'))
          _served(campaign, repos, items, _holdReason(record)),
      ],
    };
  }

  Map<String, dynamic> _served(
    Map<String, dynamic> campaign,
    List<String> repos,
    List<StoredFeedback> items,
    String? holdReason,
  ) {
    final Map<String, StoredFeedback> updatesByRepo = {
      for (final item in items)
        if (item.isCampaignUpdate &&
            item.campaignId == campaign['id'] &&
            !item.isResolved)
          item.campaignRepo!: item,
    };
    final bool isAnyAtWork = updatesByRepo.values.any(
      (item) => item.hasSessionUnderWay(now()),
    );
    final Map<String, StoredFeedback> itemsById = {
      for (final item in items) item.id: item,
    };
    final Set<String> leftOut = _leftOutRepos(campaign);
    return campaign.patched({
      'holdReason': updatesByRepo.isEmpty || isAnyAtWork ? null : holdReason,
      'lists': [
        for (final repo in repos)
          if (!leftOut.contains(repo))
            _servedList(
              repo,
              _listOf(campaign, repo),
              updatesByRepo[repo],
              itemsById,
            ),
      ],
    });
  }

  Map<String, dynamic> _servedList(
    String repo,
    Map<String, dynamic> list,
    StoredFeedback? update,
    Map<String, StoredFeedback> itemsById,
  ) {
    final String updatedAt = list.text('updatedAt') ?? '';
    return <String, dynamic>{'repo': repo}.patched({
      'updatedAt': list['updatedAt'],
      'problem': list['problem'],
      'updateItemId': update?.id,
      'update': update == null
          ? null
          : (update.hasSessionUnderWay(now())
                    ? WinListUpdate.atWork
                    : WinListUpdate.waiting)
                .name,
      'wins': [
        for (final win in list.objects('wins'))
          // Done with before the list was last updated, it is old news.
          if ((itemsById[win['filedItemId']]?.currentRound.result?.text('at') ??
                      updatedAt)
                  .compareTo(updatedAt) >=
              0)
            _servedWin(win, itemsById),
      ],
    });
  }

  static Map<String, dynamic> _servedWin(
    Map<String, dynamic> win,
    Map<String, StoredFeedback> itemsById,
  ) => win.patched({
    'design': null,
    'filedState': win['filedItemId'] == null
        ? null
        : switch (itemsById[win['filedItemId']]) {
            final item? when item.isDropped => FiledWinState.dropped,
            final item? when item.isResolved => FiledWinState.shipped,
            _ => FiledWinState.open,
          }.name,
  });

  /// One win with its design, also once it has left the list as filed.
  Future<Map<String, dynamic>> servedWin(String id, String winId) async {
    final Map<String, dynamic>? campaign = await _find(id);
    for (final list in campaign?.object('lists')?.values ?? const <dynamic>[]) {
      for (final win in (list as Map<String, dynamic>).objects('wins')) {
        if (win['id'] != winId) continue;
        return _servedWin(win, {
          for (final item in await store.all()) item.id: item,
        }).patched({'design': win['design']});
      }
    }
    throw FeedbackRefusal(
      404,
      'No win $winId: its list has been updated since',
    );
  }

  /// What a session that updates [repo]'s list goes on from: the wins in it,
  /// with their designs, and what the user took off it.
  Future<Map<String, dynamic>> servedList(String id, String repo) async {
    final Map<String, dynamic>? campaign = await _find(id);
    if (campaign == null) throw FeedbackRefusal(404, 'No campaign $id');
    final Map<String, dynamic> list = _listOf(campaign, repo);
    final Map<String, StoredFeedback> itemsById = {
      for (final item in await store.all()) item.id: item,
    };
    return {
      'name': campaign['name'],
      'words': campaign['words'],
      'wins': [
        for (final win in list.objects('wins'))
          _servedWin(win, itemsById).patched({'design': win['design']}),
      ],
      'takenOff': list.objects('takenOff'),
    };
  }

  /// The updates that may not have a session now: nothing has lately said there
  /// is room for one.
  Future<Set<String>> heldItemIds() async {
    if (_holdReason(await _read()) == null) return const {};
    return {
      for (final item in await store.all())
        if (item.isCampaignUpdate) item.id,
    };
  }

  String? _holdReason(Map<String, dynamic> record) {
    final Map<String, dynamic>? clearance = record.object('clearance');
    if (clearance == null ||
        now().difference(DateTime.parse(clearance.text('at')!)) >=
            _clearanceHolds) {
      return 'Not yet cleared to start.';
    }
    return clearance.text('reason');
  }

  /// [reason] is why no update may start now; null when one may.
  Future<void> clear(String? reason) => _change((record) async {
    record['clearance'] = {'at': now().asServiceTime, 'reason': ?reason};
  });

  /// The repos there are now, so that the schedule can offer them before
  /// anything has run.
  Future<void> noteRepos(Object? repos) async {
    if (repos is! List || !repos.every((repo) => repo is String)) {
      throw const FeedbackRefusal(400, 'repos must be a list of names');
    }
    final List<String> sorted = repos.cast<String>().sorted();
    await _change((record) async => record['repos'] = sorted);
  }

  /// Makes the campaign, or changes it. What it is asked for anew, by turning
  /// it on or by another schedule, first runs at the next such time.
  Future<void> save(String id, Map<String, dynamic> body) async {
    final Object? name = body['name'];
    final Object? words = body['words'];
    final Object? weekdays = body['weekdays'];
    final Object? minuteOfDay = body['minuteOfDay'];
    final Object? leftOutRepos = body['leftOutRepos'] ?? const <dynamic>[];
    final Object? isOn = body['isOn'];
    if (name is! String ||
        name.trim().isEmpty ||
        name.length > _maxNameLength ||
        words is! String ||
        words.trim().isEmpty ||
        words.length > _maxWordsLength) {
      throw const FeedbackRefusal(
        400,
        'A campaign needs a name of at most $_maxNameLength characters and '
        'words of at most $_maxWordsLength',
      );
    }
    if (weekdays is! List ||
        weekdays.isEmpty ||
        !weekdays.every((day) => day is int && day >= 1 && day <= 7) ||
        minuteOfDay is! int ||
        minuteOfDay < 0 ||
        minuteOfDay >= Duration.minutesPerDay) {
      throw const FeedbackRefusal(
        400,
        'weekdays must hold 1 to 7, and minuteOfDay be within a day',
      );
    }
    if (leftOutRepos is! List ||
        !leftOutRepos.every((repo) => repo is String) ||
        isOn is! bool) {
      throw const FeedbackRefusal(
        400,
        'leftOutRepos must be names, and isOn true or false',
      );
    }
    final Map<String, dynamic> settings = {
      'name': name.trim(),
      'words': words.trim(),
      'weekdays': weekdays.cast<int>().toSet().sorted((a, b) => a - b),
      'minuteOfDay': minuteOfDay,
      'leftOutRepos': leftOutRepos,
      'isOn': isOn,
    };
    await _change((record) async {
      final List<Map<String, dynamic>> campaigns = record.objects('campaigns');
      final int index = campaigns.indexWhere((each) => each['id'] == id);
      if (index < 0) {
        record['campaigns'] = [
          ...campaigns,
          {
            'id': id,
            ...settings,
            'lastRunAt': now().asServiceTime,
            'lists': <String, dynamic>{},
          },
        ];
        return;
      }
      final Map<String, dynamic> earlier = campaigns[index];
      final bool startsAnew =
          isOn &&
          (earlier['isOn'] != true ||
              earlier['minuteOfDay'] != minuteOfDay ||
              !const ListEquality<Object?>().equals(
                earlier['weekdays'] as List<dynamic>,
                settings['weekdays'] as List<dynamic>,
              ));
      record['campaigns'] = [...campaigns]
        ..[index] = earlier.patched({
          ...settings,
          if (startsAnew) 'lastRunAt': now().asServiceTime,
        });
    });
    await _endUnwantedUpdates();
  }

  /// Removes it with its lists. What was filed from them stays.
  Future<void> delete(String id) async {
    await _change((record) async {
      record['campaigns'] = [
        for (final campaign in record.objects('campaigns'))
          if (campaign['id'] != id) campaign,
      ];
    });
    await _endUnwantedUpdates();
  }

  /// The user wants its lists updated now. The Mac's next look runs it.
  Future<void> requestRun(String id) => _changeCampaign(
    id,
    (campaign) async => campaign.patched({'isRunRequested': true}),
  );

  /// Files an update for each of its repos, given at which commit each is, the
  /// one updated longest ago first. Leaves out a repo whose last update still
  /// has to finish, and one where nothing was committed and nothing asked
  /// differently since. [dueAt] is the time of its schedule this is for: each
  /// runs once.
  Future<void> run(String id, Map<String, dynamic> body) async {
    final DateTime? dueAt = DateTime.tryParse(body['dueAt'] as String? ?? '');
    final Object? heads = body['heads'];
    if (dueAt == null ||
        heads is! Map<String, dynamic> ||
        !heads.values.every((head) => head is String)) {
      throw const FeedbackRefusal(
        400,
        'A run needs dueAt and heads, the commit of each repo by its name',
      );
    }
    await _change((record) async {
      final List<Map<String, dynamic>> campaigns = record.objects('campaigns');
      final int index = campaigns.indexWhere((each) => each['id'] == id);
      if (index < 0) throw FeedbackRefusal(404, 'No campaign $id');
      final Map<String, dynamic> campaign = campaigns[index];
      final DateTime? lastRunAt = DateTime.tryParse(
        campaign.text('lastRunAt') ?? '',
      );
      if (campaign['isRunRequested'] != true &&
          (campaign['isOn'] != true ||
              lastRunAt != null && !lastRunAt.isBefore(dueAt))) {
        return;
      }
      final Set<String?> underWay = {
        for (final item in await store.all())
          if (item.campaignId == id && !item.isResolved) item.campaignRepo,
      };
      final Set<String> leftOut = _leftOutRepos(campaign);
      String updatedAt(String repo) =>
          _listOf(campaign, repo).text('updatedAt') ?? '';
      final List<String> due = [
        for (final repo in heads.keys)
          if (!leftOut.contains(repo) &&
              !underWay.contains(repo) &&
              (_listOf(campaign, repo)['head'] != heads[repo] ||
                  _listOf(campaign, repo)['words'] != campaign['words']))
            repo,
      ].sortedBy(updatedAt);
      for (final (int position, String repo) in due.indexed) {
        await store.save({
          'id': randomId(),
          'app': repo,
          'message':
              '${campaign['words']}\n\n'
              'For $repo, from the campaign ${campaign['name']}.',
          // Apart, so that they keep this order.
          'sentAt': now().add(Duration(milliseconds: position)).asServiceTime,
          'platform': 'campaign',
          'hasScreenshot': false,
          'campaignId': id,
          'campaignRepo': repo,
          'campaignHead': heads[repo],
          'campaignWords': campaign['words'],
          // Never given to a session at work on something else.
          'ownSession': true,
        }, firstRound: {});
      }
      record['repos'] = heads.keys.sorted();
      record['campaigns'] = [...campaigns]
        ..[index] = campaign.patched({
          'lastRunAt': dueAt.asServiceTime,
          'isRunRequested': null,
        });
    });
  }

  /// Keeps what the session on [item] found as the new list, best first. A win
  /// that was there before, by its id or title, keeps its id. Refuses one the
  /// user filed or took off the list: it would come back every day.
  Future<void> report(StoredFeedback item, Map<String, dynamic> body) async {
    if (!item.isCampaignUpdate || item.isResolved) {
      throw const FeedbackRefusal(409, 'This updates no list');
    }
    final Object? reported = body['wins'];
    if (reported is! List ||
        reported.length > Campaign.maxWins ||
        !reported.every((win) => win is Map<String, dynamic>)) {
      throw const FeedbackRefusal(
        400,
        'wins must list at most ${Campaign.maxWins}',
      );
    }
    await _changeList(item.campaignId!, item.campaignRepo!, (list) async {
      final List<Map<String, dynamic>> earlier = list.objects('wins');
      final Set<String> titles = {};
      final List<Map<String, dynamic>> wins = [];
      for (final win in reported.cast<Map<String, dynamic>>()) {
        final Map<String, dynamic> checked = _checkedWin(win);
        final String title = checked.text('title')!;
        if (!titles.add(_folded(title))) {
          throw FeedbackRefusal(400, 'Listed twice: $title');
        }
        final Map<String, dynamic>? before = earlier.firstWhereOrNull(
          (each) =>
              each['id'] == win['id'] ||
              _folded(each.text('title')!) == _folded(title),
        );
        if (before?['filedItemId'] != null) {
          throw FeedbackRefusal(409, 'The user has filed this already: $title');
        }
        if (list
            .objects('takenOff')
            .any((each) => _folded(each.text('title')!) == _folded(title))) {
          throw FeedbackRefusal(409, 'The user took this off the list: $title');
        }
        wins.add({
          'id': before?['id'] ?? randomId(),
          ...checked,
          // Nothing stands out in a first list.
          if (before == null && list['updatedAt'] != null) 'isNew': true,
        });
      }
      return list.patched({
        'wins': [
          ...wins,
          for (final win in earlier)
            if (win['filedItemId'] != null) win,
        ],
        'updatedAt': now().asServiceTime,
        'updatedBy': item.id,
        'head': item.json['campaignHead'],
        'words': item.json['campaignWords'],
        'problem': null,
      });
    });
  }

  static String _folded(String title) => title.trim().toLowerCase();

  static Map<String, dynamic> _checkedWin(Map<String, dynamic> win) {
    final Object? title = win['title'];
    final Object? why = win['why'];
    final Object? design = win['design'];
    if (title is! String ||
        title.trim().isEmpty ||
        title.length > _maxTitleLength ||
        why is! String ||
        why.trim().isEmpty ||
        why.length > _maxWhyLength) {
      throw const FeedbackRefusal(
        400,
        'A win needs a title of at most $_maxTitleLength characters and a why '
        'of at most $_maxWhyLength',
      );
    }
    if (design is! Map<String, dynamic>) {
      throw FeedbackRefusal(400, '$title: design is needed');
    }
    try {
      return {
        'title': title.trim(),
        'why': why.trim(),
        'design': WinDesign.fromJson(design).toJson(),
      };
    } on FormatException catch (wrong) {
      throw FeedbackRefusal(400, '$title: ${wrong.message}');
    }
  }

  /// Takes a win the user does not want off its list for good.
  Future<void> takeOff(String id, String winId, {String? reason}) =>
      _changeWin(id, winId, (list, win) {
        if (win['filedItemId'] != null) {
          throw const FeedbackRefusal(409, 'It has been filed');
        }
        return list.patched({
          'wins': [
            for (final each in list.objects('wins'))
              if (each['id'] != winId) each,
          ],
          'takenOff': [
            ...list.objects('takenOff'),
            {'title': win['title'], 'reason': ?reason},
          ],
        });
      });

  Future<void> _changeWin(
    String id,
    String winId,
    Map<String, dynamic> Function(
      Map<String, dynamic> list,
      Map<String, dynamic> win,
    )
    changed,
  ) async {
    final Map<String, dynamic>? campaign = await _find(id);
    for (final MapEntry(key: repo, value: list)
        in (campaign?.object('lists') ?? const <String, dynamic>{}).entries) {
      if (!(list as Map<String, dynamic>)
          .objects('wins')
          .any((win) => win['id'] == winId)) {
        continue;
      }
      return _changeList(id, repo, (current) async {
        final Map<String, dynamic>? win = current
            .objects('wins')
            .firstWhereOrNull((each) => each['id'] == winId);
        return win == null ? current : changed(current, win);
      });
    }
    throw FeedbackRefusal(
      404,
      'No win $winId: its list has been updated since',
    );
  }

  /// Files feedback of the user's from wins of one repo: an item for each, or
  /// one for all of them when `isOne`. Their `words` go with every item; with
  /// words alone, the one item holds the whole list they speak of. Sending the
  /// same `id` again changes nothing.
  Future<void> file(String id, Map<String, dynamic> body) async {
    final Object? requestId = body['id'];
    final Object? repo = body['repo'];
    final Object winIds = body['winIds'] ?? const <dynamic>[];
    final Object words = body['words'] ?? '';
    if (requestId is! String ||
        repo is! String ||
        winIds is! List ||
        words is! String ||
        words.length > _maxWordsLength ||
        winIds.isEmpty && words.trim().isEmpty) {
      throw const FeedbackRefusal(
        400,
        'Filing needs an id, a repo, and winIds or words of at most '
        '$_maxWordsLength characters',
      );
    }
    await _changeList(id, repo, (list) async {
      if (await store.find(requestId) != null) return list;
      final List<Map<String, dynamic>> open = [
        for (final win in list.objects('wins'))
          if (win['filedItemId'] == null) win,
      ];
      final List<Map<String, dynamic>> picked = [
        for (final win in open)
          if (winIds.contains(win['id'])) win,
      ];
      if (picked.length < winIds.length) {
        throw const FeedbackRefusal(
          409,
          'The list has changed since. Look at it again',
        );
      }
      final Map<String, String> filedAs = {};
      final List<List<Map<String, dynamic>>> items = picked.isEmpty
          ? [const []]
          : body['isOne'] == true
          ? [picked]
          : [
              for (final win in picked) [win],
            ];
      for (final (int position, List<Map<String, dynamic>> wins)
          in items.indexed) {
        final String itemId = position == 0 ? requestId : randomId();
        final List<Map<String, dynamic>> named = wins.isEmpty ? open : wins;
        await store.save({
          'id': itemId,
          'app': repo,
          'message': _message(wins, open: open, words: words.trim()),
          'sentAt': now().add(Duration(milliseconds: position)).asServiceTime,
          'platform': 'campaign',
          'hasScreenshot': false,
          'designDocs': {
            'campaignId': id,
            'wins': [
              for (final win in named) {'id': win['id'], 'title': win['title']},
            ],
          },
        }, firstRound: {});
        for (final win in wins) {
          filedAs[win.text('id')!] = itemId;
        }
      }
      return list.patched({
        'wins': [
          for (final win in list.objects('wins'))
            win.patched({
              'filedItemId': filedAs[win['id']] ?? win['filedItemId'],
            }),
        ],
      });
    });
  }

  static String _message(
    List<Map<String, dynamic>> wins, {
    required List<Map<String, dynamic>> open,
    required String words,
  }) => [
    if (wins case [final win])
      '${win['title']}\n\n${win['why']}'
    else if (wins.isNotEmpty)
      [
        'Do these as one change:',
        for (final win in wins) '• ${win['title']}: ${win['why']}',
      ].join('\n'),
    if (words.isNotEmpty) words,
    if (wins.isEmpty && open.isNotEmpty)
      [
        'The list this is about:',
        for (final (int index, Map<String, dynamic> win) in open.indexed)
          '${index + 1}. ${win['title']}',
      ].join('\n'),
  ].join('\n\n');

  /// Why [item], an update, may not be resolved yet; null when it may.
  Future<String?> resolveHold(StoredFeedback item) async {
    final Map<String, dynamic>? campaign = await _find(item.campaignId!);
    return campaign == null ||
            _listOf(campaign, item.campaignRepo!)['updatedBy'] == item.id
        ? null
        : 'Call report_wins first. An empty list is fine when nothing is '
              'worth recommending';
  }

  /// What [item], an update that reported, came to, for lists of feedback.
  Future<String> resultCaption(StoredFeedback item) async {
    final Map<String, dynamic>? campaign = await _find(item.campaignId!);
    final List<Map<String, dynamic>> open = [
      if (campaign != null)
        for (final win in _listOf(campaign, item.campaignRepo!).objects('wins'))
          if (win['filedItemId'] == null) win,
    ];
    final int newCount = open.where((win) => win['isNew'] == true).length;
    return '${open.length} ${open.length == 1 ? 'win' : 'wins'} in '
        '${item.campaignRepo}${newCount == 0 ? '' : ', $newCount new'}';
  }

  /// Call when the session on [item] is over. An update it did not finish is
  /// dropped, and its list stays as it was: the next run tries again.
  Future<void> dropIfUnfinished(
    StoredFeedback item, {
    required String problem,
  }) async {
    if (!item.isCampaignUpdate || item.isResolved) return;
    await _drop(item, problem);
    if (await _find(item.campaignId!) == null) return;
    await _changeList(
      item.campaignId!,
      item.campaignRepo!,
      (list) async => list.patched({'problem': problem}),
    );
  }

  Future<void> _drop(StoredFeedback item, String why) => store.resolve(
    item.id,
    why,
    changeSummary: 'List of ${item.campaignRepo} left as it was',
    isDropped: true,
  );

  /// Ends the updates whose campaign is gone or off, or no longer covers their
  /// repo. One at work is stopped, and dropped once it has.
  Future<void> _endUnwantedUpdates() async {
    for (final item in await store.all()) {
      if (!item.isCampaignUpdate || item.isResolved) continue;
      final Map<String, dynamic>? campaign = await _find(item.campaignId!);
      if (campaign != null &&
          (campaign['isOn'] == true || campaign['isRunRequested'] == true) &&
          !_leftOutRepos(campaign).contains(item.campaignRepo)) {
        continue;
      }
      if (item.hasSessionUnderWay(now())) {
        await store.requestHold(item.id);
      } else {
        await _drop(item, 'Its campaign no longer updates this list.');
      }
    }
  }
}
