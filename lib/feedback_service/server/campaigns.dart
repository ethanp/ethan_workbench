import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:path/path.dart' as path;

import '../../feedback/feedback_status.dart';
import '../campaign.dart';
import '../random_id.dart';
import '../session_contract.dart';
import 'campaign_account.dart';
import 'campaign_rounds.dart';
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
  static const _maxBriefLength = 6000;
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
    final bool hasRounds = campaign['level'] == CampaignLevel.campaign.name;
    final rounds = CampaignRounds(
      campaign: campaign,
      items: stepItems,
      now: now(),
    );
    final account = CampaignAccount(rounds);
    // What an ended campaign still waits for the user with is listed in its
    // account, and goes on when they answer.
    final bool isOver = hasRounds
        ? rounds.ending != null && unresolved.every(rounds.waitsForUser)
        : unresolved.isEmpty;
    final CampaignState state = campaign['stoppedAt'] != null
        ? CampaignState.stopped
        : isOver
        ? CampaignState.done
        : campaign['pausedAt'] != null
        ? CampaignState.paused
        : CampaignState.running;
    final StoredFeedback? working = unresolved.firstWhereOrNull(
      (item) => item.holdsBay(now()) && !item.isAskingUser,
    );
    return campaign.patched({
      'state': state.name,
      'workingStep': working?.campaignStep!.name,
      'tokens': stepItems.values.fold<int>(
        0,
        (tokens, item) => tokens + item.tokensUsed,
      ),
      'rounds': rounds.round,
      'isWaitingForUser':
          unresolved.isNotEmpty && unresolved.every(rounds.waitsForUser)
          ? true
          : null,
      if (hasRounds) ...{
        'ending': rounds.ending?.name,
        'limits': rounds.limits.toJson(),
        'minutesWorked': rounds.timeWorked.inMinutes,
        'shippedCount': account.shippedCount,
        'account': account.served,
      },
      'seenAccount': null,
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
    if (change.isDropped ||
        // The user turned an idle cycle's change down when it asked.
        change.platform == idleCyclePlatform &&
            change.isResolved &&
            change.currentRound.result?['shippedAt'] == null) {
      return OpportunityProgress.dropped;
    }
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
    final bool isIdleCycle = body['isIdleCycle'] == true;
    final Object brief = body['brief'] ?? '';
    final CampaignLevel? level = CampaignLevel.values
        .asNameMap()[body['level'] ?? 'observe'];
    if (objective is! String ||
        objective.trim().isEmpty ||
        objective.length > _maxObjectiveLength ||
        app is! String ||
        app.trim().isEmpty ||
        brief is! String ||
        brief.length > _maxBriefLength) {
      throw const FeedbackRefusal(
        400,
        'A campaign needs an app and an objective of at most '
        '$_maxObjectiveLength characters, and a brief at most '
        '$_maxBriefLength',
      );
    }
    if (neverImprovesItself(app)) {
      throw const FeedbackRefusal(
        400,
        'Viant and Tagger never improve themselves: no campaign may be about '
        'them',
      );
    }
    if (isIdleCycle && level != CampaignLevel.improve) {
      throw const FeedbackRefusal(400, 'An idle cycle is at level improve');
    }
    if (level == null ||
        level.isShipping &&
            !isIdleCycle &&
            !canImprove(app: app.trim(), isFactory: isFactory)) {
      throw const FeedbackRefusal(
        400,
        'Only on Workbench or the factory can a campaign ship changes',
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
            '${isIdleCycle ? '' : 'Campaign, ${level.said}: '}'
            '${objective.trim()}\n\n'
            'Investigate ${isFactory ? 'the factory' : app.trim()} for this '
            'objective and report ranked opportunities. No code changes.'
            '${brief.isEmpty ? '' : '\n\n$brief'}',
        'sentAt': at,
        'platform': isIdleCycle ? idleCyclePlatform : 'MCP',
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
          if (isIdleCycle) 'isIdleCycle': true,
          if (level == CampaignLevel.campaign)
            'limits': const CampaignLimits().toJson(),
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
      'isHeldForMac': null,
    }),
  );

  /// Pauses it until [resume] and stops its session at work, which then goes on
  /// where it was. One asking the user something, or shipped, is left be. Does
  /// nothing to a campaign that is paused already.
  Future<void> holdForMac(String id, String reason) async {
    if ((await _campaign(id))['pausedAt'] != null) return;
    await _changeCampaign(
      id,
      (campaign) async => campaign.patched({
        'pausedAt': now().asServiceTime,
        'pauseReason': reason,
        'isHeldForMac': true,
      }),
    );
    for (final item in await _unresolvedItems(id)) {
      if (item.holdsBay(now()) &&
          !item.isAskingUser &&
          item.currentRound.shipment == null &&
          item.openSession?.stopRequestedAt == null) {
        await store.requestHold(item.id);
      }
    }
  }

  /// Whether [item]'s session is stopped only because the Mac is not free.
  Future<bool> isHeldForMac(StoredFeedback item) async =>
      item.campaignId != null &&
      (await _campaign(item.campaignId!))['isHeldForMac'] == true;

  /// Also takes up again any step whose session was stopped, and files what
  /// waited for the campaign to go on.
  Future<void> resume(String id) async {
    await _changeCampaign(
      id,
      (campaign) async => campaign.patched({
        'pausedAt': null,
        'pauseReason': null,
        'isHeldForMac': null,
      }),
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
  /// of a change that was dropped. A [CampaignLevel.campaign] then also starts
  /// its next round, or ends. Safe to call again.
  Future<void> advance(String id) async {
    await _change((record) async {
      final List<Map<String, dynamic>> campaigns = record.objects('campaigns');
      final int index = campaigns.indexWhere((each) => each['id'] == id);
      if (index < 0) return;
      final Map<String, dynamic> campaign = campaigns[index];
      final CampaignLevel level = CampaignLevel.values.byName(
        campaign.text('level') ?? CampaignLevel.observe.name,
      );
      if (!level.isShipping) return;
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
      final bool hasRounds = level == CampaignLevel.campaign;
      final bool isIdleCycle = campaign['isIdleCycle'] == true;
      // However its one change ended, an idle cycle files no other.
      if (isIdleCycle &&
          opportunities.any((each) => byId[each['filedItemId']] != null)) {
        return;
      }
      CampaignRounds roundsOf(Map<String, dynamic> campaign) => CampaignRounds(
        campaign: campaign,
        items: {
          for (final item in byId.values)
            if (item.campaignId == id) item.id: item,
        },
        now: now(),
      );
      final CampaignRounds rounds = roundsOf(campaign);
      if (hasRounds && (rounds.investigation?.isDropped ?? false)) {
        // Turned down by the user, so there is nothing to go on from.
        record['campaigns'] = [...campaigns]
          ..[index] = campaign.patched({
            'stoppedAt': campaign['stoppedAt'] ?? now().asServiceTime,
          });
        return;
      }
      if (!rounds.isInvestigated ||
          hasRounds && rounds.ending != null ||
          campaign['pausedAt'] != null ||
          campaign['stoppedAt'] != null) {
        return;
      }
      final List<Map<String, dynamic>> underWay = [
        for (final opportunity in opportunities)
          if (byId[opportunity['filedItemId']] case final StoredFeedback item
              when !item.isResolved &&
                  !(hasRounds && rounds.waitsForUser(item)))
            opportunity,
      ];
      int changes = underWay.length;
      // One waiting for the user is under way too: they get one at a time.
      int designs = opportunities
          .where(
            (each) =>
                each['kind'] == OpportunityKind.designQuestion.name &&
                byId[each['filedItemId']]?.isResolved == false,
          )
          .length;
      int leftInRound = !hasRounds
          ? opportunities.length
          : rounds.isMet || !rounds.hasTimeLeft || rounds.hasUnheardNote
          ? 0
          : _changesPerRound - rounds.changesOf(rounds.round).length;
      bool hasHeldBack = false;
      final Set<String> taken = _takenFingerprints(record, items, campaign);
      for (final (int at, Map<String, dynamic> opportunity)
          in opportunities.indexed) {
        if (changes >= (isIdleCycle ? 1 : _maxChangesUnderWay) ||
            leftInRound <= 0) {
          break;
        }
        final bool isDesign =
            opportunity['kind'] == OpportunityKind.designQuestion.name;
        if (opportunity['kind'] == OpportunityKind.notWorthDoing.name ||
            opportunity['dismissedAt'] != null ||
            opportunity['filedItemId'] != null ||
            taken.contains(_fingerprint(opportunity['title'] as String))) {
          continue;
        }
        // Left on the campaign's page for the user to file: drawing designs
        // nobody asked for is not worth its tokens.
        if (isIdleCycle &&
            opportunity['approval'] == OpportunityApproval.design.name) {
          continue;
        }
        if (isDesign && designs >= _maxDesignsUnderWay) {
          hasHeldBack = true;
          continue;
        }
        taken.add(_fingerprint(opportunity['title'] as String));
        opportunities[at] = (await _fileChange(
          campaign,
          opportunity,
          items,
        )).patched({if (hasRounds) 'round': rounds.round});
        changes += 1;
        leftInRound -= 1;
        if (isDesign) designs += 1;
      }
      Map<String, dynamic> advanced = campaign.patched({
        'opportunities': opportunities,
      });
      if (hasRounds) {
        for (final item in await store.all()) {
          byId[item.id] = item;
        }
        advanced = await _endOrStartRound(
          advanced,
          roundsOf(advanced),
          hasHeldBack: hasHeldBack,
        );
      }
      record['campaigns'] = [...campaigns]..[index] = advanced;
    });
  }

  /// The most changes one round builds before it is investigated again.
  static const _changesPerRound = 3;

  Future<Map<String, dynamic>> _endOrStartRound(
    Map<String, dynamic> campaign,
    CampaignRounds rounds, {
    required bool hasHeldBack,
  }) async {
    final String itemId = campaign.text('itemId')!;
    final String at = now().asServiceTime;
    final next = rounds.next(hasHeldBack: hasHeldBack);
    if (next.startsRound) {
      await store.followUp(
        itemId,
        randomId(),
        at: at,
        text:
            'Round ${rounds.round + 1} of the campaign. Read what became of '
            'the changes so far, and investigate again.',
      );
      return campaign;
    }
    final CampaignEnding? ending = next.ending;
    if (ending == null) return campaign;
    await store.summarizeResult(
      itemId,
      changeSummary: _shortened(
        'Campaign over, ${ending.said.toLowerCase()}: '
        '${campaign.text('objective')}',
      ),
      at: at,
    );
    return campaign.patched({
      'ended': {'round': rounds.round, 'at': at, 'ending': ending.name},
    });
  }

  /// What the user says to it. A session at work on the investigation reads it;
  /// a finished campaign takes another round on it. Between, a
  /// [CampaignLevel.campaign] keeps it for its next step, and starts another
  /// round on it rather than end.
  Future<void> note(String id, String messageId, String text) async {
    bool isForNextStep = false;
    await _changeCampaign(id, (campaign) async {
      if (campaign.objects('notes').any((note) => note['id'] == messageId)) {
        isForNextStep = true;
        return campaign;
      }
      final rounds = CampaignRounds(
        campaign: campaign,
        items: await _itemsOf(id),
        now: now(),
      );
      isForNextStep =
          campaign['level'] == CampaignLevel.campaign.name &&
          rounds.isInvestigated &&
          rounds.ending == null;
      return campaign.patched({
        'notes': [
          ...campaign.objects('notes'),
          {
            'id': messageId,
            'at': now().asServiceTime,
            'text': text,
            if (isForNextStep) 'afterRound': rounds.round,
          },
        ],
      });
    });
    if (isForNextStep) return advance(id);
    final Map<String, dynamic> campaign = await _campaign(id);
    await store.followUp(
      campaign.text('itemId')!,
      messageId,
      at: now().asServiceTime,
      text: text,
    );
  }

  Future<Map<String, StoredFeedback>> _itemsOf(String campaignId) async => {
    for (final item in await store.all())
      if (item.campaignId == campaignId) item.id: item,
  };

  /// One that ended for want of rounds or hours goes on when it now has both.
  Future<void> setLimits(String id, Map<String, dynamic> body) async {
    bool isWithin(Object? count, int most) =>
        count is int && count >= 1 && count <= most;
    if (!isWithin(body['rounds'], _maxRounds) ||
        !isWithin(body['hours'], _maxHours)) {
      throw const FeedbackRefusal(
        400,
        'rounds must be 1 to $_maxRounds and hours 1 to $_maxHours',
      );
    }
    await _changeCampaign(id, (campaign) async {
      if (campaign['level'] != CampaignLevel.campaign.name) {
        throw const FeedbackRefusal(409, 'It has no rounds or hours to limit');
      }
      return campaign.patched({
        'limits': CampaignLimits(
          rounds: body['rounds'] as int,
          hours: body['hours'] as int,
        ).toJson(),
        if (campaign.object('ended')?['ending'] ==
            CampaignEnding.limitReached.name)
          'ended': null,
      });
    });
    await advance(id);
  }

  static const _maxRounds = 20;
  static const _maxHours = 100;

  /// The user has the campaign open, and so has seen its account as it is.
  Future<void> noteSeen(String id) => _changeCampaign(
    id,
    (campaign) async => campaign.patched({
      'seenAccount': CampaignAccount(
        CampaignRounds(
          campaign: campaign,
          items: await _itemsOf(id),
          now: now(),
        ),
      ).seenMarks,
    }),
  );

  /// How often a step whose session ended too soon is taken up again by itself.
  static const _maxRetries = 2;

  /// Call when the session on [itemId] stopped or asks the user something.
  /// A [CampaignLevel.campaign] takes a step that ended too soon up again, and
  /// goes on with what does not wait for the user.
  Future<void> followStep(String itemId) async {
    final StoredFeedback? item = await store.find(itemId);
    if (item?.campaignId == null || item!.isResolved) return;
    final String id = item.campaignId!;
    final Map<String, dynamic> campaign = await _campaign(id);
    if (campaign['level'] != CampaignLevel.campaign.name ||
        campaign['stoppedAt'] != null ||
        campaign['pausedAt'] != null) {
      return;
    }
    final FeedbackSession? session = item.currentRound.sessions.lastOrNull;
    final bool endedTooSoon =
        item.statusAt(now()) == FeedbackStatus.stopped &&
        session?.stopRequestedAt == null;
    final int retries = campaign.object('retries')?[itemId] as int? ?? 0;
    if (endedTooSoon && retries < _maxRetries) {
      await _changeCampaign(
        id,
        (campaign) async => campaign.patched({
          'retries': {...?campaign.object('retries'), itemId: retries + 1},
        }),
      );
      await store.followUp(
        itemId,
        randomId(),
        at: now().asServiceTime,
        text: 'The session ended before the step did. Go on with it.',
      );
      return;
    }
    await advance(id);
  }

  /// Takes up whatever a service that went down left half done.
  Future<void> advanceAll() async {
    for (final campaign in (await _read()).objects('campaigns')) {
      if (campaign['level'] == CampaignLevel.campaign.name) {
        await advance(campaign.text('id')!);
      }
    }
  }

  /// Why [item], a campaign's, may not be resolved yet; null when it may. What
  /// it found is what the campaign goes on from.
  Future<String?> resolveHold(StoredFeedback item) async {
    final Map<String, dynamic> campaign = await _campaign(item.campaignId!);
    if (campaign['level'] != CampaignLevel.campaign.name) return null;
    return switch (item.campaignStep!) {
      CampaignStep.investigate
          when campaign['reportedRound'] != item.rounds.length =>
        'Call report_opportunities for this round first',
      CampaignStep.evaluate
          when !campaign
              .objects('opportunities')
              .any(
                (each) =>
                    each['evaluationItemId'] == item.id &&
                    each['outcome'] != null,
              ) =>
        'Call report_outcome first',
      _ => null,
    };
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
    List<StoredFeedback> items,
  ) async {
    // Filed before a service that went down could record it: taken up as it is.
    String idOf(CampaignStep step) =>
        items
            .firstWhereOrNull(
              (item) =>
                  item.json['opportunityId'] == opportunity['id'] &&
                  item.campaignStep == step,
            )
            ?.id ??
        randomId();
    final bool isIdleCycle = campaign['isIdleCycle'] == true;
    final String changeId = idOf(CampaignStep.change);
    final String at = now().asServiceTime;
    await store.save({
      ..._itemOf(campaign, opportunity, changeId, at),
      'message': _changeMessage(campaign, opportunity),
      'campaignStep': CampaignStep.change.name,
      if (opportunity['approval'] == OpportunityApproval.design.name)
        'designFirst': true,
      if (isIdleCycle ||
          opportunity['approval'] == OpportunityApproval.question.name)
        'asksFirst': true,
    }, firstRound: {});
    // The daemon reads an idle cycle's figure again a week later, which takes
    // no session.
    if (isIdleCycle) return opportunity.patched({'filedItemId': changeId});
    final String evaluationId = idOf(CampaignStep.evaluate);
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
    'platform': campaign['isIdleCycle'] == true ? idleCyclePlatform : 'MCP',
    'hasScreenshot': false,
    'campaignId': campaign['id'],
    'opportunityId': opportunity['id'],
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
      if (campaign['isIdleCycle'] == true)
        'Ask me before you ship it: a dialog with what changed and the figure '
            'before and after, and pictures when it shows on screen. If I say '
            'no, ship nothing and resolve it saying so.',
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
    final Object? guide = body['guide'];
    final String? met = _checkedMet(body);
    final List<Map<String, dynamic>> runs = _checkedRuns(body['runs']);
    if (worked is! bool ||
        why is! String ||
        why.trim().isEmpty ||
        before is! String ||
        after is! String ||
        guide is! String? ||
        [
          why,
          before,
          after,
          guide ?? '',
        ].any((text) => text.length > _maxTextLength)) {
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
          'guide': ?guide,
          if (runs.isNotEmpty) 'runs': runs,
        },
      }),
    );
    if (met != null) await _noteMet(id, met);
  }

  /// Why the objective is met, when [body] says that it is.
  static String? _checkedMet(Map<String, dynamic> body) {
    final Object? met = body['objectiveMet'];
    if (met == null) return null;
    if (met is! String || met.trim().isEmpty || met.length > _maxTextLength) {
      throw const FeedbackRefusal(
        400,
        'objectiveMet must say which journeys show it',
      );
    }
    return met.trim();
  }

  Future<void> _noteMet(String id, String why) => _changeCampaign(
    id,
    (campaign) async => campaign.patched({
      'met': {
        'round': CampaignRounds(
          campaign: campaign,
          items: await _itemsOf(id),
          now: now(),
        ).round,
        'why': why,
      },
    }),
  );

  /// The journey runs of a report, with the fields that are kept of each.
  static List<Map<String, dynamic>> _checkedRuns(Object? runs) {
    if (runs == null) return const [];
    bool isRun(Object? run) =>
        run is Map<String, dynamic> &&
        run['journey'] is String &&
        run['size'] is String &&
        DateTime.tryParse('${run['at']}') != null &&
        run['right'] is bool &&
        const [
          'actions',
          'screens',
          'estimatedPersonSeconds',
        ].every((count) => run[count] is int);
    if (runs is! List || !runs.every(isRun)) {
      throw const FeedbackRefusal(
        400,
        'runs must be what journey runs recorded in run.json',
      );
    }
    return [
      for (final run in runs.cast<Map<String, dynamic>>())
        {
          for (final field in JourneyRun.keptFields)
            if (run[field] != null) field: run[field],
        },
    ];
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
    return _shortened(caption);
  }

  /// As much of [caption] as a change summary may hold.
  static String _shortened(String caption) =>
      caption.length <= 90 ? caption : '${caption.substring(0, 87)}...';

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
    final String? met = _checkedMet(body);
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
        'reportedRound': (await store.find(campaign.text('itemId')!))
            ?.rounds
            .length,
        'opportunities': [
          ...mergedInRank(checked, earlier),
          for (final each in earlier.values)
            if ((each['filedItemId'] != null ||
                    each['dismissedAt'] != null ||
                    campaign['level'] == CampaignLevel.campaign.name &&
                        each['kind'] == OpportunityKind.notWorthDoing.name) &&
                !reportedTitles.contains(each['title']))
              each,
        ],
      });
    });
    if (met != null) await _noteMet(id, met);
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
            'round',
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
      if (opportunity['runs'] != null)
        'runs': _checkedRuns(opportunity['runs']),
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
