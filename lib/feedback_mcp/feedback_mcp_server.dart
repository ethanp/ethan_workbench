import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../feedback_service/campaign.dart';
import '../feedback_service/feedback_service_client.dart';
import '../feedback_service/random_id.dart';
import '../feedback_service/session_contract.dart';
import '../mcp/stdio_mcp_server.dart';
import '../release_train/feedback_copies.dart';
import 'feedback_text.dart';
import 'reply_pictures.dart';

/// The MCP server through which Claude Code works on the feedback that apps sent
/// to the feedback service.
class FeedbackMcpServer({
  required final FeedbackServiceClient feedbackService,

  /// The copies of the code that feedback sessions work in; null where sessions
  /// get none.
  required final FeedbackCopies? copies,
}) extends StdioMcpServer {
  static const _nowDo = {
    'design':
        'Make $designCount different designs and call review_designs. Change no app code yet.',
    'pick': 'It waits for the user to pick a design. Nothing to do.',
    'build': 'Build what the user\'s last answer asks for, without committing or deploying, then call review_build.',
    'review': 'It waits for the user to review what was built. Nothing to do.',
    'ship':
        'The user approved the build. Commit it as it is and call ship_feedback. '
        'If the user has asked for a change since, make it and call review_build again instead.',
  };
  static const _handedOver =
      'The user has it now, in Workbench. End your turn: when they answer, you '
      'are woken to go on, or a new session does if that takes long. Leave the '
      'code as it is.';
  static const _idProperty = {
    'type': 'string',
    'description': 'Id from list_feedback.',
  };
  static const _runFoldersProperty = {
    'type': 'array',
    'items': {'type': 'string'},
    'description':
        'The folder of each journey run it rests on, as `journeys run` and '
        '`journeys replay` print them. Their figures are read from there.',
  };
  static const _objectiveMetProperty = {
    'type': 'string',
    'description':
        'Only once the journeys show the campaign\'s whole objective is met: '
        'which ones, and how. It ends a campaign at level Campaign.',
  };
  static const _textProperty = {'type': 'string'};

  @override
  String get serverName => 'feedback';

  @override
  String get instructions =>
      'Feedback the user sent from inside their own apps while using them. Call '
      'list_feedback when asked about feedback, then get_feedback to see the '
      'screenshot before changing anything. Call send_feedback only when the '
      'user asks to file some. Call start_feedback when you begin on an item: it '
      'then reads as in progress, so the user and other sessions can see it is '
      'taken. The user can add a follow-up at any time, also to an item that was '
      'resolved, which reopens it. Resolve an item only once its fix is made and '
      'checked, or the user says to drop it.';

  String _pathOf(Object? id) =>
      '/feedback/${Uri.encodeComponent(id as String)}';

  McpTool _tool(
    String name,
    String description, {
    Map<String, Object?> properties = const {'id': _idProperty},
    List<String> required = const ['id'],
    bool isReadOnly = false,
    required Future<McpToolResult> Function(Map<String, dynamic> arguments) run,
  }) => McpTool(
    name: name,
    description: description,
    properties: properties,
    required: required,
    isReadOnly: isReadOnly,
    run: run,
  );

  Future<List<Map<String, dynamic>>> _listed(Map<String, String> query) async =>
      ((await feedbackService.get(
                '/feedback?${Uri(queryParameters: query).query}',
              ))['feedback']
              as List<dynamic>)
          .cast<Map<String, dynamic>>();

  Future<String?> _base64Of(Object? file) async => file == null
      ? null
      : base64Encode(await File(file as String).readAsBytes());

  Future<McpToolResult> _list(Map<String, dynamic> arguments) async {
    final found = await _listed({
      'status': arguments['status'] as String? ?? 'open',
      'app': ?arguments['app'] as String?,
    });
    return McpToolResult.text(
      found.isEmpty
          ? 'No feedback.'
          : found.map((feedback) => feedback.described).join('\n\n'),
    );
  }

  Future<McpToolResult> _send(Map<String, dynamic> arguments) async {
    final String servedPath = '/feedback/${randomId()}';
    await feedbackService.put(servedPath, {
      // Apps send their name lowercased.
      'app': (arguments['app'] as String).trim().toLowerCase(),
      'message': arguments['message'],
      'sentAt': DateTime.now().toUtc().toIso8601String(),
      'platform': 'MCP',
      'ownSession': true,
      'designFirst': ?arguments['designFirst'],
      'urgent': ?arguments['urgent'],
      'pictures': await Future.wait([
        for (final file
            in arguments['picturePaths'] as List<dynamic>? ?? const [])
          () async {
            return {'pngBase64': await _base64Of(file)};
          }(),
      ]),
    });
    return McpToolResult.text(
      (await feedbackService.get(servedPath)).described,
    );
  }

  Future<McpToolResult> _getCampaign(Map<String, dynamic> arguments) async {
    final List<Campaign> campaigns = [
      for (final campaign
          in (await feedbackService.get('/campaigns'))['campaigns']
              as List<dynamic>)
        Campaign.fromJson(campaign as Map<String, dynamic>),
    ];
    final Campaign? campaign = campaigns
        .where((each) => each.id == arguments['id'])
        .firstOrNull;
    if (campaign == null) {
      return McpToolResult.text(
        'No campaign ${arguments['id']}',
        isError: true,
      );
    }
    String line(Opportunity opportunity) {
      final String decided = opportunity.outcome?.worked == false
          ? ' (did not work: ${opportunity.outcome!.why})'
          : opportunity.dismissedAt != null
          ? ' (dismissed by the user'
                '${opportunity.dismissedReason.isEmpty ? '' : ': ${opportunity.dismissedReason}'})'
          : opportunity.outcome != null
          ? ' (worked: ${opportunity.outcome!.why})'
          : opportunity.filedItemId != null
          ? ' (filed as ${opportunity.filedItemId}'
                '${opportunity.progress == null ? '' : ', ${opportunity.progress!.said.toLowerCase()}'})'
          : '';
      return '- ${opportunity.kind.name}: ${opportunity.title}$decided '
          '[${opportunity.id}]';
    }

    return McpToolResult.text(
      [
        'Objective: ${campaign.objective}',
        'Level: ${campaign.level.said}'
            '${campaign.isIdleCycle ? ', an idle cycle' : ''}',
        'App: ${campaign.appCaption}',
        if (campaign.level == CampaignLevel.campaign)
          'Round: ${campaign.rounds} of ${campaign.limits.rounds}; '
              '${campaign.timeWorked.inMinutes} minutes of '
              '${campaign.limits.hours} hours of work used'
        else
          'Round: ${campaign.rounds}',
        if (campaign.notes.isNotEmpty) ...[
          'What the user said to it, the latest last. It wins over the '
              'objective:',
          for (final note in campaign.notes) '- $note',
        ],
        if (campaign.account.isNotEmpty) ...[
          'Results so far:',
          for (final line in campaign.account)
            '- ${line.kind.said}: ${line.text}',
        ],
        if (campaign.opportunities.isNotEmpty) ...[
          'Found so far:',
          ...campaign.opportunities.map(line),
        ],
        if (campaign.learned.isNotEmpty) 'Learned: ${campaign.learned}',
        'Dismissed or filed in other campaigns on it (do not report again):',
        for (final other in campaigns)
          if (other.id != campaign.id &&
              other.app == campaign.app &&
              other.isFactory == campaign.isFactory)
            for (final opportunity in other.opportunities)
              if (opportunity.dismissedAt != null ||
                  opportunity.filedItemId != null)
                line(opportunity),
      ].join('\n'),
    );
  }

  Future<McpToolResult> _reportOpportunities(
    Map<String, dynamic> arguments,
  ) async {
    await feedbackService.put('/campaigns/${arguments['id']}/opportunities', {
      'opportunities': [
        for (final opportunity
            in (arguments['opportunities'] as List<dynamic>)
                .cast<Map<String, dynamic>>())
          {
            ...opportunity,
            if (opportunity['runFolders'] case final List<dynamic> folders)
              'runs': await _journeyRuns(folders),
          }..remove('runFolders'),
      ],
      'learned': ?arguments['learned'],
      'objectiveMet': ?arguments['objectiveMet'],
    });
    return McpToolResult.text('Recorded.');
  }

  /// What the journey runs in [folders] recorded. Read here rather than told by
  /// the session, so that a campaign's figures are the runs' own.
  Future<List<Object?>> _journeyRuns(List<dynamic> folders) => Future.wait([
    for (final folder in folders)
      () async {
        return jsonDecode(
          await File(path.join(folder as String, 'run.json')).readAsString(),
        );
      }(),
  ]);

  Future<McpToolResult> _reportOutcome(Map<String, dynamic> arguments) async {
    await feedbackService.post(
      '/campaigns/${arguments['id']}/opportunities/'
      '${arguments['opportunityId']}/outcome',
      {
        'worked': arguments['worked'],
        'why': arguments['why'],
        'before': ?arguments['before'],
        'after': ?arguments['after'],
        'guide': ?arguments['guide'],
        'objectiveMet': ?arguments['objectiveMet'],
        if (arguments['runFolders'] case final List<dynamic> folders)
          'runs': await _journeyRuns(folders),
      },
    );
    return McpToolResult.text('Recorded.');
  }

  Future<McpToolResult> _get(Map<String, dynamic> arguments) async {
    final id = arguments['id'] as String;
    final String servedPath = _pathOf(id);
    final feedback = await feedbackService.get(servedPath);
    final reply = ReplyWithPictures(id)..addText(feedback.described);
    if (feedback['takenBackAt'] != null) {
      // A session may have been told of it just before the user took it back.
      reply.addText(
        'If you were given this while at work on something else, it is no '
        'longer yours: do nothing for it, and go on with the rest.',
      );
    }
    Future<void> addPicture(String route) async {
      final picture = await feedbackService.send('GET', '$servedPath/$route');
      reply.addPicture(
        route: route,
        bytes: picture.bodyBytes,
        mimeType: picture.headers['content-type']!,
      );
    }

    if (feedback['screenshotMarkup'] != null) {
      reply.addText(
        'The user marked up the screenshot. Coordinates are pixels of the first '
        'image; croppedFrom places that image on the full screen.\n'
        '${jsonEncode(feedback['screenshotMarkup'])}',
      );
    }
    if (feedback['hasScreenshot'] == true) await addPicture('screenshot');
    if (feedback['hasMarkedScreenshot'] == true) {
      reply.addText('The same image with the numbered marks drawn on it:');
      await addPicture('marked-screenshot');
    }
    await _addAttachedPictures(reply, feedback['pictures'], addPicture);
    if (feedback['designFirst'] == true && feedback['status'] != 'resolved') {
      await _addDesignFirst(reply, feedback, addPicture);
    }
    if (feedback.saidSince case final said?) {
      reply.addText(said.heading);
      for (final (line, message) in said.messages) {
        reply.addText(line);
        if (message['kind'] == 'followUp') {
          await _addAttachedPictures(reply, message['pictures'], addPicture);
        }
      }
    }
    await _addJoint(reply, feedback);
    if (feedback.newsToMarkRead case final messageIds?) {
      await feedbackService.post('$servedPath/read', {
        'messageIds': messageIds,
      });
    }
    return McpToolResult(await reply.withinTheLimit());
  }

  /// The pictures the user attached to what they sent or said.
  Future<void> _addAttachedPictures(
    ReplyWithPictures reply,
    Object? pictures,
    Future<void> Function(String route) addPicture,
  ) async {
    for (final picture
        in (pictures as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>()) {
      final Object? markup = picture['markup'];
      reply.addText(
        '${picture['label']} from the user'
        '${markup == null ? '' : ', marked up in pixels of it: ${jsonEncode(markup)}'}',
      );
      await addPicture('pictures/${picture['file']}');
      if (picture['markedFile'] != null) {
        reply.addText('The same with the numbered marks drawn on it:');
        await addPicture('pictures/${picture['markedFile']}');
      }
    }
  }

  /// What the user asked to see first, what they answered, and what to do now.
  Future<void> _addDesignFirst(
    ReplyWithPictures reply,
    Map<String, dynamic> feedback,
    Future<void> Function(String route) addPicture,
  ) async {
    reply.addText(
      'DESIGN FIRST. The user wants to approve a design before it is built, and '
      'the build before it ships.\nNow: ${_nowDo[feedback['designFirstStep']]}',
    );
    final review = feedback['designReview'] as Map<String, dynamic>?;
    if (review != null && review['answeredAt'] != null) {
      final options = (review['options'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final Object? answer = review['answer'];
      final picked = options
          .where((option) => option['label'] == answer)
          .firstOrNull;
      reply.addText(
        picked != null
            ? 'The user picked the design "${picked['label']}": ${picked['description']}'
            : 'The user picked none as it is, and wrote: $answer\n'
                  'They see the designs numbered as below. If that settles the '
                  'design, build it. If it asks for other ideas, call '
                  'review_designs again. The designs were:\n'
                  '${[for (final (index, option) in options.indexed) '${index + 1}. ${option['label']}: ${option['description']}'].join('\n')}',
      );
      for (final picture
          in (review['pictures'] as List<dynamic>)
              .cast<Map<String, dynamic>>()) {
        if (picked != null && picture['option'] != picked['label']) continue;
        reply.addText('Design "${picture['option']}":');
        await addPicture('pictures/${picture['file']}');
      }
    }
    if (feedback['buildReview'] case {
      'answeredAt': final Object _,
      'context': final Object? built,
      'answer': final Object? answer,
    }) {
      reply.addText('About what was built ($built) the user answered: $answer');
    }
  }

  /// What [feedback] is worked as one with, either way round.
  Future<void> _addJoint(
    ReplyWithPictures reply,
    Map<String, dynamic> feedback,
  ) async {
    if (feedback['joint'] case final Map<String, dynamic> joint) {
      final Object? reason = joint['reason'];
      reply.addText(
        'Worked as one with ${joint['withId']}'
        '${reason == null ? '' : ' ($reason)'}: its session does this one too.',
      );
      return;
    }
    final joined = [
      for (final other in await _listed({'status': 'open'}))
        if (other['joint'] case {'withId': final Object withId}
            when withId == feedback['id'])
          other,
    ];
    if (joined.isEmpty) return;
    String beginningOf(String message) =>
        message.length > 200 ? message.substring(0, 200) : message;
    reply.addText(
      'Worked as one with this, so yours to do too. Ship or resolve each before '
      'this one, or split_feedback it off:\n'
      '${[for (final other in joined) '  ${other['id']}: ${other['summary'] ?? beginningOf(other['message'] as String)}'].join('\n')}',
    );
  }

  Future<McpToolResult> _join(Map<String, dynamic> arguments) async {
    final id = arguments['id'] as String;
    final into = arguments['into'] as String;
    await copies?.check(id);
    await feedbackService.post('${_pathOf(id)}/join', {
      'withId': into,
      'reason': ?arguments['reason'],
    });
    // So that resolving it checks the copy its work is now in.
    String unshared = '';
    try {
      await copies?.join(id, into);
    } on Exception catch (problem) {
      unshared = ' Its copy stays its own: $problem';
    }
    return McpToolResult.text(
      'Recorded: $id is worked as one with $into.$unshared',
    );
  }

  Future<McpToolResult> _requestReview(
    Map<String, dynamic> arguments,
    Map<String, Object?> review,
  ) async {
    await feedbackService.post('${_pathOf(arguments['id'])}/review', review);
    return McpToolResult.text(_handedOver);
  }

  Future<McpToolResult> _reviewDesigns(Map<String, dynamic> arguments) async {
    final designs = (arguments['designs'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    return _requestReview(arguments, {
      'kind': 'design',
      'question': 'Which design should be built?',
      'context': arguments['need'],
      'options': [
        for (final design in designs)
          {'label': design['name'], 'description': design['idea']},
      ],
      'pictures': [
        for (final design in designs)
          {
            'label': design['name'],
            'option': design['name'],
            'data': await _base64Of(design['imagePath']),
          },
      ],
    });
  }

  Future<McpToolResult> _reviewBuild(Map<String, dynamic> arguments) async =>
      _requestReview(arguments, {
        'kind': 'build',
        'question': 'Is this ready to ship?',
        'context': arguments['summary'],
        'options': [
          {
            'label': shipItAnswer,
            'description': 'Commit, push and deploy it. To change something first, write it below.',
          },
        ],
        'pictures': [
          for (final screenshot
              in (arguments['screenshots'] as List<dynamic>)
                  .cast<Map<String, dynamic>>())
            {
              'label': screenshot['label'],
              'data': await _base64Of(screenshot['imagePath']),
            },
        ],
      });

  Future<Map<String, Object?>> _fixPictures(
    Map<String, dynamic> arguments,
  ) async => {
    'beforeScreenshotPngBase64': ?await _base64Of(
      arguments['beforeScreenshotPath'],
    ),
    'afterScreenshotPngBase64': ?await _base64Of(
      arguments['afterScreenshotPath'],
    ),
  };

  Future<McpToolResult> _ship(Map<String, dynamic> arguments) async {
    final id = arguments['id'] as String;
    await copies?.checkCommitted(id);
    await feedbackService.post('${_pathOf(id)}/ship', {
      'apps': arguments['apps'],
      'resolution': arguments['resolution'],
      'changeSummary': arguments['changeSummary'],
      'preApprovalQuote': ?arguments['preApprovalQuote'],
      ...await _fixPictures(arguments),
    });
    return McpToolResult.text(
      'The factory has it. End your turn: it lands, installs and resolves it, '
      'and starts a new session only if that fails.',
    );
  }

  /// The combined diff of the code the feedback put on main, for the user to
  /// read in the app. Null when no copy of the code landed any.
  Future<Map<String, Object>?> _landedChanges(String id) async {
    final FeedbackCopies? copies = this.copies;
    if (copies == null) return null;
    final String servedPath = _pathOf(id);
    final feedback = await feedbackService.get(servedPath);
    final startedAt = feedback['startedAt'] as String?;
    if (startedAt == null) return null;
    return copies.landedChanges(
      id,
      since: startedAt,
      earlier: [
        if (feedback['changes'] != null)
          for (final range
              in (await feedbackService.get('$servedPath/changes'))['commits']
                  as List<dynamic>)
            CommitRange.fromJson(range as Map<String, dynamic>),
      ],
    );
  }

  Future<McpToolResult> _resolve(Map<String, dynamic> arguments) async {
    final id = arguments['id'] as String;
    if (arguments['isDropped'] != true) await copies?.check(id);
    // Its diff is worth less than the resolution, which goes through without it.
    Map<String, Object>? changes;
    String changesLost = '';
    try {
      changes = await _landedChanges(id);
    } on Exception catch (problem) {
      changesLost = '\nIts diff was not kept: $problem';
    }
    final resolved = await feedbackService.post('${_pathOf(id)}/resolve', {
      'changes': ?changes,
      'resolution': arguments['resolution'],
      'changeSummary': arguments['changeSummary'],
      'isDropped': ?arguments['isDropped'],
      'preApprovalQuote': ?arguments['preApprovalQuote'],
      ...await _fixPictures(arguments),
    });
    return McpToolResult.text('${resolved.described}$changesLost');
  }

  @override
  late final List<McpTool> tools = [
    _tool(
      'list_feedback',
      'List feedback sent from the apps, oldest first. Screenshots come from get_feedback.',
      properties: {
        'app': {
          'type': 'string',
          'description': 'Only this app, by the name in the listing.',
        },
        'status': {
          'type': 'string',
          'enum': ['open', 'resolved', 'all'],
          'description': 'Default open: waiting or in progress.',
        },
      },
      required: [],
      isReadOnly: true,
      run: _list,
    ),
    _tool(
      'send_feedback',
      'File new feedback, as an app does, when the user asks for it. It gets a '
          'session of its own, which fixes, ships and resolves it without the '
          'user. That session sees only what is sent here, so write the message '
          'to stand alone. One call files one item.',
      properties: {
        'app': {
          'type': 'string',
          'description': 'The app it is about, by the name in the listing, such as "workouts".',
        },
        'message': {
          'type': 'string',
          'description': 'What is wrong or wanted, in the user\'s words where they gave them.',
        },
        'picturePaths': {
          'type': 'array',
          'maxItems': 6,
          'items': _textProperty,
          'description': 'PNG files to attach. Never capture an app the user forbids capturing.',
        },
        'designFirst': {
          'type': 'boolean',
          'description': 'True only when the user wants to pick a design before anything is built.',
        },
        'urgent': {
          'type': 'boolean',
          'description': 'True only when the user calls it urgent: it takes a work slot at once, stopping other work when all are held, and ships on a release train of its own.',
        },
      },
      required: ['app', 'message'],
      run: _send,
    ),
    _tool(
      'get_feedback',
      'One piece of feedback with its screenshot and what was said about it '
          'since. Marks it and the follow-ups it shows as read.',
      isReadOnly: true,
      run: _get,
    ),
    _tool(
      'get_campaign',
      'For a campaign step: its objective, what the user said to it, what was '
          'found and came of it so far, and what they dismissed or filed from '
          'earlier campaigns on the same app.',
      isReadOnly: true,
      run: _getCampaign,
    ),
    _tool(
      'report_opportunities',
      'For a campaign investigation: record what was found, ranked best first. '
          'It replaces what this campaign held, keeping what the user decided '
          'about a title reported before. Then resolve the feedback.',
      properties: {
        'id': {..._idProperty, 'description': 'The campaign id.'},
        'learned': {
          'type': 'string',
          'description':
              'What a later round should know and no opportunity says: what '
              'was looked at, what was not checked, whether efforts are '
              'measured or estimated.',
        },
        'objectiveMet': _objectiveMetProperty,
        'opportunities': {
          'type': 'array',
          'maxItems': 30,
          'items': {
            'type': 'object',
            'properties': {
              'kind': {
                'type': 'string',
                'enum': [for (final kind in OpportunityKind.values) kind.name],
              },
              'title': {'type': 'string', 'description': 'A short plain line.'},
              'problem': {
                'type': 'string',
                'description':
                    'What is wrong, in a sentence or two; for notWorthDoing, '
                    'why it is left.',
              },
              'task': {
                'type': 'string',
                'description': 'The real task it makes easier.',
              },
              'effortNow': {
                'type': 'string',
                'description': 'Such as "9 actions".',
              },
              'effortAfter': {'type': 'string'},
              'benefit': {
                'type': 'string',
                'description':
                    'A range, saying whose time: attention, waiting or machine, '
                    'such as "attention 2-5 min a week".',
              },
              'cost': {
                'type': 'string',
                'enum': [
                  for (final level in OpportunityLevel.values) level.name,
                ],
              },
              'confidence': {
                'type': 'string',
                'enum': [
                  for (final level in OpportunityLevel.values) level.name,
                ],
              },
              'serves': {
                'type': 'string',
                'description':
                    'designQuestion: what it serves in What this app is for.',
              },
              'strains': {'type': 'string'},
              'approval': {
                'type': 'string',
                'enum': [
                  for (final approval in OpportunityApproval.values)
                    approval.name,
                ],
                'description':
                    'What the user must say before it ships: nothing (a '
                    'reversible change, the default), design (a consequential '
                    'design choice), or question (irreversible, security, '
                    'personal data, a migration or server change, or anything '
                    'visible outside their devices).',
              },
              'approvalReason': {
                'type': 'string',
                'description': 'Why that approval is needed.',
              },
              'evidence': {
                'type': 'array',
                'items': {'type': 'string'},
                'description':
                    'Journey runs, record figures, file and line, guide text.',
              },
              'runFolders': _runFoldersProperty,
            },
            'required': ['kind', 'title', 'problem'],
            'additionalProperties': false,
          },
        },
      },
      required: ['id', 'opportunities'],
      run: _reportOpportunities,
    ),
    _tool(
      'report_outcome',
      'For a campaign evaluation: whether the shipped change met its aim. Then '
          'resolve the feedback.',
      properties: {
        'id': {..._idProperty, 'description': 'The campaign id.'},
        'opportunityId': {'type': 'string'},
        'worked': {
          'type': 'boolean',
          'description':
              'False when it missed its aim, or made another task, a size or '
              "a screen's looks worse.",
        },
        'why': {'type': 'string'},
        'before': {
          'type': 'string',
          'description':
              'What was measured or judged before, such as "9 actions".',
        },
        'after': {'type': 'string'},
        'runFolders': _runFoldersProperty,
        'guide': {
          'type': 'string',
          'description':
              'What the section What this app is for says differently since the '
              'change, in a sentence. Leave it out when it is as it was.',
        },
        'objectiveMet': _objectiveMetProperty,
      },
      required: ['id', 'opportunityId', 'worked', 'why'],
      run: _reportOutcome,
    ),
    _tool(
      'hand_back_feedback',
      'Give back feedback you were handed while at work on something else, '
          'because it does not fit this session: it is a large job of its own, '
          'or has nothing to do with the code you are in. Another session then '
          'takes it. Call it before changing anything for it.',
      run: (arguments) async {
        await feedbackService.post('${_pathOf(arguments['id'])}/hand-back');
        return McpToolResult.text(
          'Handed back. Another session takes it; do nothing more for it.',
        );
      },
    ),
    _tool(
      'join_feedback',
      'Record that one item is now worked on as one with another, when its work '
          'moves into that session: handed over, or taken on. The item then '
          'reads as in progress under the other, takes no session, and is '
          'resolved before the other is. First move what its copy of the code '
          'holds into the copy of the other: nothing of it may be left that is '
          'not on main.',
      properties: {
        'id': _idProperty,
        'into': {
          'type': 'string',
          'description':
              'Id of the item whose session does the work from now on.',
        },
        'reason': {
          'type': 'string',
          'maxLength': 200,
          'description': 'Why, in a sentence the user reads.',
        },
      },
      required: ['id', 'into'],
      run: _join,
    ),
    _tool(
      'block_feedback',
      'Record that an item cannot be done until another one is resolved, when '
          'you find that out or the user says so. Call it once for each item it '
          'waits for: they add up. It reads as blocked, takes no session and '
          'holds no bay, and waits for a session again by itself once all of '
          'them are resolved or dropped. Its session is over: commit '
          'nothing of it, take its changes out of a copy that other items ship '
          'from, and do nothing more for it.',
      properties: {
        'id': _idProperty,
        'onId': {
          'type': 'string',
          'description': 'Id of the unresolved item it waits for.',
        },
        'reason': {
          'type': 'string',
          'maxLength': 200,
          'description': 'Why it has to wait, in a sentence the user reads.',
        },
      },
      required: ['id', 'onId', 'reason'],
      run: (arguments) async {
        await feedbackService.post('${_pathOf(arguments['id'])}/block', {
          'onId': arguments['onId'],
          'reason': arguments['reason'],
        });
        return McpToolResult.text(
          'Blocked on ${arguments['onId']}. Do nothing more for it; end your '
          'turn once you have no other item.',
        );
      },
    ),
    _tool(
      'unblock_feedback',
      'Take back a block on an item. With no onId all its blocks go, and it '
          'waits for a session again. Only when the user says to, or the block '
          'was recorded by mistake.',
      properties: {
        'id': _idProperty,
        'onId': {
          'type': 'string',
          'description': 'Id of the one item to stop waiting for.',
        },
      },
      required: ['id'],
      run: (arguments) async {
        final Object? onId = arguments['onId'];
        await feedbackService.post('${_pathOf(arguments['id'])}/unblock', {
          'onId': ?onId,
        });
        return McpToolResult.text(
          onId == null
              ? 'Unblocked. It waits for a session.'
              : 'It no longer waits for $onId.',
        );
      },
    ),
    _tool(
      'split_feedback',
      'Take an item out of the work it was joined to, when that will not deliver '
          'it: it gets a session of its own. Leave nothing of it in what you ship.',
      run: (arguments) async {
        await feedbackService.post('${_pathOf(arguments['id'])}/split', {});
        return McpToolResult.text(
          'Split off. It waits for a session of its own.',
        );
      },
    ),
    _tool(
      'start_feedback',
      'Mark feedback as in progress, before working on it. If it already says in '
          'progress, another session may be on it: ask the user before taking it '
          'over.',
      run: (arguments) async => McpToolResult.text(
        (await feedbackService.post('${_pathOf(arguments['id'])}/start'))
            .described,
      ),
    ),
    _tool(
      'report_plan',
      'Show the user your own plan for this feedback: they watch it in '
          'Workbench while they wait. Call it once you know what the job takes, '
          'with steps and summary, then each time you finish a step, with done '
          'alone unless the plan or summary changed. Send it in the same turn as '
          'your next tool call, not on its own. resolve_feedback ticks whatever '
          'is left, so make no call just to finish the plan. The summary names '
          'the feedback in their list, so keep it accurate as you learn more.',
      properties: {
        'id': _idProperty,
        'summary': {
          'type': 'string',
          'maxLength': 140,
          'description':
              'One eloquent, succinct sentence on what the feedback is about, in '
              'your words, such as "Waiting items should start within a minute '
              'or show an error." Not what you are doing now.',
        },
        'shortName': {
          'type': 'string',
          'maxLength': 24,
          'description':
              'The feedback in two or three words, such as "Rest timer", for '
              'where the summary has no room. Send it with the summary.',
        },
        'steps': {
          'type': 'array',
          'minItems': 1,
          'maxItems': 12,
          'items': {
            'anyOf': [
              {'type': 'string', 'maxLength': 120},
              {
                'type': 'object',
                'properties': {
                  'title': {'type': 'string', 'maxLength': 120},
                  'item': _idProperty,
                },
                'required': ['title', 'item'],
                'additionalProperties': false,
              },
            ],
          },
          'description':
              'The steps of this job in order, each a few plain words, such as '
              '"Time it against a local server". When items are worked as one, '
              'report one plan on the main one, and give each step that serves a '
              'particular item as { title, item: that id }. Left out, the ones '
              'sent before stay.',
        },
        'done': {
          'type': 'integer',
          'minimum': 0,
          'description': 'How many are finished, counted from the first. The next is what you are on.',
        },
      },
      required: ['id', 'done'],
      run: (arguments) async {
        await feedbackService.post('${_pathOf(arguments['id'])}/plan', {
          'summary': ?arguments['summary'],
          'shortName': ?arguments['shortName'],
          'steps': ?arguments['steps'],
          'done': arguments['done'],
        });
        return McpToolResult.text('The user sees this plan.');
      },
    ),
    _tool(
      'review_designs',
      'For DESIGN FIRST feedback: ask the user to pick one of $designCount '
          'designs, before any app code changes. Make them really different '
          'answers to the same need, not variations of one layout: different '
          'places, different interactions, different things put first. Each is '
          'one picture of the screen as it would look, in the app\'s own style '
          'and size, with made-up data.',
      properties: {
        'id': _idProperty,
        'need': {
          'type': 'string',
          'description':
              'The use case and why it matters, tied to what the app is for in '
              'the user\'s own words. Every design has to serve it.',
        },
        'designs': {
          'type': 'array',
          'minItems': designCount,
          'maxItems': designCount,
          'items': {
            'type': 'object',
            'properties': {
              'name': {
                'type': 'string',
                'description': 'Two to four words that set it apart.',
              },
              'idea': {
                'type': 'string',
                'description': 'In two short sentences: how it serves the need, and what it gives up.',
              },
              'imagePath': {
                'type': 'string',
                'description': 'PNG or JPEG file.',
              },
            },
            'required': ['name', 'idea', 'imagePath'],
            'additionalProperties': false,
          },
        },
      },
      required: ['id', 'need', 'designs'],
      run: _reviewDesigns,
    ),
    _tool(
      'review_build',
      'For DESIGN FIRST feedback whose design was picked: show the user what was '
          'built and checked, before it is committed or deployed. Call it again '
          'after changing what they asked to change.',
      properties: {
        'id': _idProperty,
        'summary': {
          'type': 'string',
          'description': 'What was built, and anything that differs from the picked design.',
        },
        'screenshots': {
          'type': 'array',
          'description':
              'The finished screens: each size and state worth judging. Leave '
              'empty only for an app the user forbids capturing, and then '
              'describe the screens in the summary.',
          'items': {
            'type': 'object',
            'properties': {
              'label': {
                'type': 'string',
                'description': 'Such as "iPhone" or "Mac, empty".',
              },
              'imagePath': {
                'type': 'string',
                'description': 'PNG or JPEG file.',
              },
            },
            'required': ['label', 'imagePath'],
            'additionalProperties': false,
          },
        },
      },
      required: ['id', 'summary', 'screenshots'],
      run: _reviewBuild,
    ),
    _tool(
      'ship_feedback',
      'Hand a finished change to the factory, once it is committed in your copy, '
          'and end your turn: the factory lands it, installs it and resolves the '
          'feedback with what you give here. Call it once for each item. Only '
          'feedback the factory cannot finish comes back, to a new session. Ask '
          'the user what you have to ask first.',
      properties: {
        'id': _idProperty,
        'apps': {
          'type': 'array',
          'items': _textProperty,
          'description': 'Project ids to install even if only a shared package changed under them: the app that sent the feedback.',
        },
        'resolution': {
          'type': 'string',
          'description': 'What was done about it, in a sentence. The user reads it in the app.',
        },
        'changeSummary': {
          'type': 'string',
          'maxLength': 90,
          'description': 'What changed, as one short plain sentence of at most 90 characters.',
        },
        'beforeScreenshotPath': {
          'type': 'string',
          'description': 'PNG file of what was wrong, when the fix shows on screen and the feedback\'s screenshot does not show it.',
        },
        'afterScreenshotPath': {
          'type': 'string',
          'description': 'PNG file of the same view once fixed.',
        },
        'preApprovalQuote': {
          'type': 'string',
          'description': 'For DESIGN FIRST feedback the user told you to ship without reviewing: their words, copied exactly.',
        },
      },
      required: ['id', 'apps', 'resolution', 'changeSummary'],
      run: _ship,
    ),
    _tool(
      'resolve_feedback',
      'Close feedback once it is dealt with, so later sessions no longer see it '
          'as open. Ask the user what you have to ask first: a question you ask '
          'afterwards reopens it, and you resolve it again once you have done '
          'what the answer says.',
      properties: {
        'id': _idProperty,
        'resolution': {
          'type': 'string',
          'description': 'What was done about it, in a sentence. The user reads it in the app.',
        },
        'changeSummary': {
          'type': 'string',
          'maxLength': 90,
          'description':
              'What changed, as one short plain sentence of at most 90 '
              'characters, such as "Moved the rest timer under the set list." '
              'The app shows it in place of the message in its list.',
        },
        'beforeScreenshotPath': {
          'type': 'string',
          'description':
              'PNG file of what was wrong, when the fix shows on screen. Leave '
              'out if the screenshot sent with the feedback already shows it. '
              'Never capture an app the user forbids capturing.',
        },
        'isDropped': {
          'type': 'boolean',
          'description': 'True only when the user said to drop it instead of having it done.',
        },
        'preApprovalQuote': {
          'type': 'string',
          'description':
              'For DESIGN FIRST feedback the user told you, in a follow-up, to '
              'ship without reviewing: their words saying so, copied exactly. It '
              'then resolves without review_designs or review_build.',
        },
        'afterScreenshotPath': {
          'type': 'string',
          'description': 'PNG file of the same view once fixed, such as one taken while checking it. Shown beside the before.',
        },
      },
      required: ['id', 'resolution', 'changeSummary'],
      run: _resolve,
    ),
  ];
}
