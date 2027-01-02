import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:path/path.dart' as path;

import '../feedback_service/feedback_service_client.dart';
import '../feedback_service/random_id.dart';
import 'hook_reply.dart';
import 'transcript.dart';

/// The Claude Code hook that also shows a session's open question to whoever
/// reads the feedback service, and brings the answer back. The session's own
/// dialog and prompt stay usable; whichever is answered first wins.
///
///     PermissionRequest (AskUserQuestion)   waits beside the dialog
///     PermissionRequest (any other tool)    a plan or permission prompt waits
///                                           too, but can only be denied there
///     Stop (with asyncRewake)               a reply ending in "?" waits, then
///                                           wakes
///     UserPromptSubmit, PostToolUse
///                                           the question was dealt with here
///     SessionEnd                            so it was, unless it is about a piece
///                                           of feedback, which keeps it
///     PostToolUse (a tool that messages the user, as in a Claude project
///     thread)                               a question in the message is sent
///                                           back to be asked as a dialog
class QuestionHook({
  required final FeedbackServiceClient feedbackService,
  required final String homeFolder,

  /// The Claude Code process the hook runs for: the hook stops waiting once it
  /// is gone.
  required final int claudeProcessId,
  required final bool Function(int processId) isProcessAlive,
  final Duration pollEvery = const Duration(seconds: 5),
}) {
  static const _maxContextLength = 4000;
  static const _maxPictureBytes = 10 * 1024 * 1024;

  /// A Markdown image of a file on this Mac: how a session attaches a picture.
  static final _pictureSyntax = RegExp(
    r'!\[([^\]]*)\]\((\/[^)\n]+\.(?:png|jpe?g))\)',
    caseSensitive: false,
  );

  late final Map<String, dynamic> _event;

  /// One file per question (not permission prompt) a session is waiting on,
  /// `<session id>.<question id>`: empty, until it says [_dealtWith]. That tells
  /// the hook waiting there, and the file goes once the service has heard too.
  /// Until then each later hook of the session tells it again, as the service
  /// keeps a question about a piece of feedback until it is told.
  String get _stateFolder => path.join(homeFolder, '.claude', 'open-questions');

  static const _dealtWith = 'dealt with';

  String _stateFileOf(String questionId) =>
      path.join(_stateFolder, '${_event['session_id']}.$questionId');

  /// Answers one event. Each hook process hears one.
  Future<HookReply> hear(Map<String, dynamic> event) async {
    _event = event;
    final eventName = event['hook_event_name'];
    final toolName = event['tool_name'] as String?;
    if (eventName == 'PostToolUse' && toolName!.endsWith('__post_message')) {
      return _sendBackAQuestionInAMessage();
    }
    if (eventName == 'PermissionRequest') {
      if (toolName == 'AskUserQuestion') return _askBesideTheDialog();
      final String? reason = await _reasonDenied();
      return reason == null
          ? const HookReply()
          : _decision({'behavior': 'deny', 'message': reason});
    }
    await _withdraw(isSessionOver: eventName == 'SessionEnd');
    if (eventName != 'Stop') return const HookReply();
    return _askAboutTheReply();
  }

  HookReply _decision(Map<String, Object?> decision) => HookReply(
    output: {
      'hookSpecificOutput': {
        'hookEventName': 'PermissionRequest',
        'decision': decision,
      },
    },
  );

  /// Listing it from here would not do: the app ends an idle thread's process, so
  /// no hook would be left to bring the answer back, and an answer a hook brings
  /// does not count as the user's. A dialog has neither problem.
  HookReply _sendBackAQuestionInAMessage() {
    if (!_asksSomething(
      (_event['tool_input'] as Map<String, dynamic>)['text'] as String? ?? '',
    )) {
      return const HookReply();
    }
    return const HookReply(
      output: {
        'hookSpecificOutput': {
          'hookEventName': 'PostToolUse',
          'additionalContext':
              'That message seems to ask the user something. A question in a '
              'message does not reach the user\'s question queue. If you need '
              'an answer, and no AskUserQuestion dialog has asked for it yet, '
              'ask it now with AskUserQuestion, with what the user needs to '
              'know in the question itself.',
        },
      },
    );
  }

  /// Whether [message] asks something, leaving out code, quotations and "(?)".
  bool _asksSomething(String message) {
    final String ownWords = message
        .replaceAll(RegExp(r'```[\s\S]*?```|`[^`\n]*`'), 'x')
        .replaceAll(RegExp(r'\]\([^)\s]*\)'), ']')
        .replaceAll(RegExp(r'"[^"\n]*"|“[^”\n]*”'), 'x');
    return RegExp(
      r'[\p{L}\p{N}\])*_]\?(?=[\s*_)]|$)',
      unicode: true,
    ).hasMatch(ownWords);
  }

  Future<HookReply> _askBesideTheDialog() async {
    final toolInput = _event['tool_input'] as Map<String, dynamic>;
    final questions = (toolInput['questions'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final Map<String, dynamic>? answers = await _ask(
      questions,
      pictures: await _dialogPictures(questions),
    );
    return answers == null
        ? const HookReply()
        : _decision({
            'behavior': 'allow',
            'updatedInput': {...toolInput, 'answers': answers},
          });
  }

  Future<HookReply> _askAboutTheReply() async {
    final String reply =
        (_event['last_assistant_message'] as String?)?.trim() ?? '';
    final String lastLine = reply.split('\n').last.trim();
    if (!lastLine.endsWith('?')) return const HookReply();
    // What led up to the question, which is shown on its own.
    final String leadUp = reply
        .substring(0, reply.length - lastLine.length)
        .replaceAll(_pictureSyntax, '')
        .trim();
    final Map<String, dynamic>? answers = await _ask(
      [
        {
          'question': lastLine,
          'header': 'Reply',
          'options': <Object>[],
          'multiSelect': false,
        },
      ],
      context: leadUp.substring(max(0, leadUp.length - _maxContextLength)),
      pictures: await _picturesIn(reply, {'prompt': 0}),
    );
    if (answers == null) return const HookReply();
    return HookReply(
      wakeNotice:
          'The user answered from Workbench.\nQuestion: $lastLine\n'
          'Answer: ${answers[lastLine]}\n',
    );
  }

  /// The service files a question under a UUID. Its own id serves, so that
  /// several of one session's can be open at once.
  String _servedPathOf(String questionId) => '/questions/$questionId';

  /// It was dealt with. Or, with [isSessionOver], only its session's process
  /// ended: what was asked about a piece of feedback then stays open, and so does
  /// its state file, by which the session withdraws it should it go on.
  Future<void> _close(String questionId, {bool isSessionOver = false}) async {
    final state = File(_stateFileOf(questionId));
    try {
      if (isSessionOver && !await _isDealtWith(state)) {
        final Map<String, dynamic> closed = await feedbackService.delete(
          '${_servedPathOf(questionId)}?isSessionOver=true',
        );
        if (closed['isKept'] == true) return;
      } else {
        if (state.existsSync()) await state.writeAsString(_dealtWith);
        await feedbackService.delete(_servedPathOf(questionId));
      }
      await state.delete();
    } on Exception {
      // Another hook of the session had removed the file, or the service could
      // not be reached. The next hook of the session tells it again.
    }
  }

  static Future<bool> _isDealtWith(File state) async {
    try {
      return await state.readAsString() == _dealtWith;
    } on FileSystemException {
      return true;
    }
  }

  /// Closes the session's questions. A permission prompt closes once it is
  /// settled.
  Future<void> _withdraw({required bool isSessionOver}) async {
    final folder = Directory(_stateFolder);
    if (!folder.existsSync()) return;
    final String prefix = '${_event['session_id']}.';
    await Future.wait([
      for (final entry in folder.listSync())
        if (path.basename(entry.path).startsWith(prefix))
          _close(
            path.basename(entry.path).substring(prefix.length),
            isSessionOver: isSessionOver,
          ),
    ]);
  }

  /// What Claude Code says of the session this hook runs for; empty when
  /// nothing.
  Future<Map<String, dynamic>> _runningSession() async {
    try {
      return jsonDecode(
        await File(
          path.join(homeFolder, '.claude', 'sessions', '$claudeProcessId.json'),
        ).readAsString(),
      ) as Map<String, dynamic>;
    } on Exception {
      return const {};
    }
  }

  /// Null for a session the Claude desktop app did not start.
  Future<String?> _desktopAppTitle() async {
    final Object? hostSessionId = (await _runningSession())['hostSessionId'];
    if (hostSessionId == null) return null;
    try {
      final kept = Directory(
        path.join(
          homeFolder,
          'Library',
          'Application Support',
          'Claude',
          'claude-code-sessions',
        ),
      );
      final File file = kept
          .listSync(recursive: true)
          .whereType<File>()
          .firstWhere(
            (file) => path.basename(file.path) == '$hostSessionId.json',
          );
      final Object? title = (jsonDecode(
        await file.readAsString(),
      ) as Map<String, dynamic>)['title'];
      return title is String && title.isNotEmpty ? title : null;
    } on Object {
      // The app's own files, which it may move or reshape; other names will do.
      return null;
    }
  }

  /// The session's name in the desktop app, else as it named itself, else its
  /// folder. A project thread is named only in the app.
  Future<String> _sessionTitle() async {
    final String? appTitle = await _desktopAppTitle();
    if (appTitle != null) return appTitle;
    String transcript = '';
    try {
      transcript = utf8.decode(
        await File(_event['transcript_path'] as String).readAsBytes(),
        allowMalformed: true,
      );
    } on FileSystemException {
      // Named for its folder.
    }
    final titles = RegExp(r'"(?:customTitle|aiTitle)":("(?:[^"\\]|\\.)*")')
        .allMatches(transcript);
    return titles.isEmpty
        ? path.basename(_event['cwd'] as String)
        : jsonDecode(titles.last[1]!) as String;
  }

  /// How many steps cannot go on until this is answered, by which Workbench puts
  /// the question holding up the most work first. A session that keeps a
  /// checklist of its steps, as a project thread does, says how many are left.
  /// Otherwise a dialog or prompt holds up the one step it interrupts, and a
  /// reply that ended in a question none. A subagent's prompt holds up only that
  /// subagent.
  Future<int> _stepsHeldUp() async {
    if (_event['agent_id'] != null) return 1;
    int left = 0;
    for (final entry in await Transcript(
      _event['transcript_path'] as String,
    ).entriesContaining('__update_progress_checklist"')) {
      for (final part in Transcript.partsOf(entry)) {
        if (part['type'] != 'tool_use' ||
            !(part['name'] as String).endsWith('__update_progress_checklist')) {
          continue;
        }
        left = RegExp(r'^\s*[✱○]', multiLine: true)
            .allMatches(
              (part['input'] as Map<String, dynamic>)['text'] as String? ?? '',
            )
            .length;
      }
    }
    return _event['hook_event_name'] == 'Stop' ? left : max(1, left);
  }

  /// The pictures named in [text], as far as their files can be sent.
  Future<List<Map<String, Object>>> _picturesIn(
    String text,
    Map<String, Object> place,
  ) async {
    final pictures = <Map<String, Object>>[];
    for (final match in _pictureSyntax.allMatches(text)) {
      final file = File(match[2]!);
      if (!file.existsSync() || file.lengthSync() > _maxPictureBytes) continue;
      pictures.add({
        ...place,
        'label': match[1]!,
        'data': base64Encode(await file.readAsBytes()),
      });
    }
    return pictures;
  }

  /// A dialog's pictures: those of one option, and those for the whole question.
  Future<List<Map<String, Object>>> _dialogPictures(
    List<Map<String, dynamic>> questions,
  ) async => [
    for (final (prompt, asked) in questions.indexed) ...[
      ...await _picturesIn(asked['question'] as String? ?? '', {
        'prompt': prompt,
      }),
      for (final option
          in (asked['options'] as List<dynamic>? ?? const [])
              .cast<Map<String, dynamic>>())
        ...await _picturesIn(
          '${option['description'] ?? ''}\n${option['preview'] ?? ''}',
          {'prompt': prompt, 'option': option['label'] as String},
        ),
    ],
  ];

  /// The answers, or null once it was dealt with elsewhere. [isSettled] tells
  /// that; without it, a later hook of the session does, through [_withdraw].
  Future<Map<String, dynamic>?> _ask(
    List<Map<String, dynamic>> questions, {
    String context = '',
    List<Map<String, Object>> pictures = const [],
    Future<bool> Function()? isSettled,
  }) async {
    final String id = randomId();
    if (isSettled == null) {
      await Directory(_stateFolder).create(recursive: true);
      await File(_stateFileOf(id)).writeAsString('');
    }
    final Future<bool> Function() isDealtWith =
        isSettled ?? () => _isDealtWith(File(_stateFileOf(id)));
    final Map<String, Object?> question = {
      'id': id,
      'claudeSession': _event['session_id'],
      if (_event['agent_id'] != null) 'isOfSubagent': true,
      'title': await _sessionTitle(),
      'context': context,
      'questions': [
        {...questions.first, 'stepsHeldUp': await _stepsHeldUp()},
        ...questions.skip(1),
      ],
      'pictures': [
        for (final picture in pictures) {...picture}..remove('data'),
      ],
    };
    while (isProcessAlive(claudeProcessId) && !await isDealtWith()) {
      try {
        final Map<String, dynamic> kept = await feedbackService.put(
          _servedPathOf(id),
          question,
        );
        for (final index
            in kept['missingPictures'] as List<dynamic>? ?? const []) {
          await feedbackService.put('${_servedPathOf(id)}/pictures/$index', {
            'data': pictures[index as int]['data'],
          });
        }
        if (kept['answers'] case final Map<String, dynamic> answers) {
          await _close(id);
          return answers;
        }
      } on Exception {
        // Unreachable for now; the session can still be answered where it is.
      }
      await Future<void>.delayed(pollEvery);
    }
    await _close(id, isSessionOver: !await isDealtWith());
    return null;
  }

  /// A check for whether the tool call that needs permission has a result, which
  /// it gets once it was allowed or denied. Claude Code neither ends this hook
  /// then nor gives it the call's id, so the call is found in the transcript by
  /// its input, leaving out equal calls that were already over. The hook may be
  /// given more input than Claude wrote, such as a plan's text.
  Future<Future<bool> Function()> _permissionSettledCheck() async {
    final String mainTranscript = _event['transcript_path'] as String;
    final String? agentId = _event['agent_id'] as String?;
    final transcript = Transcript(
      agentId == null
          ? mainTranscript
          : path.join(
              mainTranscript.replaceFirst(RegExp(r'\.jsonl$'), ''),
              'subagents',
              'agent-${agentId.replaceFirst(RegExp('^agent-'), '')}.jsonl',
            ),
    );
    final toolInput = _event['tool_input'] as Map<String, dynamic>;
    Future<Set<String>> settledCalls() async {
      final calls = <String>{};
      final settled = <String>{};
      for (final entry in await transcript.entriesContaining('"tool_use')) {
        for (final part in Transcript.partsOf(entry)) {
          if (part['type'] == 'tool_result' &&
              calls.contains(part['tool_use_id'])) {
            settled.add(part['tool_use_id'] as String);
          }
          if (part['type'] != 'tool_use' ||
              part['name'] != _event['tool_name']) {
            continue;
          }
          final bool isThisCall = (part['input'] as Map<String, dynamic>)
              .entries
              .every(
                (input) => const DeepCollectionEquality().equals(
                  input.value,
                  toolInput[input.key],
                ),
              );
          if (isThisCall) calls.add(part['id'] as String);
        }
      }
      return settled;
    }

    final Set<String> alreadyOver = await settledCalls();
    return () async =>
        (await settledCalls()).difference(alreadyOver).isNotEmpty;
  }

  /// Whether someone can answer the prompt in the session. An unattended run
  /// (`claude -p`) is refused at once instead, and must not be held up by this
  /// hook.
  Future<bool> _isPromptShown() async {
    for (var attempt = 0; attempt < 5; attempt++) {
      final Map<String, dynamic> session = await _runningSession();
      if (session['hostSessionId'] != null || session['status'] == 'waiting') {
        return true;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return false;
  }

  /// Everything the call would do, a line or block for each input.
  String _requestText() {
    final toolInput = _event['tool_input'] as Map<String, dynamic>;
    return switch (_event['tool_name'] as String) {
      'ExitPlanMode' => toolInput['plan'] as String? ?? '',
      'Bash' => toolInput['command'] as String,
      final String tool => [
        tool,
        for (final input in toolInput.entries)
          '${input.key}: ${input.value is String ? input.value : jsonEncode(input.value)}',
      ].join('\n'),
    };
  }

  /// Lists a plan or permission prompt. Why it is denied, or null once it was
  /// settled in the session.
  ///
  /// It cannot be allowed from the service: every session on this machine can
  /// read the service's password, and so could approve its own requests.
  Future<String?> _reasonDenied() async {
    final bool isPlan = _event['tool_name'] == 'ExitPlanMode';
    final String requested = _requestText().trim();
    if (requested.isEmpty || !await _isPromptShown()) return null;
    // Answers are keyed by the question, so the request itself is part of it.
    final String question =
        '${isPlan ? 'Approve this plan in its session' : 'Allow this in its session'}, '
        'or turn it down here\n\n$requested';
    final String turnDown = isPlan ? 'Keep planning' : 'Deny';
    final Object? hostSessionId = (await _runningSession())['hostSessionId'];
    final Map<String, dynamic>? answers = await _ask([
      {
        'question': question,
        'header': isPlan ? 'Plan' : 'Permission',
        'multiSelect': false,
        'options': [
          {'label': turnDown},
        ],
        // Opens the session in the desktop app, which alone can allow it.
        if (hostSessionId != null)
          'sessionLink': 'claude://claude.ai/epitaxy/$hostSessionId',
      },
    ], isSettled: await _permissionSettledCheck());
    if (answers == null) return null;
    final Object? said = answers[question];
    if (said == turnDown) {
      return 'The user turned this down from Workbench'
          '${isPlan ? ' and wants you to keep planning' : ''}.';
    }
    return 'The user turned this down from Workbench, saying: $said';
  }
}
