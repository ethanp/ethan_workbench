import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/line_age/user_code.dart';

void main() {
  test('only listed paths count, in the first domain that lists them', () {
    final userCode = _userCode('''
user_code:
  Goals:
    - lib/features/goals
    - lib/**/*goal*
    - db/*goals*.sql
  Watch: ios/My Watch App
  Everything else: lib
''');

    expect(userCode.domainOf('lib/features/goals/tab.dart'), 'Goals');
    expect(userCode.domainOf('lib/models/fitness_goal.dart'), 'Goals');
    expect(userCode.domainOf('db/003_add_goals.sql'), 'Goals');
    expect(userCode.domainOf('ios/My Watch App/Face.swift'), 'Watch');
    expect(userCode.domainOf('lib/main.dart'), 'Everything else');
    expect(userCode.domainOf('ios/Runner/AppDelegate.swift'), isNull);
    expect(userCode.domainOf('library/main.dart'), isNull);
  });

  test('a folder counts code; a pattern naming a file type counts that', () {
    final userCode = _userCode('''
user_code:
  Rules: rules/**.md
  Deploying: scripts/deploy
  App: lib
''');

    expect(userCode.domainOf('rules/flutter/naming.md'), 'Rules');
    expect(userCode.domainOf('scripts/deploy'), 'Deploying');
    expect(userCode.domainOf('lib/build/lock.dart'), 'App');
    expect(userCode.domainOf('lib/analysis_options.yaml'), isNull);
    expect(userCode.domainOf('lib/README.md'), isNull);
    expect(userCode.domainOf('lib/icon.png'), isNull);
    expect(userCode.domainOf('lib/model.g.dart'), isNull);
  });

  test('moving a path to another domain needs no recount', () {
    final before = _userCode('user_code:\n  One: [lib, db]\n  Two: test\n');
    final moved = _userCode('user_code:\n  One: lib\n  Two: [test, db]\n');
    final dropped = _userCode('user_code:\n  One: lib\n  Two: test\n');

    expect(moved.countingFingerprint, before.countingFingerprint);
    expect(dropped.countingFingerprint, isNot(before.countingFingerprint));
  });

  test('a malformed line_age.yaml says what is wrong', () {
    for (final yaml in [
      '',
      'user_code: [lib]\n',
      'user_code:\n  App:\n',
      'user_code:\n  App: [1]\n',
      'user_code: {\n',
    ]) {
      expect(
        () => _userCode(yaml),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('line_age.yaml'),
          ),
        ),
        reason: yaml,
      );
    }
  });
}

UserCode _userCode(String yaml) {
  final root = Directory.systemTemp.createTempSync('user_code_');
  addTearDown(() => root.deleteSync(recursive: true));
  File(path.join(root.path, UserCode.configFileName)).writeAsStringSync(yaml);
  return UserCode.of(root.path);
}
