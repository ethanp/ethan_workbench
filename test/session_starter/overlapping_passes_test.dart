// The first run compiles the program, which takes longer on a busy Mac.
@Timeout(Duration(seconds: 80))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

import '../support/feedback_service_process.dart';

/// Stands in for Claude Code: notes each session it is asked to start, slowly.
const _fakeClaude = r'''#!/bin/bash
case "$1" in
  auth) echo '{"loggedIn":true}' ;;
  agents) if [ -e "$HOME/listing" ]; then
      # A session that runs is one whose process does.
      if kill -0 "$(cat "$HOME/pid")" 2>/dev/null; then sed "s/\"PID\"/$(cat "$HOME/pid")/" "$HOME/listing"; else sed 's/"pid":"PID",//' "$HOME/listing"; fi
    else echo "[$(paste -sd, "$HOME/started" 2>/dev/null)]"; fi ;;
  stop) echo "stop $2" >> "$HOME/calls"; [ -e "$HOME/pid" ] && (sleep 1; kill "$(cat "$HOME/pid")") > /dev/null 2>&1 & ;;
  --bg)
    if [ "$2" = --resume ]; then
      kill -0 "$(cat "$HOME/pid")" 2>/dev/null && echo 'resumed too soon' >> "$HOME/calls"
      echo "resume $3 $4" >> "$HOME/calls"
      echo "backgrounded · ${3%%-*} · Feedback"
      exit
    fi
    echo "{\"id\":\"d4c23ad2\",\"name\":\"$3\",\"state\":\"working\",\"startedAt\":$(($(date +%s) * 1000 + 999))}" >> "$HOME/started"
    # The first one hangs where a test wants a pass to die.
    if [ -e "$HOME/hang" ]; then rm "$HOME/hang"; exec sleep 5 > /dev/null 2>&1; fi
    sleep 1
    echo 'backgrounded · d4c23ad2 · Feedback' ;;
esac
''';

late Directory home;
late FeedbackServiceProcess service;
late String feedbackId;
late List<Process> passes;

File inHome(String name) => File('${home.path}/$name');

/// One run of the compiled program, as the loop, the installer or a person
/// would make it.
Future<({Process process, Future<({int exitCode, String output})> ended})>
startPass() async {
  final Process process = await Process.start(
    '/bin/bash',
    ['feedback_service/mac/feedback-factory.sh', 'start-sessions'],
    includeParentEnvironment: false,
    environment: {
      'HOME': home.path,
      'PATH': Platform.environment['PATH']!,
      'FEEDBACK_CODE_ROOT': home.path,
      'CLAUDE_BIN': inHome('claude').path,
      'FEEDBACK_URLS': service.url,
      'FEEDBACK_PASSWORD': FeedbackServiceProcess.password,
      'FEEDBACK_SESSION_DIR': home.path,
      'FEEDBACK_SESSION_PROMPT': inHome('prompt.md').path,
      'FEEDBACK_DESIGN_FIRST_PROMPT': inHome('prompt.md').path,
      'FEEDBACK_INVESTIGATION_PROMPT': inHome('prompt.md').path,
      'FEEDBACK_CAMPAIGN_CHANGE_PROMPT': inHome('prompt.md').path,
      'FEEDBACK_EVALUATION_PROMPT': inHome('prompt.md').path,
      'FEEDBACK_PROGRESS_HOOK': '/usr/bin/true',
    },
  );
  passes.add(process);
  final Future<List<String>> said = Future.wait([
    process.stdout.transform(utf8.decoder).join(),
    process.stderr.transform(utf8.decoder).join(),
  ]);
  return (
    process: process,
    ended: () async {
      return (exitCode: await process.exitCode, output: (await said).join());
    }(),
  );
}

int sessionsStarted() => inHome('started').existsSync()
    ? inHome('started').readAsLinesSync().length
    : 0;

Future<Object?> listedSession() async =>
    (await service.item(feedbackId))['claudeSession'];

void main() {
  // Built once, with this Mac's own settings: the passes run with a fake home.
  setUpAll(() async {
    final ProcessResult built = await Process.run('/bin/bash', [
      'feedback_service/mac/feedback-factory.sh',
      '--build',
    ]);
    expect(built.exitCode, 0, reason: '${built.stderr}');
  });

  setUp(() async {
    home = Directory.systemTemp.createTempSync('overlapping_passes_');
    service = await FeedbackServiceProcess.start();
    passes = [];
    // The code a session gets a copy of: none here.
    Directory('${home.path}/Flutter').createSync();
    inHome('claude').writeAsStringSync(_fakeClaude);
    Process.runSync('chmod', ['755', inHome('claude').path]);
    inHome('prompt.md').writeAsStringSync('Handle the feedback.');
    feedbackId = const Uuid().v4();
    await service.send(feedbackId);
  });

  tearDown(() async {
    for (final pass in passes) {
      pass.kill(ProcessSignal.sigkill);
    }
    await service.stop();
    home.deleteSync(recursive: true);
  });

  test('two passes at once start one session for an item', () async {
    final passes = [await startPass(), await startPass()];
    final outcomes = await Future.wait([for (final pass in passes) pass.ended]);
    expect(
      [for (final outcome in outcomes) outcome.exitCode],
      [0, 0],
      reason: outcomes.map((outcome) => outcome.output).join('\n'),
    );
    expect(sessionsStarted(), 1);
  });

  test('the session of a killed pass is reported by the next, not started '
      'again', () async {
    inHome('hang').writeAsStringSync('');
    final killed = await startPass();
    while (sessionsStarted() == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    killed.process.kill(ProcessSignal.sigkill);
    expect(await listedSession(), isNull);

    final outcome = await (await startPass()).ended;

    expect(outcome.exitCode, 0, reason: outcome.output);
    expect(outcome.output, isNot(contains('waiting for another pass')));
    expect(sessionsStarted(), 1);
    expect(await listedSession(), 'd4c23ad2');
  });

  test('a session from before this start is not taken for it', () async {
    inHome('started').writeAsStringSync(
      '${jsonEncode({'id': '0000aaaa', 'name': 'Feedback ${feedbackId.substring(0, 8)}', 'state': 'blocked', 'startedAt': 1})}\n',
    );

    final outcome = await (await startPass()).ended;

    expect(outcome.exitCode, 0, reason: outcome.output);
    expect(sessionsStarted(), 2);
    expect(await listedSession(), 'd4c23ad2');
  });

  test('an answered review continues the session that asked, once its process '
      'has exited', () async {
    final String id = const Uuid().v4();
    await service.call('POST', '/feedback/$feedbackId/resolve', {
      'resolution': 'Done',
    });
    await service.send(id, {'message': 'Plan a week', 'designFirst': true});
    await service.call('POST', '/feedback/$id/start', {
      'claudeSession': 'aaaa1111',
    });
    const designs = ['A', 'B', 'C', 'D', 'E'];
    await service.call('POST', '/feedback/$id/review', {
      'kind': 'design',
      'question': 'Which?',
      'options': [
        for (final label in designs) {'label': label},
      ],
      'pictures': [
        for (final label in designs)
          {'label': label, 'option': label, 'data': FeedbackServiceProcess.png},
      ],
    });
    final asked = (await service.served('/questions'))['questions'][0];
    await service.call('POST', '/questions/$id/answer', {
      'id': asked['id'],
      'answers': {'Which?': 'B'},
    });

    const sessionId = 'aaaa1111-0000-4000-8000-000000000000';
    final Process idle = await Process.start('sleep', ['30']);
    addTearDown(idle.kill);
    // Reaped as soon as it is stopped, so that it reads as gone.
    unawaited(idle.exitCode);
    inHome('pid').writeAsStringSync('${idle.pid}');
    inHome('listing').writeAsStringSync(
      jsonEncode([
        {
          'pid': 'PID',
          'id': 'aaaa1111',
          'sessionId': sessionId,
          'cwd': '/some/Active',
          'name': 'Feedback ${id.substring(0, 8)}',
          'status': 'idle',
          'state': 'done',
          'startedAt': 1,
        },
      ]),
    );
    File('${home.path}/.claude/projects/-some-Active/$sessionId.jsonl')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        '${jsonEncode({
          'type': 'assistant',
          'timestamp': DateTime.now().toUtc().toIso8601String(),
          'message': {
            'usage': {'output_tokens': 9},
          },
        })}\n',
      );

    final outcome = await (await startPass()).ended;

    expect(outcome.exitCode, 0, reason: outcome.output);
    final String calls = inHome('calls').readAsStringSync();
    expect(
      calls,
      startsWith(
        'stop aaaa1111\nresume $sessionId The user answered the review',
      ),
    );
    expect(calls, isNot(contains('too soon')));
    expect(sessionsStarted(), 0);
    final listed = await service.item(id);
    expect(
      [listed['status'], listed['claudeSession']],
      ['working', 'aaaa1111'],
    );
  });
}
