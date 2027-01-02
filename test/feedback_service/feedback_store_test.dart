import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/feedback_service/server/feedback_refusal.dart';
import 'package:workbench/feedback_service/server/feedback_store.dart';
import 'package:workbench/feedback_service/server/stored_feedback.dart';

import '../support/feedback_service_process.dart';

/// Counts the files that are open at once while they are read or written whole,
/// which is how the service uses them.
final class _OpenFileCount extends IOOverrides {
  int _openCount = 0;
  int mostOpen = 0;
  int openedCount = 0;

  @override
  File createFile(String path) => _CountedFile(super.createFile(path), this);

  Future<T> whileOpen<T>(Future<T> Function() use) async {
    openedCount += 1;
    _openCount += 1;
    if (_openCount > mostOpen) mostOpen = _openCount;
    try {
      return await use();
    } finally {
      _openCount -= 1;
    }
  }
}

class _CountedFile(final File _file, final _OpenFileCount _count)
    implements File {
  @override
  String get path => _file.path;

  @override
  Future<bool> exists() => _file.exists();

  @override
  Future<File> rename(String newPath) => _file.rename(newPath);

  @override
  Future<Uint8List> readAsBytes() => _count.whileOpen(_file.readAsBytes);

  @override
  Future<String> readAsString({Encoding encoding = utf8}) =>
      _count.whileOpen(() => _file.readAsString(encoding: encoding));

  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) => _count.whileOpen(
    () => _file.writeAsString(
      contents,
      mode: mode,
      encoding: encoding,
      flush: flush,
    ),
  );

  // A use of a file that is not counted fails the test.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory root;
  final List<String> logged = [];

  setUp(() {
    root = Directory.systemTemp.createTempSync('feedback_store_');
    logged.clear();
  });
  tearDown(() => root.deleteSync(recursive: true));

  String idOf(int index) =>
      '00000000-0000-4000-8000-${index.toString().padLeft(12, '0')}';

  File fileOf(String id) => File(path.join(root.path, id, 'feedback.json'));

  Map<String, dynamic> sent(int index) => {
    'id': idOf(index),
    'app': 'workouts',
    'message': 'Rest timer covers set $index',
    // Ten are sent at each moment, so that ties have to be settled too.
    'sentAt': DateTime.utc(
      2026,
      12,
      24,
    ).add(Duration(seconds: index ~/ 10)).toIso8601String(),
  };

  void putOnDisk(Iterable<int> indexes) {
    for (final index in indexes) {
      fileOf(idOf(index))
        ..parent.createSync()
        ..writeAsStringSync(
          jsonEncode({
            ...sent(index),
            'rounds': [
              {'sessions': <Object>[]},
            ],
          }),
        );
    }
  }

  Future<FeedbackStore> openStore() =>
      FeedbackStore.open(root.path, log: logged.add);

  Future<String> everything(FeedbackStore store) async =>
      jsonEncode([for (final item in await store.all()) item.json]);

  test('hundreds of reads at once, with writes among them, open no item to read it', () async {
    const itemCount = 3000;
    putOnDisk(Iterable.generate(itemCount));
    final count = _OpenFileCount();
    await IOOverrides.runWithIOOverrides(() async {
      final FeedbackStore store = await openStore();
      expect(count.openedCount, itemCount);
      expect(count.mostOpen, lessThanOrEqualTo(32));

      count
        ..mostOpen = 0
        ..openedCount = 0;
      final List<Future<void>> changes = [];
      final List<Future<int>> listedCounts = [];
      final List<Future<StoredFeedback?>> found = [];
      for (int index = 0; index < 400; index++) {
        listedCounts.add(store.all().then((listed) => listed.length));
        found.add(store.find(idOf(index)));
        if (index % 10 == 0) {
          changes.add(store.setUrgent(idOf(index), isUrgent: true));
        }
      }
      expect(await Future.wait(listedCounts), everyElement(itemCount));
      expect(await Future.wait(found), everyElement(isNotNull));
      await Future.wait(changes);

      // Each write opens its one file, one write at a time.
      expect(count.openedCount, changes.length);
      expect(count.mostOpen, 1);
      expect(
        (await store.all()).where((item) => item.isUrgent),
        hasLength(changes.length),
      );
    }, count);
  });

  test(
    'the service answers many requests at once with few files open',
    () async {
      final count = _OpenFileCount();
      await IOOverrides.runWithIOOverrides(() async {
        final service = await FeedbackServiceProcess.start();
        addTearDown(service.stop);
        for (int index = 0; index < 30; index++) {
          await service.send(idOf(index));
        }
        count.mostOpen = 0;
        final answers = await Future.wait([
          for (int index = 0; index < 50; index++) ...[
            service.call('GET', '/feedback?status=all'),
            if (index % 5 == 0)
              service.call('POST', '/feedback/${idOf(index ~/ 5)}/urgent', {
                'urgent': true,
              }),
          ],
        ]);
        expect(answers.map((answer) => answer.statusCode), everyElement(200));
        // A listing still opens the one record of the campaigns. Each of them
        // opening every item would have had over a thousand open.
        expect(count.mostOpen, lessThanOrEqualTo(answers.length));
      }, count);
    },
  );

  test(
    'a write that fails changes neither what is listed nor the disk',
    () async {
      putOnDisk([1]);
      final FeedbackStore store = await openStore();
      final String listedBefore = await everything(store);
      final String storedBefore = fileOf(idOf(1)).readAsStringSync();

      // A folder where the write puts its file first.
      final inTheWay = Directory('${fileOf(idOf(1)).path}.partial')
        ..createSync();
      await expectLater(
        store.setUrgent(idOf(1), isUrgent: true),
        throwsA(isA<FileSystemException>()),
      );
      expect(await everything(store), listedBefore);
      expect(fileOf(idOf(1)).readAsStringSync(), storedBefore);

      // The changes after it still go through.
      inTheWay.deleteSync();
      await store.setUrgent(idOf(1), isUrgent: true);
      expect((await store.find(idOf(1)))!.isUrgent, isTrue);
      expect(await everything(await openStore()), await everything(store));
    },
  );

  test('a save that fails is not listed, and can be sent again', () async {
    final FeedbackStore store = await openStore();
    final inTheWay = Directory('${fileOf(idOf(1)).path}.partial')
      ..createSync(recursive: true);
    await expectLater(store.save(sent(1)), throwsA(isA<FileSystemException>()));
    expect(await store.all(), isEmpty);
    expect(await (await openStore()).all(), isEmpty);

    inTheWay.deleteSync();
    await store.save(sent(1));
    expect((await store.all()).single.id, idOf(1));
  });

  test('an item that cannot be read is logged and kept as it is, and the rest are listed', () async {
    putOnDisk([0, 1, 2, 3, 4]);
    final Map<int, String> unreadable = {
      1: '{"id": "cut off mid-wri',
      2: '[]',
      // A whole item, in the folder of another.
      3: fileOf(idOf(0)).readAsStringSync(),
    };
    unreadable.forEach(
      (index, stored) => fileOf(idOf(index)).writeAsStringSync(stored),
    );
    final FeedbackStore store = await openStore();
    expect((await store.all()).map((item) => item.id), [idOf(0), idOf(4)]);
    expect(logged, hasLength(3));
    for (final MapEntry(key: index, value: stored) in unreadable.entries) {
      expect(logged.where((line) => line.contains(idOf(index))), hasLength(1));

      // Neither a change to it nor its sender trying again writes over it.
      await store.setUrgent(idOf(index), isUrgent: true);
      await expectLater(
        store.save(sent(index)),
        throwsA(
          isA<FeedbackRefusal>().having(
            (refusal) => refusal.status,
            'status',
            500,
          ),
        ),
      );
      expect(fileOf(idOf(index)).readAsStringSync(), stored);
    }
  });

  test('what the store hands out cannot be changed', () async {
    putOnDisk([1]);
    final FeedbackStore store = await openStore();
    final Map<String, dynamic> saved = {
      ...sent(2),
      'screenshotMarkup': {
        'strokes': <Object>[1],
      },
    };
    await store.save(saved);
    final String before = await everything(store);

    ((saved['screenshotMarkup'] as Map)['strokes'] as List).add(2);
    (await store.all()).clear();
    for (final StoredFeedback item in await store.all()) {
      expect(() => item.json['message'] = 'Other', throwsUnsupportedError);
      expect(
        () => (item.json['rounds'] as List).clear(),
        throwsUnsupportedError,
      );
      expect(
        () => item.currentRound.json['urgent'] = true,
        throwsUnsupportedError,
      );
    }
    expect(await everything(store), before);
  });

  test('a restart answers the same', () async {
    final service = await FeedbackServiceProcess.start();
    addTearDown(service.stop);
    // Both sent at the same moment, the later id first.
    for (final index in [2, 1, 3]) {
      await service.send(idOf(index));
    }
    await service.call('POST', '/feedback/${idOf(1)}/start', {
      'claudeSession': 'abcd1234',
    });
    await service.call('POST', '/feedback/${idOf(1)}/plan', {
      'steps': ['Find it', 'Fix it'],
      'done': 1,
    });
    await service.call('POST', '/feedback/${idOf(1)}/resolve', {
      'resolution': 'Moved it',
      'changeSummary': 'Moved the timer.',
    });
    await service.call('POST', '/feedback/${idOf(3)}/start', {
      'claudeSession': 'bcde2345',
      'isIsolated': true,
    });

    final List<Map<String, dynamic>> before = await service.listed(
      '?status=all',
    );
    expect(before.map((item) => item['status']).toSet(), {
      'resolved',
      'waiting',
      'working',
    });
    await service.restart();
    expect(
      const DeepCollectionEquality().equals(
        await service.listed('?status=all'),
        before,
      ),
      isTrue,
    );
  });
}
