import 'package:clock/clock.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:workbench/line_age/line_age_report.dart';
import 'package:flutter_test/flutter_test.dart';

/// A test whose timeline ends in September 2026, whatever the calendar says.
void _testInSeptember2026(String description, void Function() body) => test(
  description,
  () => withClock(Clock.fixed(DateTime(2026, 9, 15)), body),
);

void main() {
  test('short month name drops the year from YYYY-MM', () {
    final february = _month('2021-02');
    expect(february.year, 2021);
    expect(february.monthNumber, 2);
    expect(february.shortMonthName, 'Feb');
  });

  test('malformed month key keeps the raw label', () {
    final malformed = _month('sometime');
    expect(malformed.year, isNull);
    expect(malformed.shortMonthName, 'sometime');
  });

  _testInSeptember2026(
    'timeline months fill empty slots through the current month',
    () {
      expect(_report([]).timelineMonths, isEmpty);

      final filled = _report(['2026-01', '2026-04']);
      final keys = filled.timelineMonths.map((month) => month.month).toList();
      expect(keys.first, '2026-01');
      expect(keys, containsAll(['2026-02', '2026-03', '2026-04']));
      expect(keys.last, '2026-09');
      expect(filled.timelineMonths[0].isEmpty, isFalse);
      expect(filled.timelineMonths[1].isEmpty, isTrue);
      expect(filled.timelineMonths[2].isEmpty, isTrue);
      expect(filled.timelineMonths[3].isEmpty, isFalse);
    },
  );

  test('timeline months wrap across a year boundary', () {
    expect(LineAgeMonth.keysFromTo('2025-11', '2026-02'), [
      '2025-11',
      '2025-12',
      '2026-01',
      '2026-02',
    ]);
  });

  _testInSeptember2026(
    'year bands group contiguous timeline months including empty slots',
    () {
      expect(_report([]).yearBands, isEmpty);

      final singleYear = _report(['2026-01', '2026-08']);
      expect(singleYear.yearBands, hasLength(1));
      expect(singleYear.yearBands.single.year, 2026);
      expect(singleYear.yearBands.single.firstMonthIndex, 0);
      expect(
        singleYear.yearBands.single.lastMonthIndex,
        LineAgeMonth.keysFromTo('2026-01', '2026-09').length - 1,
      );

      final multiYear = _report([
        '2021-02',
        '2021-04',
        '2022-01',
        '2026-07',
        '2026-08',
      ]);
      expect(multiYear.yearBands.map((band) => band.year), [
        2021,
        2022,
        2023,
        2024,
        2025,
        2026,
      ]);
      expect(multiYear.yearBands[0].firstMonthIndex, 0);
      expect(multiYear.yearBands[0].lastMonthIndex, 10);
      expect(multiYear.yearBands[1].firstMonthIndex, 11);
      expect(multiYear.yearBands[1].lastMonthIndex, 22);
      expect(multiYear.yearBands[5].firstMonthIndex, 59);
      expect(
        multiYear.yearBands[5].lastMonthIndex,
        LineAgeMonth.keysFromTo('2021-02', '2026-09').length - 1,
      );
    },
  );
}

LineAgeMonth _month(String month) =>
    LineAgeMonth(month: month, totalLines: 1, segments: const []);

LineAgeReport _report(List<String> months) => LineAgeReport(
  repoName: 'test',
  months: months.mapL(_month),
  totalLinesByFile: const {},
  totalLines: months.length,
  fileCount: 1,
);
