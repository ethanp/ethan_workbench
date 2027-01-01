import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/dashboard/dashboard_report.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/self_improvement/improvement_figures.dart';
import 'package:workbench/self_improvement/self_improvement.dart';
import 'package:workbench/self_improvement/self_improvement_status.dart';

const _usage = '''You are currently using your subscription

Current session: 15% used · 2h 6m of 5h · resets Jan 8 at 2:30pm (America/Chicago)
Current week (all models): 2% used · resets Jan 15 at 10am (America/Chicago)
Current week (Fable): 0% used · resets Jan 15 at 10am (America/Chicago)''';

/// Two days into the week that ends Jan 15.
final _start = DateTime(2027, 1, 10, 10);

void main() {
  late Directory folder;
  late List<ReceivedFeedback> feedback;
  late List<({String id, String app, String message})> filed;
  late String usage;
  late int usageReads;
  String? macReason;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('self_improvement');
    feedback = [];
    filed = [];
    usage = _usage;
    usageReads = 0;
    macReason = null;
    // `books` has the longer files and `workouts` the literal styles.
    for (final (file, source) in [
      ('books/lib/shelf.dart', 'int a;\n' * 700),
      ('workouts/lib/timer.dart', 'final gap = SizedBox(height: 8);\n'),
      ('viant/lib/gallery.dart', 'final gap = SizedBox(height: 8);\n' * 9),
    ]) {
      File(path.join(folder.path, file))
        ..createSync(recursive: true)
        ..writeAsStringSync(source);
    }
  });
  tearDown(() => folder.deleteSync(recursive: true));

  SelfImprovement improvement() => SelfImprovement(
    stateFile: File(path.join(folder.path, 'state.json')),
    figures: ImprovementFigures(
      listApps: () async => ['books', 'workouts', 'viant'],
      flutterRoot: folder.path,
      readSeries: (_) async => const <MeasureSeries>[],
      readTestRuns: (_) async => const [],
      listTrackedFiles: (appFolder) async => [
        for (final entry in Directory(
          appFolder,
        ).listSync(recursive: true).whereType<File>())
          path.relative(entry.path, from: appFolder),
      ],
    ),
    fetchFeedback: () async => feedback,
    fileFeedback:
        ({required id, required app, required message, required sentAt}) async {
          filed.add((id: id, app: app, message: message));
          feedback.add(_item(id, FeedbackStatus.working));
        },
    readUsage: () async {
      usageReads++;
      return usage;
    },
    reasonMacIsNotFree: () async => macReason,
  );

  /// Resolves the newest filed item, shipped or not.
  void resolveNewest(DateTime at, {required bool hasShipped}) {
    final int index = feedback.indexWhere((item) => item.id == filed.last.id);
    feedback[index] = _item(
      filed.last.id,
      FeedbackStatus.resolved,
      resolvedAt: at,
      shippedAt: hasShipped ? at : null,
    );
  }

  test('off, it reads no limits and files nothing', () async {
    await improvement().tick(_start);
    expect(filed, isEmpty);
    expect(usageReads, 0);
  });

  test('on and all clear, it files one pass and no second while that is '
      'under way', () async {
    final passes = improvement()..switchTo(isOn: true, now: _start);
    await passes.tick(_start);
    await passes.tick(_start.add(const Duration(days: 3)));
    expect(filed.single.app, 'books');
    expect(filed.single.message, contains('files over 600 lines is 1.0'));
    expect(filed.single.message, contains('Ask me before shipping'));
    expect(passes.status.holdingBack, 'A pass is under way.');
    expect(improvement().status.passes.single.feedbackId, filed.single.id);
  });

  test('your waiting feedback, a busy Mac and short or unreadable limits each '
      'hold it back', () async {
    Future<String?> holdingBack() async {
      final passes = improvement()..switchTo(isOn: true, now: _start);
      await passes.tick(_start);
      expect(filed, isEmpty);
      File(path.join(folder.path, 'state.json')).deleteSync();
      return passes.status.holdingBack;
    }

    feedback = [_item('mine', FeedbackStatus.waiting)];
    expect(await holdingBack(), contains('Your feedback goes first'));
    expect(usageReads, 0);
    feedback = [];
    macReason = 'The Mac is not on mains power.';
    expect(await holdingBack(), macReason);
    macReason = null;
    usage = _usage.replaceFirst('models): 2%', 'models): 60%');
    expect(await holdingBack(), contains('weekly use (60%)'));
    usage = _usage.replaceFirst('session: 15%', 'session: 50%');
    expect(await holdingBack(), contains('5-hour limit is 50% used'));
    usage = 'Not signed in';
    expect(await holdingBack(), contains('could not be read'));
  });

  test('the next day it takes another area, and never counts the looks of an '
      'app that is not captured', () async {
    final passes = improvement()..switchTo(isOn: true, now: _start);
    await passes.tick(_start);
    resolveNewest(_start, hasShipped: true);
    await passes.tick(_start.add(const Duration(hours: 2)));
    expect(passes.status.holdingBack, 'One pass a day at most.');
    await passes.tick(_start.add(const Duration(days: 1)));
    expect(filed.map((item) => item.app), ['books', 'workouts']);
    final ImprovementPass first = passes.status.passes.last;
    expect((first.before, first.after, first.hasShipped), (1, 1, true));
  });

  test(
    'two passes that ship nothing halve the pace and four turn it off',
    () async {
      usage = _usage.replaceFirst('Jan 15', 'Jan 30');
      final passes = improvement()..switchTo(isOn: true, now: _start);
      // The limits are read as of a week that has long to run.
      usage = _usage;
      var at = _start;
      for (var pass = 0; pass < 2; pass++) {
        usage = _usage.replaceFirst('Jan 15', 'Jan ${at.day + 2}');
        await passes.tick(at);
        resolveNewest(at, hasShipped: false);
        at = at.add(const Duration(days: 1));
      }
      await passes.tick(at);
      expect(filed, hasLength(2));
      expect(passes.status.holdingBack, contains('Every other day'));
      for (var pass = 2; pass < 4; pass++) {
        at = at.add(const Duration(days: 2));
        usage = _usage.replaceFirst('Jan 15', 'Jan ${at.day + 2}');
        await passes.tick(at);
        resolveNewest(at, hasShipped: false);
      }
      await passes.tick(at.add(const Duration(days: 2)));
      expect(filed, hasLength(4));
      expect(passes.status.isOn, isFalse);
      expect(passes.status.holdingBack, contains('Turned itself off'));
    },
  );

  test('a week reset without a date, and one past the new year, are read as '
      'still to come', () {
    final DateTime now = DateTime(2026, 12, 30, 9);
    DateTime? resetsAt(String when) => ClaudePlanLimits.parse(
      'Current session: 0% used\n'
      'Current week (all models): 1% used · resets $when (America/Chicago)',
      now: now,
    )?.weeklyResetsAt;
    expect(resetsAt('10am'), DateTime(2026, 12, 30, 10));
    expect(resetsAt('Jan 2 at 12:15pm'), DateTime(2027, 1, 2, 12, 15));
    expect(resetsAt('Dec 31 at 12am'), DateTime(2026, 12, 31));
  });
}

ReceivedFeedback _item(
  String id,
  FeedbackStatus status, {
  DateTime? resolvedAt,
  DateTime? shippedAt,
}) => ReceivedFeedback(
  id: id,
  app: 'books',
  message: 'Sample',
  sentAt: _start,
  platform: 'iOS',
  status: status,
  hasScreenshot: false,
  resolvedAt: resolvedAt,
  shippedAt: shippedAt,
);
