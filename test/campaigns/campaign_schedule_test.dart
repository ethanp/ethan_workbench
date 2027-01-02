import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/feedback_service/campaign.dart';

void main() {
  Campaign campaign({
    Set<int> weekdays = CampaignSchedule.everyDay,
    DateTime? lastRunAt,
  }) => Campaign(
    id: 'deep',
    name: 'Deep interfaces',
    words: 'The 10 biggest wins',
    schedule: CampaignSchedule(weekdays: weekdays, minuteOfDay: 6 * 60),
    lastRunAt: lastRunAt,
  );

  test('a time missed while the Mac slept runs late, once', () {
    final DateTime friday = DateTime(2027, 1, 8, 6);
    final Campaign ranTuesday = campaign(lastRunAt: DateTime(2027, 1, 5, 6));
    expect(ranTuesday.dueRun(DateTime(2027, 1, 8, 9)), friday);
    expect(
      ranTuesday.dueRun(DateTime(2027, 1, 8, 5, 59)),
      DateTime(2027, 1, 7, 6),
    );
    expect(
      campaign(lastRunAt: friday).dueRun(DateTime(2027, 1, 8, 23)),
      isNull,
    );
  });

  test('a weekly one runs only on its day, and across the clock change at the '
      'same hour', () {
    final Campaign mondays = campaign(
      weekdays: {DateTime.monday},
      lastRunAt: DateTime(2027, 3, 8, 6),
    );
    expect(mondays.dueRun(DateTime(2027, 3, 15, 5)), isNull);
    expect(mondays.dueRun(DateTime(2027, 3, 15, 6)), DateTime(2027, 3, 15, 6));
  });

  test('a schedule is said in a few words', () {
    String said(Set<int> weekdays) =>
        CampaignSchedule(weekdays: weekdays, minuteOfDay: 365).caption;
    expect(said({1, 2, 3, 4, 5, 6, 7}), 'Every day at 6:05');
    expect(said({1, 2, 3, 4, 5}), 'Weekdays at 6:05');
    expect(said({4, 1}), 'Mon and Thu at 6:05');
    expect(said({1, 3, 6}), 'Mon, Wed and Sat at 6:05');
    expect(said({1}), 'Mondays at 6:05');
  });
}
