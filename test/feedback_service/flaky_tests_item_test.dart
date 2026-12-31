import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../support/feedback_service_process.dart';

void main() {
  late FeedbackServiceProcess service;

  setUp(() async => service = await FeedbackServiceProcess.start());
  tearDown(() => service.stop());

  /// Adds a test of each heading, in the app beside it.
  Future<Map<String, dynamic>> add(
    Map<String, String> appsByHeading, {
    String details = 'failed\nAll of it: a.log',
  }) async => jsonDecode(
    (await service.call('POST', '/flaky-tests', {
      'itemOpening': 'Flaky tests',
      'sentAt': DateTime.now().toUtc().toIso8601String(),
      'tests': [
        for (final MapEntry(key: heading, value: app) in appsByHeading.entries)
          {'heading': heading, 'app': app, 'details': details},
      ],
    })).body,
  ) as Map<String, dynamic>;

  test('new flakes join the item no session has started, and a listed one is not added twice', () async {
    final List<Map<String, dynamic>> together = await Future.wait([
      add({'a': 'health'}),
      add({'a': 'health', 'b': 'health'}),
    ]);
    expect([
      for (final filing in together) ...filing['added'] as List,
    ], unorderedEquals(['a', 'b']));
    Map<String, dynamic> item = (await service.listed()).single;
    expect(item['app'], 'health');
    expect(item['ownSession'], true);
    expect(item['status'], 'waiting');
    expect('## '.allMatches(item['message'] as String), hasLength(2));

    await add({'c': 'books'});
    item = (await service.listed()).single;
    expect(item['app'], 'workbench');
    expect(item['message'], startsWith('Flaky tests\n\n## a\nfailed'));

    await service.call('POST', '/feedback/${item['id']}/start', {
      'claudeSession': 'session',
      'isIsolated': true,
    });
    expect(await add({'c': 'books'}), {'id': null, 'added': <String>[]});
    final Map<String, dynamic> later = await add({
      'a': 'health',
      'd': 'health',
    });
    expect(later['added'], ['d']);
    expect(later['id'], isNot(item['id']));

    await service.call('POST', '/feedback/${item['id']}/resolve', {
      'resolution': 'Fixed.',
      'changeSummary': 'Fixed.',
    });
    expect((await add({'a': 'health'}))['added'], ['a']);
    expect(await service.listed('?status=open'), hasLength(1));
  });

  test(
    'a failure too long for the item is listed by where all of it is kept',
    () async {
      final Map<String, dynamic> filing = await add({
        'long': 'health',
      }, details: '${'x' * 70000}\nAll of it: long.log');
      final String message =
          (await service.item(filing['id'] as String))['message'] as String;
      expect(message, endsWith('## long\nAll of it: long.log'));
      expect(message.length, lessThan(60000));
    },
  );
}
