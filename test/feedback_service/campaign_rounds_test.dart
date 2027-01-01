import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/feedback_service/campaign.dart';
import 'package:workbench/feedback_service/server/campaign_rounds.dart';
import 'package:workbench/feedback_service/server/stored_feedback.dart';

void main() {
  /// A campaign whose one change, shipped and evaluated, had a session from
  /// 08:00 to 18:00 that asked the user something from 09:00 to [answeredAt].
  CampaignRounds afterTenHours({required String answeredAt}) {
    Map<String, dynamic> resolved(List<Map<String, dynamic>> sessions) => {
      'rounds': [
        {
          'sessions': sessions,
          'result': {'at': '2027-01-01T18:00:00.000Z'},
        },
      ],
    };
    return CampaignRounds(
      campaign: {
        'itemId': 'investigation',
        'opportunities': [
          {
            'round': 1,
            'filedItemId': 'change',
            'evaluationItemId': 'evaluation',
            'outcome': {'worked': true},
          },
        ],
      },
      items: {
        'investigation': StoredFeedback(resolved([])),
        'evaluation': StoredFeedback(resolved([])),
        'change': StoredFeedback(
          resolved([
            {
              'startedAt': '2027-01-01T08:00:00.000Z',
              'endedAt': '2027-01-01T18:00:00.000Z',
              'end': 'shipped',
              'progress': {
                'spans': [
                  {'at': '2027-01-01T08:00:00.000Z', 'activity': 'changing'},
                  {'at': '2027-01-01T09:00:00.000Z', 'activity': 'waiting'},
                  {'at': answeredAt, 'activity': 'changing'},
                ],
              },
            },
          ]),
        ),
      },
      now: DateTime.utc(2027, 1, 2),
    );
  }

  test('a campaign ends after its hours of work', () {
    final rounds = afterTenHours(answeredAt: '2027-01-01T10:00:00.000Z');
    expect(rounds.timeWorked, const Duration(hours: 9));
    expect(rounds.next(hasHeldBack: false).ending, CampaignEnding.limitReached);
  });

  test('hours spent waiting for me do not count', () {
    final rounds = afterTenHours(answeredAt: '2027-01-01T15:00:00.000Z');
    expect(rounds.timeWorked, const Duration(hours: 4));
    expect(rounds.next(hasHeldBack: false).startsRound, isTrue);
  });
}
