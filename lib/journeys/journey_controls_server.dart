import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../mcp/stdio_mcp_server.dart';
import 'journey_host_process.dart';
import 'journey_step.dart';

/// Everything the evaluator can do: look at the app, act on it and answer.
/// Each step and the answer are written to the run folder.
class JourneyControlsServer({
  required final String runFolder,
  required final int hostPort,
}) extends StdioMcpServer {
  static const _maxActions = 40;

  static String stepsFile(String runFolder) =>
      path.join(runFolder, 'steps.jsonl');
  static String answerFile(String runFolder) =>
      path.join(runFolder, 'answer.json');

  var _actions = 0;

  @override
  String get serverName => 'journey';

  @override
  String get instructions =>
      'The app, as pictures. Coordinates are pixels of the latest picture.';

  static const _point = {
    'x': {'type': 'number'},
    'y': {'type': 'number'},
  };

  @override
  List<McpTool> get tools => [
    McpTool(
      name: 'look',
      description: 'The screen as it is now.',
      properties: {},
      required: [],
      isReadOnly: true,
      run: (arguments) => _act({'do': 'look'}),
    ),
    McpTool(
      name: 'tap',
      description: 'Tap or click at a point.',
      properties: _point,
      required: ['x', 'y'],
      run: (arguments) =>
          _act({'do': 'tap', 'x': arguments['x'], 'y': arguments['y']}),
    ),
    McpTool(
      name: 'scroll',
      description:
          'Scroll from a point. Positive down shows what is further down.',
      properties: {
        ..._point,
        'down': {'type': 'number'},
      },
      required: ['x', 'y', 'down'],
      run: (arguments) => _act({
        'do': 'scroll',
        'x': arguments['x'],
        'y': arguments['y'],
        'down': arguments['down'],
      }),
    ),
    McpTool(
      name: 'three_finger_hold',
      description: 'Hold three fingers on the phone screen for a moment.',
      properties: {},
      required: [],
      run: (arguments) => _act({'do': 'threeFingerHold'}),
    ),
    McpTool(
      name: 'type',
      description: 'Type into the focused text field, replacing its text.',
      properties: {
        'text': {'type': 'string'},
      },
      required: ['text'],
      run: (arguments) => _act({'do': 'type', 'text': arguments['text']}),
    ),
    McpTool(
      name: 'answer',
      description:
          'End the task: what you found out or did, with the specifics.',
      properties: {
        'answer': {'type': 'string'},
        'gaveUp': {'type': 'boolean'},
        'confusions': {
          'type': 'array',
          'items': {'type': 'string'},
          'description':
              'Unclear words, missing information, needless decisions and '
              'places where you did not know where to start.',
        },
      },
      required: ['answer', 'gaveUp', 'confusions'],
      run: (arguments) async {
        File(answerFile(runFolder)).writeAsStringSync(jsonEncode(arguments));
        return McpToolResult.text('Recorded. You are done.');
      },
    ),
  ];

  Future<McpToolResult> _act(Map<String, Object?> command) async {
    if (command['do'] != 'look' && ++_actions > _maxActions) {
      return McpToolResult.text(
        'No actions left. Answer now.',
        isError: true,
      );
    }
    final step = JourneyStep.fromReply(
      command,
      await JourneyHostProcess.send(hostPort, command),
    );
    File(stepsFile(runFolder)).writeAsStringSync(
      '${jsonEncode(step.toJson())}\n',
      mode: FileMode.append,
    );
    return McpToolResult([
      {
        'type': 'image',
        'data': base64Encode(await File(step.picture).readAsBytes()),
        'mimeType': 'image/png',
      },
    ]);
  }
}
