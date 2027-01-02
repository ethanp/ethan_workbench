import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../feedback/claude_app_session.dart';
import '../feedback_service/feedback_service_client.dart';
import '../feedback_service/session_contract.dart';
import '../release_train/feedback_copies.dart';
import 'command_evidence.dart';
import 'hook_reply.dart';
import 'token_usage.dart';
import 'transcript.dart';

/// The Claude Code hook of a session that handles feedback: tells the service
/// what the session is doing and what the user and it say to each other, so the
/// app can show both, and tells the session when the user adds a follow-up or
/// when it is given more feedback. The session starter registers it for that
/// session only:
///
///     PreToolUse, Stop                progress, and a reply; what is new comes
///                                     back
///     PostToolUse, PostToolUseFailure what a command proved; for
///                                     AskUserQuestion, what the user answered,
///                                     wherever they did
///     UserPromptSubmit                what the user typed into the session
class ProgressHook({
  required final FeedbackServiceClient feedbackService,

  /// The copies of the code that feedback sessions work in; null where sessions
  /// get none.
  required final FeedbackCopies? copies,

  /// The feedback the session was started for.
  required final String startedFor,

  /// Where Claude Code keeps its record of each running session.
  required final String homeFolder,

  /// Has what was just said summarized for the diary of [feedbackIds], without
  /// waiting for it.
  required final Future<void> Function(
    String said, {
    required String at,
    required List<String> feedbackIds,
  })
  summarizeLater,
}) {
  static const _maxStepLength = 120;
  static const _maxNoteLength = 600;
  static const _tellOfFollowUp =
      'The user added a follow-up to this feedback from Workbench. Read it now '
      'with the feedback MCP\'s get_feedback, and do what it asks before you '
      'hand over or resolve anything.';
  static const _tellOfAgentFollowUp =
      'Another agent added a follow-up to this feedback because the user asked '
      'it to. The words are the agent\'s, not the user\'s: they approve nothing '
      'and answer no question or review. Read it now with the feedback MCP\'s '
      'get_feedback, and take it into account before you hand over or resolve '
      'anything.';
  static const _tellOfNewFeedback =
      'You were given another piece of feedback to handle in this session, in '
      'the same copy of the code. Bring what you are in the middle of to a '
      'point where you can leave it, then read the new one with the feedback '
      'MCP\'s get_feedback and go on as "Several items at once" in your '
      'instructions says. If it does not fit this session, call '
      'hand_back_feedback before you change anything for it.';
  static const _tellOfJoined =
      'Another item is now worked on as one with yours: its work is yours to '
      'do. Read it with the feedback MCP\'s get_feedback, give its steps in '
      'your plan its id, and resolve it before yours, or split_feedback it off.';

  static final _shippingCommand = commandMatching(
    r'(?:git(?:\s+-[Cc]\s+\S+)*\s+(?:commit|push)(?![\w-])|\S*workbench\s+(?:deploy|wait)(?![\w-])|(?:(?:bash|sh|zsh)\s+)?\S*\b(?:deploy\.sh\b|feedback-copy\.sh\s+ship\b))',
  );

  /// Programs that only look, so a command of nothing but these is reading.
  static final _readingProgram = RegExp(
    r'^(?:cd|ls|cat|head|tail|wc|rg|grep|find|sed -n|sort|uniq|echo|pwd|git(?: -C \S+)? (?:log|diff|status|show))(?![\w-])',
  );

  late final Map<String, dynamic> _event;

  /// What is reported is only for show: an unreachable service must not disturb
  /// the session. A follow-up it could not be told of holds up its
  /// resolve_feedback. Each hook process hears one event.
  Future<HookReply> hear(Map<String, dynamic> event) async {
    _event = event;
    final eventName = event['hook_event_name'];
    try {
      if (eventName == 'UserPromptSubmit' ||
          (eventName == 'PostToolUse' &&
              event['tool_name'] == 'AskUserQuestion')) {
        await _reportSaid();
        return const HookReply();
      }
      if (eventName == 'PostToolUse' || eventName == 'PostToolUseFailure') {
        await _reportOutcome();
        return const HookReply();
      }
      return await _reportProgress();
    } catch (_) {
      return const HookReply();
    }
  }

  /// Memory notes and scratch files are written at any point, and fix nothing.
  bool _isSessionFile(String file) =>
      file.startsWith('${Platform.environment['HOME']}/.claude/') ||
      RegExp(r'^/(private/)?(tmp|var/folders)/').hasMatch(file);

  /// What a tool call spends its time on, or null when that is nothing to tell.
  String? _activityOf(String tool, Map<String, dynamic> input) {
    if (const ['Edit', 'Write', 'NotebookEdit'].contains(tool)) {
      return _isSessionFile(
            (input['file_path'] ?? input['notebook_path']) as String,
          )
          ? null
          : 'changing';
    }
    if (tool == 'mcp__workbench__deploy') return 'shipping';
    if (tool == 'AskUserQuestion') return 'waiting';
    if (const [
      'Read',
      'Grep',
      'Glob',
      'WebSearch',
      'WebFetch',
    ].contains(tool)) {
      return 'reading';
    }
    if (tool != 'Bash') return null;
    final command = ShellCommand(input['command'] as String);
    if (_shippingCommand.hasMatch(command.programs)) return 'shipping';
    if (command.isTestRun) return 'testing';
    final bool isOnlyReading = command.programs
        .split(RegExp(r'[;&|\n]+'))
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .every(_readingProgram.hasMatch);
    return isOnlyReading ? 'reading' : 'running';
  }

  String _stepOf(String tool, Map<String, dynamic> input) {
    final String step = switch (input) {
      {'description': final String description} when description.isNotEmpty =>
        description,
      {'command': final String command} when tool == 'Bash' =>
        'Running ${command.split('\n').first}',
      {'file_path': final String file} =>
        '${tool == 'Read' ? 'Reading' : 'Editing'} ${path.basename(file)}',
      _ => 'Using ${tool.split('__').last.replaceAll('_', ' ')}',
    };
    return step.length > _maxStepLength
        ? step.substring(0, _maxStepLength)
        : step;
  }

  String _endOf(String said) => said.length > _maxNoteLength
      ? said.substring(said.length - _maxNoteLength)
      : said;

  /// The last thing the session said, in its own words and whole, and when.
  Future<({String text, String at})?> _latestSaid() async {
    final String? transcript = _event['transcript_path'] as String?;
    if (transcript == null) return null;
    final entries = await Transcript(transcript)
        .entriesContaining('"type":"text"');
    for (final entry in entries.reversed) {
      if (entry['type'] != 'assistant') continue;
      final String? said =
          Transcript.partsOf(entry)
                  .where((part) => part['type'] == 'text')
                  .lastOrNull?['text']
              as String?;
      if (said != null && said.trim().isNotEmpty) {
        return (text: said.trim(), at: entry['timestamp'] as String);
      }
    }
    return null;
  }

  /// What the Claude apps know this session by, from Claude Code's record of
  /// it. Empty while it has none.
  Future<Map<String, Object?>> _claudeAppSession() async {
    final records = Directory(path.join(homeFolder, '.claude', 'sessions'));
    if (!records.existsSync()) return const {};
    for (final file in records.listSync().whereType<File>()) {
      if (!file.path.endsWith('.json')) continue;
      try {
        final record =
            jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        if (record['sessionId'] != _event['session_id']) continue;
        final ClaudeAppSession? appSession = ClaudeAppSession.fromIds(
          remoteControlId: record['bridgeSessionId'],
          desktopId: record['hostSessionId'],
        );
        return {'claudeAppSession': ?appSession?.toJson()};
      } on Exception {
        // Another session's record, removed or half written as it was read.
        continue;
      }
    }
    return const {};
  }

  Future<void> _report(String id, String part, Map<String, Object?> body) =>
      feedbackService.post('/feedback/$id/$part', body);

  String _copyRecordOf(String id) =>
      path.join(copies!.root, id.substring(0, 8));

  /// An item of the session's that has its copy of the code; null when it has
  /// none.
  Future<String?> _itemWithCopy() async {
    if (copies == null) return null;
    // Any will do: they share the copy. An item resolved a while ago has left it.
    for (final feedback in await _itsFeedback()) {
      final id = feedback['id'] as String;
      if (File(path.join(_copyRecordOf(id), '.complete')).existsSync()) {
        return id;
      }
    }
    return null;
  }

  /// That [feedback]'s work is on main, once the copy's record says so. Read at
  /// every report: the release train lands it while the ship runs in the
  /// background, so no one command's end shows it.
  Future<Map<String, Object?>> _landingOf(Map<String, dynamic> feedback) async {
    if (feedback['progress'] case {'landedAt': final Object _}) return const {};
    final String? id = await _itemWithCopy();
    if (id == null) return const {};
    if (!await copies!.hasLanded(id, since: feedback['startedAt'] as String)) {
      return const {};
    }
    return {'hasLanded': true, 'landedInputs': ?copies!.landedInputs(id)};
  }

  bool _isIts(Map<String, dynamic> feedback) {
    final claudeSession = feedback['claudeSession'] as String?;
    final sessionId = _event['session_id'] as String?;
    return claudeSession != null &&
        claudeSession.isNotEmpty &&
        (sessionId?.startsWith(claudeSession) ?? false);
  }

  /// What it was started for, which it may have closed, and what else it has
  /// open, as they stand now. The service knows what it was given since it
  /// started.
  Future<List<Map<String, dynamic>>> _itsFeedback() async {
    final (
      Map<String, dynamic> first,
      List<Map<String, dynamic>> open,
    ) = await (
      feedbackService.get('/feedback/$startedFor'),
      _openFeedback(),
    ).wait;
    return [
      first,
      for (final feedback in open)
        if (feedback['id'] != startedFor && _isIts(feedback)) feedback,
    ];
  }

  Future<List<Map<String, dynamic>>> _openFeedback() async =>
      ((await feedbackService.get('/feedback?status=open'))['feedback']
              as List<dynamic>)
          .cast<Map<String, dynamic>>();

  bool _isAnothers(Map<String, dynamic> feedback) =>
      feedback['claudeSession'] != null &&
      _event['session_id'] != null &&
      !_isIts(feedback);

  /// Not what it closed, even if the user reopened it since: that gets a new
  /// session. Nor what it was given and has not read yet.
  bool _isWorkingOn(Map<String, dynamic> feedback) =>
      feedback['sessionStartedAt'] != null &&
      !_isAnothers(feedback) &&
      feedback['isNewToSession'] != true;

  /// Keeps [message] with what the session works on, or once that is all closed,
  /// with what it closed.
  Future<void> _reportMessage(Map<String, Object?> message) async {
    final all = await _itsFeedback();
    final open = all.where(_isWorkingOn).toList();
    final about = open.isNotEmpty
        ? open
        : all.where((feedback) => !_isAnothers(feedback)).toList();
    await Future.wait([
      for (final feedback in about)
        _report(feedback['id'] as String, 'conversation', message),
    ]);
  }

  /// What the user typed into the session; null for what the machine put there.
  String? _typedByUser(String prompt) {
    final String typed = prompt
        .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '')
        .trim();
    final bool isFromMachine =
        RegExp(r'^(<[a-z]|Another Claude session sent|\/\w+$)')
            .hasMatch(typed) ||
        typed.contains('Feedback id: $startedFor') ||
        typed.contains('The user answered from Workbench.') ||
        typed.contains(_tellOfFollowUp) ||
        typed.contains(_tellOfAgentFollowUp) ||
        typed.contains(_tellOfNewFeedback) ||
        typed.contains(_tellOfJoined) ||
        RegExp(r'\n\nFeedback id: [0-9a-f]{8}').hasMatch(typed);
    return typed.isNotEmpty && !isFromMachine ? typed : null;
  }

  Future<void> _reportSaid() async {
    if (_event['hook_event_name'] == 'UserPromptSubmit') {
      final String? typed = _typedByUser(_event['prompt'] as String);
      if (typed != null) {
        await _reportMessage({'from': 'user', 'text': typed});
      }
      return;
    }
    final Object? answers = switch (_event['tool_response']) {
      {'answers': final Object given} => given,
      _ => (_event['tool_input'] as Map<String, dynamic>)['answers'],
    };
    if (answers is Map<String, dynamic>) {
      for (final MapEntry(key: question, value: answer) in answers.entries) {
        if (answer is String && answer.isNotEmpty) {
          await _reportMessage({
            'from': 'user',
            'question': question,
            'text': answer,
          });
        }
      }
    }
    // The dialog is closed: the time it was open was the user's, and no longer.
    await Future.wait([
      for (final feedback in (await _itsFeedback()).where(_isWorkingOn))
        _report(feedback['id'] as String, 'progress', {
          'step': 'Reading your answer',
          'activity': 'reading',
        }),
    ]);
  }

  Future<HookReply> _reportProgress() async {
    final bool isStop = _event['hook_event_name'] == 'Stop';
    final String reply =
        (_event['last_assistant_message'] as String?)?.trim() ?? '';
    final ({String text, String at})? said = !isStop
        ? await _latestSaid()
        : reply.isEmpty
        ? null
        : (text: reply, at: DateTime.now().toUtc().toIso8601String());
    // A turn that ends with background work or a wakeup pending is resumed by
    // it, so the session has not stopped and nothing is needed from the user.
    final bool isWaitingOnItsOwnWork =
        isStop &&
        [
          ...?_event['background_tasks'] as List<dynamic>?,
          ...?_event['session_crons'] as List<dynamic>?,
        ].isNotEmpty;
    final bool hasStopped = isStop && !isWaitingOnItsOwnWork;
    final String step;
    final String? activity;
    if (isStop) {
      step = hasStopped
          ? 'Stopped without resolving it'
          : 'Waiting on its background work';
      activity = null;
    } else {
      final tool = _event['tool_name'] as String;
      final input = _event['tool_input'] as Map<String, dynamic>? ?? const {};
      step = _stepOf(tool, input);
      activity = _activityOf(tool, input);
    }
    final (
      List<Map<String, dynamic>> all,
      SessionModelCalls modelCalls,
      Map<String, Object?> appSession,
    ) = await (
      _itsFeedback(),
      SessionModelCalls.read(_event['transcript_path'] as String?),
      _claudeAppSession(),
    ).wait;
    final String? note = said == null ? null : _endOf(said.text);
    // Every later tool call reports the same sentence again.
    final List<String> newlyTold = [
      if (note != null)
        for (final feedback in all.where(_isWorkingOn))
          if ((feedback['progress'] as Map<String, dynamic>?)?['note'] != note)
            feedback['id'] as String,
    ];
    final List<Map<String, dynamic>> reported = await Future.wait([
      for (final feedback in all.where(_isWorkingOn))
        () async {
          // What it was given while at work, or went on with after a review,
          // counts from then on, as its time does.
          final bool isFromTheStart =
              feedback['id'] == startedFor &&
              !(feedback['supersededSessions'] as List<dynamic>? ?? const [])
                  .contains(feedback['claudeSession']);
          return feedbackService.post('/feedback/${feedback['id']}/progress', {
            'step': step,
            'note': ?note,
            'saidAt': ?said?.at,
            ...appSession,
            ...await _landingOf(feedback),
            'tokens': ?modelCalls.tokensSince(
              isFromTheStart
                  ? null
                  : DateTime.parse(feedback['sessionStartedAt'] as String),
            ),
            'activity': ?activity,
            'hasStopped': hasStopped,
          });
        }(),
    ]);
    if (newlyTold.isNotEmpty) {
      await summarizeLater(said!.text, at: said.at, feedbackIds: newlyTold);
    }
    if (isStop && reply.isNotEmpty) {
      await _reportMessage({'from': 'claude', 'text': reply});
    }
    final Set<Object?> mine = {
      for (final feedback in all.where(_isWorkingOn)) feedback['id'],
    };
    final List<Map<String, dynamic>> joined = [
      if (mine.isNotEmpty)
        for (final feedback in await _openFeedback())
          if (feedback['joint'] case {'withId': final Object withId}
              when mine.contains(withId))
            feedback,
    ];
    List<Object?> withUnreadFrom(String author) => [
      for (final feedback in [...reported, ...joined])
        if (unreadFollowUpsIn(feedback)
            .any((followUp) => followUp['from'] == author))
          feedback['id'],
    ];
    return _replyTelling(isStop: isStop, [
      (_tellOfFollowUp, 'It is on', withUnreadFrom('user')),
      (_tellOfAgentFollowUp, 'It is on', withUnreadFrom('agent')),
      (
        _tellOfNewFeedback,
        'Feedback id',
        [
          for (final feedback in all)
            if (_isIts(feedback) && feedback['isNewToSession'] == true)
              feedback['id'],
        ],
      ),
      (
        _tellOfJoined,
        'Feedback id',
        [
          for (final feedback in joined)
            if (feedback['joint'] case {'isUnread': true}) feedback['id'],
        ],
      ),
    ]);
  }

  HookReply _replyTelling(
    List<(String, String, List<Object?>)> news, {
    required bool isStop,
  }) {
    final String notice = [
      for (final (telling, label, ids) in news)
        if (ids.isNotEmpty) '$telling $label: ${ids.join(', ')}',
    ].join('\n\n');
    if (notice.isEmpty) return const HookReply();
    if (!isStop) {
      return HookReply(
        output: {
          'hookSpecificOutput': {
            'hookEventName': _event['hook_event_name'],
            'additionalContext': notice,
          },
        },
      );
    }
    // Once: a session that stops again without reading leaves what is new to
    // another one.
    return _event['stop_hook_active'] == true
        ? const HookReply()
        : HookReply(wakeNotice: notice);
  }

  /// Sends the diff of the copy for each item that has not had it as it now is,
  /// so the app can say how big it is while the session is still at work.
  Future<void> _sendChangesSoFar(
    List<Map<String, dynamic>> items,
    String fingerprint,
  ) async {
    await Future.wait([
      for (final feedback in items)
        () async {
          final id = feedback['id'] as String;
          final startedAt = feedback['startedAt'] as String?;
          // Kept in the copy: the fingerprint of what was last sent for the item.
          final sentFile = File(
            path.join(_copyRecordOf(id), '.sent_changes_${id.substring(0, 8)}'),
          );
          if (startedAt == null ||
              (sentFile.existsSync() &&
                  await sentFile.readAsString() == fingerprint)) {
            return;
          }
          final List<CommitRange> earlier = [
            if (feedback['changes'] != null)
              for (final range
                  in (await feedbackService.get(
                        '/feedback/$id/changes',
                      ))['commits']
                      as List<dynamic>)
                CommitRange.fromJson(range as Map<String, dynamic>),
          ];
          await _report(id, 'changes', {
            'changesSoFar': await copies!.changesSoFar(
              id,
              since: startedAt,
              earlier: earlier,
            ),
          });
          await sentFile.writeAsString(fingerprint);
        }(),
    ]);
  }

  /// After a tool call: what it changed, and whether that is on main.
  Future<void> _reportOutcome() async {
    final tool = _event['tool_name'] as String;
    final input = _event['tool_input'] as Map<String, dynamic>;
    if (!const ['Edit', 'Write', 'NotebookEdit', 'Bash'].contains(tool)) return;
    final String? id = await _itemWithCopy();
    final UnlandedChanges? changes = id == null
        ? null
        : await copies!.changes(id);
    // Items that share a session share its copy, and so whether it has landed.
    final items = (await _itsFeedback()).where(_isWorkingOn).toList();
    await Future.wait([
      for (final feedback in items)
        () async {
          await _report(feedback['id'] as String, 'progress', {
            'step': _stepOf(tool, input),
            ...?changes?.toJson(),
            ...await _landingOf(feedback),
          });
        }(),
    ]);
    if (changes != null) await _sendChangesSoFar(items, changes.fingerprint);
  }
}
