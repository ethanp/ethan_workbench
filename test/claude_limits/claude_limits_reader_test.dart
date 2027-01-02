import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/claude_limits/claude_limits_reader.dart';
import 'package:workbench/claude_limits/claude_plan_limits.dart';

/// Read on January 10: two days into the week that ends on January 15.
const _usage = '''You are currently using your subscription

Current session: 15% used · 2h 6m of 5h · resets Jan 8 at 2:30pm (America/Chicago)
Current week (all models): 2% used · day 3 of 7 · resets Jan 15 at 10am (America/Chicago)
Current week (Fable): 0% used · resets Jan 15 at 10am (America/Chicago)''';

void main() {
  test('a reading holds for 15 minutes, outlives the daemon, and says when '
      'there is no room', () async {
    final Directory folder = Directory.systemTemp.createTempSync('limits_');
    addTearDown(() => folder.deleteSync(recursive: true));
    final now = DateTime(2027, 1, 10, 10);
    var usage = _usage;
    var reads = 0;
    ClaudeLimitsReader reader() => ClaudeLimitsReader(
      stateFile: File('${folder.path}/claude_limits.json'),
      readUsage: () async {
        reads++;
        return usage;
      },
    );
    final ClaudeLimitsReader first = reader();
    expect(first.holdReason(now), contains('could not be read'));
    await first.refresh(now);
    expect(first.holdReason(now), isNull);

    final ClaudeLimitsReader restarted = reader();
    await restarted.refresh(now.add(const Duration(minutes: 14)));
    expect(reads, 1);
    usage = _usage.replaceFirst('session: 15%', 'session: 50%');
    final DateTime later = now.add(const Duration(minutes: 15));
    await restarted.refresh(later);
    expect(restarted.holdReason(later), contains('5-hour limit is 50%'));
    usage = 'Not signed in';
    final DateTime muchLater = later.add(const Duration(minutes: 15));
    await restarted.refresh(muchLater);
    expect(restarted.holdReason(muchLater), contains('could not be read'));
  });

  test('a week reset without a date, and one past the new year, are read as '
      'still to come, however the day of the week is said', () {
    final DateTime now = DateTime(2026, 12, 30, 9);
    DateTime? resetsAt(String when, {String day = ''}) =>
        ClaudePlanLimits.parse(
          'Current session: 0% used\n'
          'Current week (all models): 1% used$day · resets $when '
          '(America/Chicago)',
          now: now,
        )?.weeklyResetsAt;
    expect(resetsAt('10am'), DateTime(2026, 12, 30, 10));
    expect(
      resetsAt('Jan 2 at 12:15pm', day: ' · day 4 of 7'),
      DateTime(2027, 1, 2, 12, 15),
    );
    expect(resetsAt('Dec 31 at 12am'), DateTime(2026, 12, 31));
  });
}
