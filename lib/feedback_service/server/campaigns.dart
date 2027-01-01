import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:path/path.dart' as path;

import '../../feedback/feedback_status.dart';
import '../campaign.dart';
import '../random_id.dart';
import 'feedback_refusal.dart';
import 'feedback_standing.dart';
import 'feedback_store.dart';
import 'stored_feedback.dart';
import 'stored_json.dart';

/// The campaigns, kept beside the feedback they work through. A campaign holds
/// only what its investigating item cannot say: whether it runs, is done and
/// what it has cost are read off the item.
class Campaigns({
  required final FeedbackStore store,
  required final DateTime Function() now,
}) {
  /// How long word that a campaign step may start holds.
  static const _clearanceHolds = Duration(minutes: 15);

  static const _maxObjectiveLength = 500;
  static const _maxOpportunities = 30;
  static const _maxTextLength = 2000;

  /// Settles when the latest change has been written.
  Future<void> _changes = Future.value();

  File get _recordFile => File(path.join(store.root, 'campaigns.json'));

  Future<Map<String, dynamic>> _read() async => await _recordFile.exists()
      ? jsonDecode(await _recordFile.readAsString()) as Map<String, dynamic>
      : {};

  /// One change at a time, so that none is lost under another.
  Future<void> _change(
    Future<void> Function(Map<String, dynamic> record) apply,
  ) {
    final Future<void> changed = _changes.then((_) async {
      final Map<String, dynamic> record = await _read();
      await apply(record);
      await Directory(store.root).create(recursive: true);
      await File('${_recordFile.path}.writing')
          .writeAsString(jsonEncode(record));
      await File('${_recordFile.path}.writing').rename(_recordFile.path);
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

  Future<Map<String, dynamic>> _campaign(String id) async =>
      (await _read())
          .objects('campaigns')
          .firstWhereOrNull((each) => each['id'] == id) ??
      (throw FeedbackRefusal(404, 'No campaign $id'));

  /// The items that may not have a session now: their campaign is paused or
  /// stopped, or nothing has lately said there is room for one.
  Future<Set<String>> heldItemIds() async {
    final Map<String, dynamic> record = await _read();
    final bool isCleared = _holdReason(record) == null;
    final Set<Object?> held = {
      for (final campaign in record.objects('campaigns'))
        if (!isCleared ||
            campaign['pausedAt'] != null ||
            campaign['stoppedAt'] != null)
          campaign['id'],
    };
    return {
      for (final item in await store.all())
        if (held.contains(item.campaignId)) item.id,
    };
  }

  /// Why the factory may not land what [item], a campaign's, committed; null
  /// when nothing of the campaign's stands against it.
  Future<String?> landingHold(StoredFeedback item) async {
    final Map<String, dynamic> campaign = await _campaign(item.campaignId!);
    if (item.campaignStep != CampaignStep.change) {
      return 'A ${item.campaignStep!.name} step changes no code.';
    }
    if (campaign['stoppedAt'] != null) return 'Its campaign was stopped.';
    return null;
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

  /// [reason] is why no campaign step may start now; null when one may.
  Future<void> clear(String? reason) => _change((record) async {
    record['clearance'] = {'at': now().asServiceTime, 'reason': ?reason};
  });

  /// Newest first.
  Future<List<Map<String, dynamic>>> served() async {
    final Map<String, dynamic> record = await _read();
    return [
      for (final campaign in record.objects('campaigns').reversed)
        await _served(campaign, record),
    ];
  }

  Future<Map<String, dynamic>> servedWithId(String id) async =>
      _served(await _campaign(id), await _read());

  Future<Map<String, dynamic>> _served(
    Map<String, dynamic> campaign,
    Map<String, dynamic> record,
  ) async {
    final Map<String, StoredFeedback> stepItems = {
      for (final item in await store.all())
        if (item.campaignId == campaign['id']) item.id: item,
    };
    final Iterable<StoredFeedback> unresolved = stepItems.values.where(
      (item) => !item.isResolved,
    );
    final CampaignState state = campaign['stoppedAt'] != null
        ? CampaignState.stopped
        : unresolved.isEmpty
        ? CampaignState.done
        : campaign['pausedAt'] != null
        ? CampaignState.paused
        : CampaignState.running;
    final StoredFeedback? working = unresolved.firstWhereOrNull(
      (item) => item.holdsBay(now()),
    );
    return campaign.patched({
      'state': state.name,
      'workingStep': working?.campaignStep!.name,
      'tokens': stepItems.values.fold<int>(
        0,
        (tokens, item) => tokens + item.tokensUsed,
      ),
      'rounds': stepItems[campaign['itemId']]?.rounds.length,
      'opportunities': [
        for (final opportunity in campaign.objects('opportunities'))
          opportunity.patched({
            'progress': _progressOf(opportunity, stepItems)?.name,
          }),
      ],
      'holdReason': switch (state) {
        CampaignState.paused => campaign.text('pauseReason'),
        CampaignState.running
            when working == null &&
                unresolved.any(
                  (item) => item.statusAt(now()) == FeedbackStatus.waiting,
                ) =>
          _holdReason(record),
        _ => null,
      },
    });
  }

  /// Null when the campaign did not file [opportunity] as a change of its own.
  static OpportunityProgress? _progressOf(
    Map<String, dynamic> opportunity,
    Map<String, StoredFeedback> stepItems,
  ) {
    final StoredFeedback? change = stepItems[opportunity['filedItemId']];
    if (change == null) return null;
    if (change.isDropped) return OpportunityProgress.dropped;
    if (opportunity['outcome'] case final Map<String, dynamic> outcome) {
      return outcome['worked'] == true
          ? OpportunityProgress.worked
          : OpportunityProgress.didNotWork;
    }
    return change.isResolved
        ? OpportunityProgress.evaluating
        : OpportunityProgress.building;
  }

  /// Records the campaign and files the item that investigates it. Commissioning
  /// an id again changes nothing.
  Future<void> commission(String id, Map<String, dynamic> body) async {
    final Object? objective = body['objective'];
    final Object? app = body['app'];
    final bool isFactory = body['isFactory'] == true;
    final CampaignLevel? level = CampaignLevel.values
        .asNameMap()[body['level'] ?? 'observe'];
    if (objective is! String ||
        objective.trim().isEmpty ||
        objective.length > _maxObjectiveLength ||
        app is! String ||
        app.trim().isEmpty) {
      throw const FeedbackRefusal(
        400,
        'A campaign needs an app and an objective of at most '
        '$_maxObjectiveLength characters',
      );
    }
    if (level == null ||
        level == CampaignLevel.improve &&
            !canImprove(app: app.trim(), isFactory: isFactory)) {
      throw const FeedbackRefusal(
        400,
        'Only a campaign on Workbench or the factory can be Improve',
      );
    }
    await _change((record) async {
      final List<Map<String, dynamic>> campaigns = record.objects('campaigns');
      if (campaigns.any((each) => each['id'] == id)) return;
      final String itemId = randomId();
      final String at = now().asServiceTime;
      await store.save({
        'id': itemId,
        'app': app.trim(),
        'message':
            'Campaign, ${level.said}: ${objective.trim()}\n\n'
            'Investigate ${isFactory ? 'the factory' : app.trim()} for this '
            'objective and report ranked opportunities. No code changes.',
        'sentAt': at,
        'platform': 'MCP',
        'hasScreenshot': false,
        'campaignId': id,
        'campaignStep': CampaignStep.investigate.name,
        // Never given to a session at work on something else.
        'ownSession': true,
      }, firstRound: {});
      record['campaigns'] = [
        ...campaigns,
        {
          'id': id,
          'objective': objective.trim(),
          'app': app.trim(),
          if (isFactory) 'isFactory': true,
          'level': level.name,
          'createdAt': at,
          'itemId': itemId,
          'opportunities': <Object>[],
        },
      ];
    });
  }

  Future<void> pause(String id, {String? reason}) => _changeCampaign(
    id,
    (campaign) async => campaign.patched({
      'pausedAt': now().asServiceTime,
      'pauseReason': reason,
    }),
  );

  /// Also takes up again any step whose session was stopped, and files what
  /// waited for the campaign to go on.
  Future<void> resume(String id) async {
    await _changeCampaign(
      id,
      (campaign) async =>
          campaign.patched({'pausedAt': null, 'pauseReason': null}),
    );
    for (final item in await _unresolvedItems(id)) {
      if (item.statusAt(now()) != FeedbackStatus.stopped) continue;
      await store.followUp(
        item.id,
        randomId(),
        at: now().asServiceTime,
        text: 'Go on with it.',
      );
    }
    await advance(id);
  }

  /// Ends it for good. A session at work is asked to stop, and its item is
  /// dropped once it has; with none, the item is dropped now.
  Future<void> stop(String id) async {
    await _changeCampaign(
      id,
      (campaign) async => campaign.patched({'stoppedAt': now().asServiceTime}),
    );
    for (final item in await _unresolvedItems(id)) {
      await _end(item);
    }
  }

  Future<List<StoredFeedback>> _unresolvedItems(String campaignId) async => [
    for (final item in await store.all())
      if (item.campaignId == campaignId && !item.isResolved) item,
  ];

  /// Drops [item] once no session holds it. One already shipped is the
  /// factory's, and finishes.
  Future<void> _end(StoredFeedback item) async {
    if (item.currentRound.shipment != null) return;
    if (item.holdsBay(now())) return store.requestStop(item.id);
    await store.resolve(
      item.id,
      'The campaign or the opportunity was ended.',
      changeSummary: 'Campaign step dropped',
      isDropped: true,
    );
  }

  /// Resolves [item] as dropped when its campaign was stopped, or the
  /// opportunity it changes was dismissed.
  Future<void> dropIfEnded(StoredFeedback item) async {
    if (item.campaignId == null) return;
    final Map<String, dynamic> campaign = await _campaign(item.campaignId!);
    final bool isDismissed = campaign
        .objects('opportunities')
        .any(
          (each) =>
              each['filedItemId'] == item.id && each['dismissedAt'] != null,
        );
    if (campaign['stoppedAt'] == null && !isDismissed) return;
    await store.resolve(
      item.id,
      'The campaign or the opportunity was ended.',
      changeSummary: 'Campaign step dropped',
      isDropped: true,
    );
  }

  /// The most changes of one campaign under way, and of those design choices,
  /// which wait for the user and must not hold up the rest.
  static const _maxChangesUnderWay = 3;
  static const _maxDesignsUnderWay = 1;

  /// Files the next changes of an improving campaign, as many as there is room
  /// for, each with the evaluation that waits for it; and drops the evaluation
  /// of a change that was dropped. Safe to call again.
  Future<void> advance(String id) async {
    await _change((record) async {
      final List<Map<String, dynamic>> campaigns = record.objects('campaigns');
      final int index = campaigns.indexWhere((each) => each['id'] == id);
      if (index < 0) return;
      final Map<String, dynamic> campaign = campaigns[index];
      if (campaign['level'] != CampaignLevel.improve.name) return;
      final List<StoredFeedback> items = await store.all();
      final Map<String, StoredFeedback> byId = {
        for (final item in items) item.id: item,
      };
      final List<Map<String, dynamic>> opportunities = [
        ...campaign.objects('opportunities'),
      ];
      for (final opportunity in opportunities) {
        final StoredFeedback? evaluation =
            byId[opportunity['evaluationItemId']];
        if (byId[opportunity['filedItemId']]?.isDropped == true &&
            evaluation != null &&
            !evaluation.isResolved) {
          await _end(evaluation);
        }
      }
      final bool isInvestigated = byId[campaign['itemId']]?.isResolved ?? false;
      if (!isInvestigated ||
          campaign['pausedAt'] != null ||
          campaign['stoppedAt'] != null) {
        return;
      }
      final List<Map<String, dynamic>> underWay = [
        for (final opportunity in opportunities)
          if (byId[opportunity['filedItemId']]?.isResolved == false)
            opportunity,
      ];
      int changes = underWay.length;
      int designs = underWay
          .where((each) => each['kind'] == OpportunityKind.designQuestion.name)
          .length;
      final Set<String> taken = _takenFingerprints(record, items, campaign);
      for (final (int at, Map<String, dynamic> opportunity)
          in opportunities.indexed) {
        if (changes >= _maxChangesUnderWay) break;
        final bool isDesign =
            opportunity['kind'] == OpportunityKind.designQuestion.name;
        if (opportunity['kind'] == OpportunityKind.notWorthDoing.name ||
            opportunity['dismissedAt'] != null ||
            opportunity['filedItemId'] != null ||
            isDesign && designs >= _maxDesignsUnderWay ||
            !taken.add(_fingerprint(opportunity['title'] as String))) {
          continue;
        }
        opportunities[at] = await _fileChange(campaign, opportunity);
        changes += 1;
        if (isDesign) designs += 1;
      }
      record['campaigns'] = [...campaigns]
        ..[index] = campaign.patched({'opportunities': opportunities});
    });
  }

  static String _fingerprint(String title) =>
      title.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), ' ').trim();

  /// What must not be filed again on this campaign's app: what any campaign
  /// on it filed, dismissed or saw fail, and what an open item already says.
  static Set<String> _takenFingerprints(
    Map<String, dynamic> record,
    List<StoredFeedback> items,
    Map<String, dynamic> campaign,
  ) => {
    for (final other in record.objects('campaigns'))
      if (other['app'] == campaign['app'])
        for (final opportunity in other.objects('opportunities'))
          if (opportunity['dismissedAt'] != null ||
              opportunity['filedItemId'] != null)
            _fingerprint(opportunity['title'] as String),
    for (final item in items)
      if (!item.isResolved && item.app == campaign['app'])
        _fingerprint(item.message.split('\n').first),
  };

  /// Files the change [opportunity] asks for and, blocked on it from the start,
  /// the step that evaluates it.
  Future<Map<String, dynamic>> _fileChange(
    Map<String, dynamic> campaign,
    Map<String, dynamic> opportunity,
  ) async {
    final String changeId = randomId();
    final String evaluationId = randomId();
    final String at = now().asServiceTime;
    await store.save({
      ..._itemOf(campaign, opportunity, changeId, at),
      'message': _changeMessage(campaign, opportunity),
      'campaignStep': CampaignStep.change.name,
      if (opportunity['approval'] == OpportunityApproval.design.name)
        'designFirst': true,
      if (opportunity['approval'] == OpportunityApproval.question.name)
        'asksFirst': true,
    }, firstRound: {});
    await store.save(
      {
        ..._itemOf(campaign, opportunity, evaluationId, at),
        'message': [
          'Campaign, evaluate: ${opportunity['title']}',
          '',
          'Change item: $changeId. Opportunity: ${opportunity['id']}.',
          'Task: ${opportunity['task']}. Before: ${opportunity['effortNow']}. '
              'Aim: ${opportunity['effortAfter']}.',
          'No code changes.',
        ].join('\n'),
        'campaignStep': CampaignStep.evaluate.name,
      },
      firstRound: {
        'blocks': [
          {
            'onId': changeId,
            'at': at,
            'reason': 'Evaluates the change once it is installed.',
          },
        ],
      },
    );
    return opportunity.patched({
      'filedItemId': changeId,
      'evaluationItemId': evaluationId,
    });
  }

  static Map<String, dynamic> _itemOf(
    Map<String, dynamic> campaign,
    Map<String, dynamic> opportunity,
    String id,
    String at,
  ) => {
    'id': id,
    'app': campaign.text('app'),
    'sentAt': at,
    'platform': 'MCP',
    'hasScreenshot': false,
    'campaignId': campaign['id'],
    'ownSession': true,
  };

  static String _changeMessage(
    Map<String, dynamic> campaign,
    Map<String, dynamic> opportunity,
  ) {
    final List<String> evidence =
        (opportunity['evidence'] as List<dynamic>? ?? const []).cast<String>();
    return [
      '${opportunity['title']}',
      '',
      '${opportunity['problem']}',
      if (opportunity['task'] case final String task)
        'Task: $task. Now: ${opportunity['effortNow']}. '
            'Expected: ${opportunity['effortAfter']}.',
      if (evidence.isNotEmpty) ...[
        '',
        'Evidence:',
        for (final each in evidence) '- $each',
      ],
      '',
      'From the campaign "${campaign.text('objective')}".',
      if (opportunity['approval'] == OpportunityApproval.design.name)
        'This is a design choice: it serves ${opportunity['serves']} and '
            'strains ${opportunity['strains']}.',
      if (opportunity['approval'] == OpportunityApproval.question.name)
        'Ask me before changing anything: ${opportunity['approvalReason']}',
    ].join('\n');
  }

  /// What the evaluation of [opportunityId]'s change found.
  Future<void> reportOutcome(
    String id,
    String opportunityId,
    Map<String, dynamic> body,
  ) async {
    final Object? worked = body['worked'];
    final Object? why = body['why'];
    final Object before = body['before'] ?? '';
    final Object after = body['after'] ?? '';
    if (worked is! bool ||
        why is! String ||
        why.trim().isEmpty ||
        before is! String ||
        after is! String ||
        [why, before, after].any((text) => text.length > _maxTextLength)) {
      throw const FeedbackRefusal(
        400,
        'An outcome needs worked (true or false) and why; before and after '
        'are text',
      );
    }
    await _changeOpportunity(
      id,
      opportunityId,
      (opportunity, campaign) async => opportunity.patched({
        'outcome': {
          'worked': worked,
          'why': why.trim(),
          'before': before,
          'after': after,
        },
      }),
    );
  }

  /// What the Dashboard and the feedback list say of a finished investigation.
  Future<String?> resultCaption(String id) async {
    final Map<String, dynamic> campaign = await _campaign(id);
    final int count = campaign
        .objects('opportunities')
        .where((each) => each['kind'] != OpportunityKind.notWorthDoing.name)
        .length;
    final String caption =
        '${count == 0 ? 'Nothing worth changing' : '$count ${count == 1 ? 'opportunity' : 'opportunities'}'}: '
        '${campaign.text('objective')}';
    return caption.length <= 90 ? caption : '${caption.substring(0, 87)}...';
  }

  /// Replaces what the investigation found. One reported before under the same
  /// title keeps its id, and what the user decided about it.
  Future<void> report(String id, Map<String, dynamic> body) async {
    final Object? reported = body['opportunities'];
    final Object learned = body['learned'] ?? '';
    if (reported is! List ||
        reported.length > _maxOpportunities ||
        !reported.every((each) => each is Map<String, dynamic>) ||
        learned is! String) {
      throw const FeedbackRefusal(
        400,
        'opportunities must list at most $_maxOpportunities objects',
      );
    }
    final List<Map<String, dynamic>> checked = [
      for (final opportunity in reported.cast<Map<String, dynamic>>())
        _checked(opportunity),
    ];
    await _changeCampaign(id, (campaign) async {
      // A later round must not lose what an earlier one has under way.
      final Map<Object?, Map<String, dynamic>> earlier = {
        for (final each in campaign.objects('opportunities'))
          each['title']: each,
      };
      final Set<Object?> reportedTitles = {
        for (final each in checked) each['title'],
      };
      return campaign.patched({
        'learned': learned,
        'opportunities': [
          ...mergedInRank(checked, earlier),
          for (final each in earlier.values)
            if (each['filedItemId'] != null &&
                !reportedTitles.contains(each['title']))
              each,
        ],
      });
    });
  }

  static List<Map<String, dynamic>> mergedInRank(
    List<Map<String, dynamic>> reported,
    Map<Object?, Map<String, dynamic>> earlier,
  ) {
    final List<Map<String, dynamic>> ranked = [
      for (final opportunity in reported)
        opportunity.patched({
          'id': earlier[opportunity['title']]?['id'] ?? randomId(),
          'dismissedAt': earlier[opportunity['title']]?['dismissedAt'],
          for (final field in const [
            'filedItemId',
            'evaluationItemId',
            'outcome',
            'revertItemId',
            'dismissedReason',
          ])
            field: earlier[opportunity['title']]?[field],
        }),
    ];
    mergeSort(
      ranked,
      compare: (left, right) => OpportunityKind.values
          .byName(left['kind'] as String)
          .index
          .compareTo(
            OpportunityKind.values.byName(right['kind'] as String).index,
          ),
    );
    return ranked;
  }

  static Map<String, dynamic> _checked(Map<String, dynamic> opportunity) {
    final OpportunityKind? kind = OpportunityKind.values
        .asNameMap()[opportunity['kind']];
    bool says(String field) {
      final Object? text = opportunity[field];
      return text is String &&
          text.trim().isNotEmpty &&
          text.length <= _maxTextLength;
    }

    final List<String> required = [
      'title',
      'problem',
      if (kind != OpportunityKind.notWorthDoing) ...[
        'task',
        'effortNow',
        'effortAfter',
        'benefit',
        'cost',
        'confidence',
      ],
      if (kind == OpportunityKind.designQuestion) ...['serves', 'strains'],
    ];
    final List<String> missing = required.whereNot(says).toList();
    final Object evidence = opportunity['evidence'] ?? const [];
    // A design question is always the user's to pick.
    final OpportunityApproval? approval = kind == OpportunityKind.designQuestion
        ? OpportunityApproval.design
        : OpportunityApproval.values.asNameMap()[opportunity['approval'] ??
              'nothing'];
    if (kind == null ||
        approval == null ||
        approval == OpportunityApproval.question && !says('approvalReason') ||
        missing.isNotEmpty ||
        evidence is! List ||
        !evidence.every((each) => each is String) ||
        ['cost', 'confidence'].any(
          (field) =>
              opportunity[field] != null &&
              !OpportunityLevel.values.asNameMap().containsKey(
                opportunity[field],
              ),
        )) {
      throw FeedbackRefusal(
        400,
        kind == null
            ? 'kind must be one of ${OpportunityKind.values.asNameMap().keys.join(', ')}'
            : 'A ${kind.name} needs ${required.join(', ')}; cost and '
                  'confidence are low, medium or high; evidence lists text; '
                  'approval is nothing, design or question, and question '
                  'needs approvalReason. '
                  'Missing: ${missing.join(', ')}',
      );
    }
    return {
      'kind': kind.name,
      for (final field in const [
        'title',
        'problem',
        'task',
        'effortNow',
        'effortAfter',
        'benefit',
        'cost',
        'confidence',
        'serves',
        'strains',
      ])
        if (opportunity[field] != null) field: opportunity[field],
      if (approval != OpportunityApproval.nothing) 'approval': approval.name,
      if (approval != OpportunityApproval.nothing &&
          opportunity['approvalReason'] != null)
        'approvalReason': opportunity['approvalReason'],
      'evidence': evidence,
    };
  }

  /// Remembers why the user does not want it, and ends its change when that is
  /// not yet shipped.
  Future<void> dismiss(
    String id,
    String opportunityId, {
    String? reason,
  }) async {
    String? changeId;
    await _changeOpportunity(id, opportunityId, (opportunity, campaign) async {
      changeId = opportunity['filedItemId'] as String?;
      return opportunity.patched({
        'dismissedAt': now().asServiceTime,
        'dismissedReason': reason,
      });
    });
    final StoredFeedback? change = changeId == null
        ? null
        : await store.find(changeId!);
    if (change != null && change.campaignId == id && !change.isResolved) {
      await _end(change);
    }
    await advance(id);
  }

  /// Files the opportunity as feedback of the user's, once.
  Future<void> file(String id, String opportunityId) =>
      _changeOpportunity(id, opportunityId, (opportunity, campaign) async {
        if (opportunity['filedItemId'] != null) return opportunity;
        final String itemId = randomId();
        await store.save({
          'id': itemId,
          'app': campaign.text('app'),
          'message': _changeMessage(campaign, opportunity),
          'sentAt': now().asServiceTime,
          'platform': 'MCP',
          'hasScreenshot': false,
          if (opportunity['approval'] == OpportunityApproval.design.name)
            'designFirst': true,
        }, firstRound: {});
        return opportunity.patched({'filedItemId': itemId});
      });

  /// Files, as feedback of the user's, the reverting of what the opportunity's
  /// change shipped. Once.
  Future<void> revert(String id, String opportunityId) =>
      _changeOpportunity(id, opportunityId, (opportunity, campaign) async {
        if (opportunity['revertItemId'] != null) return opportunity;
        final StoredFeedback? change = await store.find(
          opportunity['filedItemId'] as String? ?? '',
        );
        if (change == null || !change.isResolved || change.isDropped) {
          throw const FeedbackRefusal(409, 'Nothing of it has shipped');
        }
        final String itemId = randomId();
        await store.save({
          'id': itemId,
          'app': campaign.text('app'),
          'message': [
            'Revert: ${opportunity['title']}',
            '',
            'Revert the commits that feedback ${change.id} landed, so that '
                'behavior and data are as before it.',
          ].join('\n'),
          'sentAt': now().asServiceTime,
          'platform': 'MCP',
          'hasScreenshot': false,
        }, firstRound: {});
        return opportunity.patched({'revertItemId': itemId});
      });

  Future<void> _changeOpportunity(
    String id,
    String opportunityId,
    Future<Map<String, dynamic>> Function(
      Map<String, dynamic> opportunity,
      Map<String, dynamic> campaign,
    )
    changed,
  ) => _changeCampaign(id, (campaign) async {
    final List<Map<String, dynamic>> opportunities = campaign.objects(
      'opportunities',
    );
    final int index = opportunities.indexWhere(
      (each) => each['id'] == opportunityId,
    );
    if (index < 0) {
      throw FeedbackRefusal(404, 'No opportunity $opportunityId');
    }
    return campaign.patched({
      'opportunities': [...opportunities]
        ..[index] = await changed(opportunities[index], campaign),
    });
  });
}
