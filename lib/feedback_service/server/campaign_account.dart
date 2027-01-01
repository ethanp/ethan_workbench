import '../campaign.dart';
import 'campaign_rounds.dart';
import 'stored_feedback.dart';
import 'stored_json.dart';

/// The short account of a campaign, written from its record by plain code: a
/// figure is measured only when it is a journey run's, and all else is judged.
class CampaignAccount(final CampaignRounds rounds) {
  /// As the apps read them, with `isNew` on what was not there when the
  /// campaign was last opened. Nothing is new before it ever was.
  List<Map<String, dynamic>> get served {
    final List<dynamic>? seen = rounds.campaign['seenAccount'] as List?;
    return [
      for (final line in _lines)
        line.patched({
          'isNew': seen != null && !seen.contains(seenMarkOf(line))
              ? true
              : null,
        }),
    ];
  }

  /// What is kept of each line to tell later whether it was seen.
  List<String> get seenMarks => [for (final line in _lines) seenMarkOf(line)];

  static String seenMarkOf(Map<String, dynamic> line) =>
      '${line['kind']}|${line['text']}';

  List<Map<String, dynamic>> get _opportunities =>
      rounds.campaign.objects('opportunities');

  Iterable<Map<String, dynamic>> get _evaluated =>
      _opportunities.where((each) => each['outcome'] != null);

  List<Map<String, dynamic>> get _lines => [
    if (rounds.isMet)
      _line(AccountLineKind.met, rounds.campaign.object('met')!.text('why')!),
    for (final opportunity in _evaluated) ..._comparisons(opportunity),
    for (final opportunity in _evaluated)
      if (opportunity.object('outcome')!['worked'] == true)
        if (_comparisons(opportunity).isEmpty)
          _line(
            AccountLineKind.judged,
            '${opportunity['title']}: ${_judged(opportunity.object('outcome')!)}',
            opportunity,
          ),
    for (final opportunity in _evaluated)
      if (opportunity.object('outcome')!['worked'] != true)
        _line(
          AccountLineKind.didNotWork,
          '${opportunity['title']}: ${opportunity.object('outcome')!['why']}'
          '${opportunity['revertItemId'] == null ? ' Revert it?' : ''}',
          opportunity,
        ),
    if (_shipped.isNotEmpty)
      _line(
        AccountLineKind.resources,
        'Within their limits before each change to the app landed. The '
        'installed app was not measured.',
      ),
    for (final opportunity in _evaluated)
      if (opportunity.object('outcome')!.text('guide') case final guide?)
        _line(AccountLineKind.guide, guide, opportunity),
    ..._passedOver,
    ..._open,
  ];

  Iterable<Map<String, dynamic>> get _shipped => _opportunities.where(
    (each) => switch (rounds.items[each['filedItemId']]) {
      final StoredFeedback change => change.isResolved && !change.isDropped,
      null => false,
    },
  );

  /// How many changes have shipped.
  int get shippedCount => _shipped.length;

  List<Map<String, dynamic>> _comparisons(Map<String, dynamic> opportunity) => [
    for (final run in opportunity.object('outcome')!.objects('runs'))
      if (rounds.runBefore(run) case final Map<String, dynamic> before)
        _line(AccountLineKind.measured, _compared(before, run), opportunity),
  ];

  static String _compared(
    Map<String, dynamic> before,
    Map<String, dynamic> after,
  ) {
    final String answers = switch ((before['right'], after['right'])) {
      (true, true) => 'right both times',
      (true, _) => 'right before, wrong after',
      (_, true) => 'wrong before, right after',
      _ => 'wrong both times',
    };
    final String actions = before['actions'] == after['actions']
        ? '${after['actions']} actions, as before'
        : '${before['actions']} actions → ${after['actions']}';
    final String journey = '${after['journey']}'.replaceAll('_', ' ');
    return '$journey, ${after['size']}: $actions, $answers';
  }

  static String _judged(Map<String, dynamic> outcome) =>
      '${outcome['before'] ?? ''}'.isEmpty &&
          '${outcome['after'] ?? ''}'.isEmpty
      ? '${outcome['why']}'
      : '${outcome['before']} → ${outcome['after']}';

  Iterable<Map<String, dynamic>> get _passedOver {
    final List<Map<String, dynamic>> notWorth = [
      for (final each in _opportunities)
        if (each['kind'] == OpportunityKind.notWorthDoing.name) each,
    ];
    final List<Map<String, dynamic>> dismissed = [
      for (final each in _opportunities)
        if (each['dismissedAt'] != null) each,
    ];
    return [
      if (notWorth.isNotEmpty)
        _line(
          AccountLineKind.leftOut,
          '${notWorth.length} not worth ${notWorth.length == 1 ? 'its' : 'their'} cost',
          notWorth.first,
        ),
      if (dismissed.isNotEmpty)
        _line(
          AccountLineKind.dismissed,
          '${dismissed.length} by you',
          dismissed.first,
        ),
    ];
  }

  Iterable<Map<String, dynamic>> get _open {
    final List<Map<String, dynamic>> notStarted = [
      if (rounds.ending != null)
        for (final each in _opportunities)
          if (each['kind'] != OpportunityKind.notWorthDoing.name &&
              each['dismissedAt'] == null &&
              each['filedItemId'] == null)
            each,
    ];
    return [
      for (final waiting in rounds.waitingForUser)
        _line(AccountLineKind.waitsForUser, '${waiting['title']}', waiting),
      if (notStarted.isNotEmpty)
        _line(
          AccountLineKind.notStarted,
          '${notStarted.length} it found',
          notStarted.first,
        ),
    ];
  }

  static Map<String, dynamic> _line(
    AccountLineKind kind,
    String text, [
    Map<String, dynamic>? opportunity,
  ]) => {'kind': kind.name, 'text': text, 'opportunityId': ?opportunity?['id']};
}
