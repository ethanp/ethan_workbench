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
    return {
      for (final campaign in record.objects('campaigns'))
        if (!isCleared ||
            campaign['pausedAt'] != null ||
            campaign['stoppedAt'] != null)
          campaign.text('itemId')!,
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
    final StoredFeedback? item = await store.find(campaign.text('itemId')!);
    final CampaignState state = campaign['stoppedAt'] != null
        ? CampaignState.stopped
        : item == null || item.isResolved
        ? CampaignState.done
        : campaign['pausedAt'] != null
        ? CampaignState.paused
        : CampaignState.running;
    final bool isInvestigating = item != null && item.holdsBay(now());
    return campaign.patched({
      'state': state.name,
      'isInvestigating': isInvestigating ? true : null,
      'tokens': item?.tokensUsed,
      'rounds': item?.rounds.length,
      'holdReason': switch (state) {
        CampaignState.paused => campaign.text('pauseReason'),
        CampaignState.running
            when !isInvestigating &&
                item?.statusAt(now()) == FeedbackStatus.waiting =>
          _holdReason(record),
        _ => null,
      },
    });
  }

  /// Records the campaign and files the item that investigates it. Commissioning
  /// an id again changes nothing.
  Future<void> commission(String id, Map<String, dynamic> body) async {
    final Object? objective = body['objective'];
    final Object? app = body['app'];
    final bool isFactory = body['isFactory'] == true;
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
    await _change((record) async {
      final List<Map<String, dynamic>> campaigns = record.objects('campaigns');
      if (campaigns.any((each) => each['id'] == id)) return;
      final String itemId = randomId();
      final String at = now().asServiceTime;
      await store.save({
        'id': itemId,
        'app': app.trim(),
        'message':
            'Campaign, Observe: ${objective.trim()}\n\nInvestigate '
            '${isFactory ? 'the factory' : app.trim()} for this objective '
            'and report ranked opportunities. No code changes.',
        'sentAt': at,
        'platform': 'MCP',
        'hasScreenshot': false,
        'campaignId': id,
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
          'level': 'observe',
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

  /// Also takes up again an investigation whose session was stopped.
  Future<void> resume(String id) async {
    final String itemId = (await _campaign(id)).text('itemId')!;
    await _changeCampaign(
      id,
      (campaign) async =>
          campaign.patched({'pausedAt': null, 'pauseReason': null}),
    );
    final StoredFeedback? item = await store.find(itemId);
    if (item?.statusAt(now()) == FeedbackStatus.stopped) {
      await store.followUp(
        itemId,
        randomId(),
        at: now().asServiceTime,
        text: 'Go on with the investigation.',
      );
    }
  }

  /// Ends it for good. A session at work is asked to stop, and its item is
  /// dropped once it has; with none, the item is dropped now.
  Future<void> stop(String id) async {
    final String itemId = (await _campaign(id)).text('itemId')!;
    await _changeCampaign(
      id,
      (campaign) async => campaign.patched({'stoppedAt': now().asServiceTime}),
    );
    final StoredFeedback? item = await store.find(itemId);
    if (item == null || item.isResolved) return;
    if (item.holdsBay(now())) {
      await store.requestStop(itemId);
    } else {
      await dropIfStopped(itemId);
    }
  }

  /// Resolves the item [itemId] as dropped when its campaign was stopped.
  Future<void> dropIfStopped(String itemId) async {
    final Map<String, dynamic>? campaign = (await _read())
        .objects('campaigns')
        .firstWhereOrNull((each) => each['itemId'] == itemId);
    if (campaign?['stoppedAt'] == null) return;
    await store.resolve(
      itemId,
      'The campaign was stopped.',
      changeSummary: 'Campaign stopped',
      isDropped: true,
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
      final Map<Object?, Map<String, dynamic>> earlier = {
        for (final each in campaign.objects('opportunities'))
          each['title']: each,
      };
      return campaign.patched({
        'learned': learned,
        'opportunities': mergedInRank(checked, earlier),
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
          'filedItemId': earlier[opportunity['title']]?['filedItemId'],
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
    if (kind == null ||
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
                  'confidence are low, medium or high; evidence lists text. '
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
      'evidence': evidence,
    };
  }

  Future<void> dismiss(String id, String opportunityId) =>
      _changeOpportunity(id, opportunityId, (opportunity, campaign) async {
        return opportunity.patched({'dismissedAt': now().asServiceTime});
      });

  /// Files the opportunity as feedback of the user's, once.
  Future<void> file(String id, String opportunityId) =>
      _changeOpportunity(id, opportunityId, (opportunity, campaign) async {
        if (opportunity['filedItemId'] != null) return opportunity;
        final String itemId = randomId();
        final List<String> evidence =
            (opportunity['evidence'] as List<dynamic>? ?? const [])
                .cast<String>();
        await store.save({
          'id': itemId,
          'app': campaign.text('app'),
          'message': [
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
            'Filed by me from the campaign "${campaign.text('objective')}".',
            if (opportunity['kind'] == OpportunityKind.designQuestion.name)
              'This is a design choice: it serves ${opportunity['serves']} '
                  'and strains ${opportunity['strains']}. Ask me before '
                  'building.',
          ].join('\n'),
          'sentAt': now().asServiceTime,
          'platform': 'MCP',
          'hasScreenshot': false,
          if (opportunity['kind'] == OpportunityKind.designQuestion.name)
            'designFirst': true,
        }, firstRound: {});
        return opportunity.patched({'filedItemId': itemId});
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
