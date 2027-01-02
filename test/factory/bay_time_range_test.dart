import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/factory/factory_timeline.dart';
import 'package:workbench/factory/session_bays/bay_time_buckets.dart';
import 'package:workbench/factory/session_bays/bay_time_range.dart';

void main() {
  final DateTime now = DateTime(2026, 3, 18, 14);
  BayTimeRange hoursAgo(int from, int to) => BayTimeRange(
    from: now.subtract(Duration(hours: from)),
    to: now.subtract(Duration(hours: to)),
  );

  test('the rail covers several times what shows, and nothing outside the '
      'record', () {
    final BayTimeRange limits = hoursAgo(1000, 0);
    for (final shown in [
      hoursAgo(3, 0),
      hoursAgo(500, 490),
      hoursAgo(1000, 999),
      hoursAgo(900, 0),
      limits,
    ]) {
      final BayTimeRange rail = shown.railWithin(limits);
      expect(rail.contains(shown), isTrue);
      expect(limits.contains(rail), isTrue);
    }
    expect(hoursAgo(3, 0).railWithin(limits), hoursAgo(24, 0));
    expect(hoursAgo(506, 494).railWithin(limits), hoursAgo(536, 464));
    expect(hoursAgo(3, 0).railWithin(hoursAgo(5, 0)), hoursAgo(5, 0));
  });

  test('a stretch set by hand goes on with now only when it reached it', () {
    final BayTimeRange limits = hoursAgo(100, 0);
    final later = BayTimeRange(
      from: limits.from,
      to: now.add(const Duration(hours: 1)),
    );
    expect(
      HandSetTime.of(hoursAgo(5, 0), now: now).within(later),
      BayTimeRange(from: now.subtract(const Duration(hours: 4)), to: later.to),
    );
    expect(
      HandSetTime.of(hoursAgo(5, 2), now: now).within(later),
      hoursAgo(5, 2),
    );
  });

  test('rows of totals follow the calendar and leave no gap', () {
    for (final (hours, rowLength) in [
      (72, BucketLength.sixHours),
      (24 * 7, BucketLength.day),
      (24 * 30, BucketLength.day),
      (24 * 90, BucketLength.week),
      (24 * 365, BucketLength.month),
    ]) {
      final BayTimeRange shown = hoursAgo(hours, 0);
      expect(BucketLength.fitting(shown), rowLength);
      final List<BayTimeRange> rows = rowLength.covering(shown);
      expect(rows.first.from.isAfter(shown.from), isFalse);
      expect(rows.last.to.isBefore(shown.to), isFalse);
      for (int index = 1; index < rows.length; index++) {
        expect(rows[index].from, rows[index - 1].to);
      }
    }
    // Across the hour that daylight saving skips, where there is one.
    final List<BayTimeRange> days = BucketLength.day.covering(
      BayTimeRange(from: DateTime(2026, 3, 6), to: DateTime(2026, 3, 11)),
    );
    expect([for (final day in days) day.from.day], [6, 7, 8, 9, 10]);
    expect({for (final day in days) day.from.hour}, {0});
  });

  test('a session over several rows is counted in each for its part', () {
    final session = TimelineBar(
      items: const [],
      startedAt: now.subtract(const Duration(hours: 5)),
      until: now.subtract(const Duration(hours: 2)),
      isOngoing: false,
      expectedBy: null,
      testRuns: const [],
    );
    final busy = BusyTime.of(
      [session],
      [hoursAgo(8, 6), hoursAgo(6, 4), hoursAgo(4, 2), hoursAgo(2, 0)],
    );
    expect(
      [
        for (int row = 0; row < 4; row++)
          [for (final app in busy.byAppIn(row)) app.value.inHours],
      ],
      [
        <int>[],
        [1],
        [2],
        <int>[],
      ],
    );
  });
}
