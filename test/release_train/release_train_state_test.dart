import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/release_train/mac_load.dart';
import 'package:workbench/release_train/release_train_state.dart';
import 'package:workbench/release_train/train_check.dart';
import 'package:workbench/release_train/train_progress.dart';
import 'package:workbench/release_train/train_progress_folder.dart';
import 'package:workbench/release_train/train_timings.dart';

import '../support/git_workspace.dart';

const copies = '.feedback_copies';
const train = '$copies/.release_train';
const queuedAt = '2026-01-02T10:00:00.000Z';

late GitWorkspace workspace;

Map<String, Object?> state({int memoryPressure = 1}) => releaseTrainState(
  workspace.root,
  macLoad: () =>
      MacLoad(oneMinute: 2, cores: 8, memoryPressure: memoryPressure),
);

void queue(String name, {List<Map<String, String>>? checks, String? at}) =>
    workspace.write(
      '$train/queue/$name.json',
      jsonEncode({
        'name': name,
        'heads': <String, Object>{},
        'queuedAt': at ?? queuedAt,
        'checks': ?checks,
      }),
    );

/// The lines of a train that ran [checks], each taking [checkSeconds], and
/// landed.
List<Map<String, Object>> landed(
  int day,
  int seconds,
  List<String> checks, [
  int checkSeconds = 10,
]) => [
  for (final entry in <Map<String, Object>>[
    {'step': 'stack', 'seconds': 2},
    for (final step in checks)
      {'step': step, 'seconds': checkSeconds, 'passed': true},
    {'step': 'land and queue deploys', 'seconds': 8, 'passed': true},
    {'step': 'train of 1', 'seconds': seconds},
  ])
    {'at': '2026-01-0${day + 1}', ...entry},
];

void timings(List<List<Map<String, Object>>> trains) => workspace.write(
  '$train/timings.jsonl',
  [
    for (final entries in trains)
      for (final entry in entries)
        '${jsonEncode({'at': '2026-01-01', ...entry})}\n',
  ].join(),
);

Map<String, String> check(String kind, String folder, String label) => {
  'kind': kind,
  'folder': folder,
  'label': '$label in $folder',
};

void main() {
  setUp(() => workspace = GitWorkspace());
  tearDown(() => workspace.delete());

  test('each queued rider names every item of its copy, and the usual time is '
      'the median train', () {
    Directory(workspace.at('$copies/copy_aaaa1111'))
        .createSync(recursive: true);
    Link(workspace.at('$copies/aaaa1111')).createSync('copy_aaaa1111');
    Link(workspace.at('$copies/bbbb2222')).createSync('copy_aaaa1111');
    queue('copy_aaaa1111');
    timings([
      landed(0, 60, ['flutter analyze in app']),
      // Stacked only, then checked and sent back: neither landed.
      [
        {'step': 'stack', 'seconds': 1},
        {'step': 'train of 1', 'seconds': 2},
      ],
      [
        {'step': 'flutter test in app', 'seconds': 5, 'passed': false},
        {'step': 'train of 1', 'seconds': 6},
      ],
      // Landed with nothing to check.
      [
        {'step': 'land and queue deploys', 'seconds': 3, 'passed': true},
        {'step': 'train of 1', 'seconds': 4},
      ],
      landed(1, 200, ['flutter analyze in app']),
      landed(2, 100, ['flutter analyze in app']),
    ]);

    final served = jsonDecode(jsonEncode(state())) as Map<String, dynamic>;

    expect(served['riders'], [
      {
        'feedbackIds': ['aaaa1111', 'bbbb2222'],
        'queuedAt': queuedAt,
        'isOnTrain': false,
      },
    ]);
    expect(served['startedAt'], isNull);
    expect(served['usualSeconds'], 100);
  });

  test('the running and the next train are timed by what each checks, two '
      'packages at a time and builds last', () {
    final analyzeApp = check('analyze', 'app', 'flutter analyze');
    final testApp = check('test', 'app', 'flutter test');
    final analyzeShared = check('analyze', 'shared', 'flutter analyze');
    final smokeOther = check('smoke', 'other', 'smoke test');
    final buildApp = check('build-macos', 'app', 'flutter build macos');
    timings([
      landed(0, 500, [analyzeApp['label']!], 30),
      landed(1, 500, [testApp['label']!], 300),
      landed(2, 500, [analyzeShared['label']!], 100),
      landed(3, 500, ['smoke test in third'], 50),
      landed(4, 500, [buildApp['label']!], 200),
      // A rerun of one file says nothing of the whole check.
      landed(5, 500, ['${testApp['label']}: a_test.dart'], 1),
    ]);
    queue('copy_aaaa1111', checks: [analyzeApp]);
    queue('copy_cccc3333', checks: [analyzeShared]);
    queue('copy_eeee5555', checks: [analyzeShared, smokeOther]);
    workspace.write(
      '$train/running.json',
      jsonEncode({
        'pid': pid,
        'startedAt': queuedAt,
        'riders': ['copy_aaaa1111 $queuedAt'],
        'checks': [analyzeApp, testApp, analyzeShared, smokeOther, buildApp],
      }),
    );

    final served = state();
    // app takes one lane (330), shared and other (never run, so a usual smoke
    // test) the other (150).
    expect(served['runningUsualSeconds'], 2 + 330 + 200 + 8);
    // What two riders both check runs once: shared (100) beside other (50).
    expect(served['nextUsualSeconds'], 2 + 100 + 8);
    expect(served['usualSeconds'], 500);

    // Memory now short: both are timed one package after another.
    final short = state(memoryPressure: 2);
    expect(short['runningUsualSeconds'], 2 + 480 + 200 + 8);
    expect(short['nextUsualSeconds'], 2 + 150 + 8);

    // The running train keeps the two it chose while memory was plenty.
    final noted = jsonDecode(
      workspace.read('$train/running.json'),
    ) as Map<String, dynamic>;
    workspace.write(
      '$train/running.json',
      jsonEncode({...noted, 'packagesAtOnce': 2}),
    );
    expect(state(memoryPressure: 2)['runningUsualSeconds'], 2 + 330 + 200 + 8);

    // A rider queued by a train that did not note its checks.
    queue('copy_cccc3333');
    expect(state()['nextUsualSeconds'], isNull);
  });

  test('a Mac that has never run a train has an empty one', () {
    expect(state(), {
      'startedAt': null,
      'riders': isEmpty,
      'usualSeconds': null,
      'runningUsualSeconds': null,
      'nextUsualSeconds': null,
      'progress': null,
    });
  });

  test('only what the running train carries is on it, and a killed train '
      'carries nothing', () {
    const later = '2026-01-02T10:02:00.000Z';
    queue('copy_aaaa1111');
    queue('copy_cccc3333', at: later);
    void running(int processId) => workspace.write(
      '$train/running.json',
      jsonEncode({
        'pid': processId,
        'startedAt': '2026-01-02T10:01:00.000Z',
        'riders': ['copy_aaaa1111 $queuedAt'],
      }),
    );
    List<Object?> onTrain() => [
      for (final rider in state()['riders']! as List)
        (rider as Map)['isOnTrain'],
    ];

    running(pid);
    expect(onTrain(), [true, false]);
    expect(state()['startedAt'], '2026-01-02T10:01:00.000Z');

    running(
      Process.runSync('/bin/sh', [
        '-c',
        'echo \$\$',
      ]).stdout.toString().trim().split('\n').map(int.parse).first,
    );
    expect(onTrain(), [false, false]);
  });

  test('a time left needs five past runs, and follows those at a load like '
      'this one', () {
    const label = 'flutter analyze in app';
    Object? leftAt(double load, List<(int, double)> runs) =>
        TrainProgressReading(
          timings: TrainTimings([
            for (final (seconds, loadThen) in runs) ...[
              {
                'at': '2026-01-01',
                'step': label,
                'seconds': seconds,
                'passed': true,
                'load': loadThen,
              },
              {'at': '2026-01-01', 'step': 'train of 1', 'seconds': seconds},
            ],
          ]),
          packagesAtOnce: 2,
          progress: TrainProgressFolder(workspace.at('progress')),
          load: load,
          timesFolder: workspace.at('times'),
        ).of([
          const TrainCheck(
            kind: TrainCheckKind.analyze,
            folder: 'app',
            label: label,
          ),
        ])['left'];
    final quiet = [for (var run = 0; run < 20; run++) (10 + run, 2.0)];
    final busy = [for (var run = 0; run < 20; run++) (100 + run, 30.0)];
    expect(leftAt(2, quiet.sublist(0, 4)), isNull);
    expect((leftAt(2, [...quiet, ...busy])! as Map)['high'], lessThan(40));
    expect((leftAt(30, [...quiet, ...busy])! as Map)['low'], greaterThan(90));
  });
}
