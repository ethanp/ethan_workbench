import 'package:collection/collection.dart';

import '../campaign.dart';
import '../session_contract.dart';
import 'feedback_standing.dart';
import 'stored_feedback.dart';
import 'stored_json.dart';

/// The rounds of a campaign as its record and its items have them: which one it
/// is in, what each came to, and when the campaign is over.
///
/// A round is one of its investigating item's: the first begins when it is
/// commissioned, and a follow-up on the resolved item begins another.
class CampaignRounds({
  required final Map<String, dynamic> campaign,

  /// The campaign's own items, by id.
  required final Map<String, StoredFeedback> items,
  required final DateTime now,
}) {
  late final StoredFeedback? investigation = items[campaign['itemId']];

  int get round => investigation?.rounds.length ?? 1;

  bool get isInvestigated => investigation?.isResolved ?? false;

  CampaignLimits get limits =>
      CampaignLimits.fromJson(campaign.object('limits'));

  /// How the campaign ended; null while it goes on. An ending counts only for
  /// the round it was reached in, so another round takes the campaign up again.
  CampaignEnding? get ending {
    final Map<String, dynamic>? ended = campaign.object('ended');
    return ended?['round'] == round
        ? CampaignEnding.values.asNameMap()[ended!['ending']]
        : null;
  }

  /// Whether the round's investigation or an evaluation in it found the
  /// objective met.
  bool get isMet => campaign.object('met')?['round'] == round;

  /// Whether the user said something after this round's investigation, which
  /// only another round can act on.
  bool get hasUnheardNote =>
      campaign.objects('notes').any((note) => note['afterRound'] == round);

  /// The time its sessions were at work. Waiting for the user, for Claude's
  /// limits or for other feedback is no part of it.
  Duration get timeWorked => items.values
      .expand((item) => item.sessionsOfAllRounds)
      .fold(Duration.zero, (sum, session) => sum + _timeWorkedBy(session));

  Duration _timeWorkedBy(FeedbackSession session) {
    if (session.end == 'neverBegan') return Duration.zero;
    final DateTime end = switch (session.endedAt ?? session.stoppedAt) {
      final String at => DateTime.parse(at),
      null => now,
    };
    Duration worked = end.difference(DateTime.parse(session.startedAt));
    final List<Map<String, dynamic>> spans =
        session.progress?.objects('spans') ?? const [];
    for (final (int index, Map<String, dynamic> span) in spans.indexed) {
      if (span['activity'] != 'waiting') continue;
      final DateTime answeredAt = index + 1 < spans.length
          ? DateTime.parse(spans[index + 1].text('at')!)
          : end;
      worked -= answeredAt.difference(DateTime.parse(span.text('at')!));
    }
    return worked.isNegative ? Duration.zero : worked;
  }

  bool get hasTimeLeft => timeWorked < limits.time;

  List<Map<String, dynamic>> changesOf(int round) => [
    for (final opportunity in campaign.objects('opportunities'))
      if (opportunity['round'] == round &&
          items[opportunity['filedItemId']]?.isDropped != true)
        opportunity,
  ];

  /// Whether nothing happens on [item] until the user does something: it asks
  /// them, or is blocked on one that does.
  bool waitsForUser(StoredFeedback item) {
    // One that stopped and was told to go on is about to.
    if (item.isAskingUser ||
        item.statusAt(now).needsUser && unreadFollowUpsIn(item.json).isEmpty) {
      return true;
    }
    final List<String> blockers = item.currentRound.openBlockerIds;
    return blockers.isNotEmpty &&
        blockers.every(
          (id) => switch (items[id]) {
            final StoredFeedback blocker => waitsForUser(blocker),
            null => false,
          },
        );
  }

  Iterable<StoredFeedback> get unresolved =>
      items.values.where((item) => !item.isResolved);

  /// Whether a change of [round] has shipped and its evaluation is over.
  bool _isSettled(Map<String, dynamic> opportunity) =>
      items[opportunity['filedItemId']]?.isResolved == true &&
      items[opportunity['evaluationItemId']]?.isResolved == true;

  bool _hasImproved(int round) => changesOf(round)
      .any((opportunity) => opportunity.object('outcome')?['worked'] == true);

  /// What follows once every change that could be filed is. [hasHeldBack] says
  /// that a design question waits for an earlier one to be answered.
  ({CampaignEnding? ending, bool startsRound}) next({
    required bool hasHeldBack,
  }) {
    const goOn = (ending: null, startsRound: false);
    ({CampaignEnding? ending, bool startsRound}) end(CampaignEnding ending) =>
        (ending: ending, startsRound: false);

    // What waits for the user holds nothing up.
    if (!unresolved.every(waitsForUser)) return goOn;
    if (isMet && !hasUnheardNote) return end(CampaignEnding.met);
    if (!hasTimeLeft) return end(CampaignEnding.limitReached);
    final List<Map<String, dynamic>> changes = changesOf(round);
    if (!hasUnheardNote) {
      if (!changes.any(_isSettled)) {
        // Another look would find what this one did.
        return changes.isNotEmpty || hasHeldBack
            ? goOn
            : end(CampaignEnding.notWorthMore);
      }
      if (round > 1 && !_hasImproved(round) && !_hasImproved(round - 1)) {
        return end(CampaignEnding.notWorking);
      }
    }
    // What the user said to it is their word for the round that hears it.
    if (round >= limits.rounds && !hasUnheardNote) {
      return end(CampaignEnding.limitReached);
    }
    return (ending: null, startsRound: true);
  }

  /// What the user is waited for with, of the opportunities it filed.
  List<Map<String, dynamic>> get waitingForUser => [
    for (final opportunity in campaign.objects('opportunities'))
      if (items[opportunity['filedItemId']] case final StoredFeedback item
          when !item.isResolved && waitsForUser(item))
        opportunity,
  ];

  /// The newest run of the journey and size of [run] that the campaign has from
  /// before it, which is what [run] is compared with.
  Map<String, dynamic>? runBefore(Map<String, dynamic> run) => maxBy(
    [
      for (final opportunity in campaign.objects('opportunities')) ...[
        ...opportunity.objects('runs'),
        ...?opportunity.object('outcome')?.objects('runs'),
      ],
    ].where(
      (earlier) =>
          earlier['journey'] == run['journey'] &&
          earlier['size'] == run['size'] &&
          earlier.text('at')!.compareTo(run.text('at')!) < 0,
    ),
    (earlier) => earlier.text('at')!,
  );
}
