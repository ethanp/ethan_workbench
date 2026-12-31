import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/session_starter/served_feedback.dart';
import 'package:workbench/session_starter/session_instructions.dart';

ServedFeedback feedback({bool isDesignFirst = false}) =>
    ServedFeedback({'id': 'x', if (isDesignFirst) 'designFirst': true});

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('session_setup_'));
  tearDown(() => folder.deleteSync(recursive: true));

  String write(String name, String text) =>
      (File('${folder.path}/$name')
            ..parent.createSync(recursive: true)
            ..writeAsStringSync(text))
          .path;

  test('only a session for design-first feedback is told of design reviews and '
      'can ask for one', () {
    final String promptPath = write('prompt.md', 'Fix it.\n');
    final String designFirstPromptPath = write('design.md', 'Draw designs.\n');
    String told({bool isDesignFirst = false, String? copyFolder}) =>
        feedback(isDesignFirst: isDesignFirst).sessionInstructions(
          promptPath: promptPath,
          designFirstPromptPath: designFirstPromptPath,
          copyFolder: copyFolder,
        );
    expect(told(), 'Fix it.\n\nFeedback id: x');
    expect(
      told(isDesignFirst: true),
      'Fix it.\n\nDraw designs.\n\nFeedback id: x',
    );
    expect(
      told(copyFolder: '/copies/x'),
      endsWith('Your copy of the code: /copies/x\n\nFeedback id: x'),
    );

    Map<String, dynamic> permissions({bool isDesignFirst = false}) =>
        (jsonDecode(
              feedback(isDesignFirst: isDesignFirst).sessionSettings(
                '/hook.sh',
                ownerSettings: {
                  'permissions': {
                    'allow': ['Bash(git push)'],
                    'deny': ['WebFetch'],
                  },
                },
              ),
            ) as Map<String, dynamic>)['permissions']
            as Map<String, dynamic>;
    expect(permissions(), {
      'allow': ['Bash(git push)'],
      'deny': [
        'WebFetch',
        'mcp__feedback__review_designs',
        'mcp__feedback__review_build',
      ],
    });
    expect(permissions(isDesignFirst: true)['deny'], ['WebFetch']);
  });

  test("an owner's settings apply without displacing the progress hook", () {
    final settings = jsonDecode(
      feedback().sessionSettings(
        '/hook.sh',
        ownerSettings: {
          'autoMode': {
            'allow': [r'$defaults', 'Deploying is authorized.'],
          },
          'hooks': <String, dynamic>{},
        },
      ),
    ) as Map<String, dynamic>;
    expect(settings['autoMode']['allow'], [
      r'$defaults',
      'Deploying is authorized.',
    ]);
    expect(settings['remoteControlAtStartup'], isTrue);
    expect(
      settings['hooks']['PreToolUse'][0]['hooks'][0]['command'],
      '"/hook.sh" x',
    );
  });

  test('a session is refused a bare test run by the hook beside its progress '
      'hook', () {
    final settings = jsonDecode(
      feedback().sessionSettings(
        '/workbench/feedback_service/mac/feedback-progress-hook.sh',
      ),
    ) as Map<String, dynamic>;
    expect(settings['hooks']['PreToolUse'][1], {
      'matcher': 'Bash',
      'hooks': [
        {
          'type': 'command',
          'command': '"/workbench/agent_work/require-test-runner-hook.sh"',
        },
      ],
    });
  });

  test('a session takes over what an earlier one left unfinished', () {
    final String promptPath = write('prompt.md', 'Fix it.');
    write('copy/earlier_copy/kept', '');
    expect(
      feedback().sessionInstructions(
        promptPath: promptPath,
        designFirstPromptPath: promptPath,
        copyFolder: '${folder.path}/copy',
      ),
      contains('unfinished is in ${folder.path}/copy/earlier_copy'),
    );
  });

  test('only MCP servers the user approved are kept', () {
    final String project = '${folder.path}/project';
    final String home = '${folder.path}/home';
    expect(unapprovedMcpServers(project, home: home), isEmpty);
    write(
      'project/.mcp.json',
      jsonEncode({
        'mcpServers': {'old': {}, 'added': {}},
      }),
    );
    expect(unapprovedMcpServers(project, home: home), ['old', 'added']);
    write(
      'project/.claude/settings.local.json',
      jsonEncode({
        'enabledMcpjsonServers': ['old'],
      }),
    );
    expect(unapprovedMcpServers(project, home: home), ['added']);
    final settings = jsonDecode(
      feedback().sessionSettings('/hook.sh', leftOutMcpServers: ['added']),
    ) as Map<String, dynamic>;
    expect(settings['disabledMcpjsonServers'], ['added']);
  });
}
