import 'dart:convert';
import 'dart:io';

import '../feedback_service/campaign.dart';
import '../feedback_service/feedback_service_client.dart';
import '../feedback_service/random_id.dart';
import '../feedback_service/session_contract.dart';
import '../feedback_service/uml_diagram.dart';
import '../feedback_service/win_design.dart';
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
    'build':
        'Build what the user\'s last answer asks for, check the finished screens '
        'against the drawing, commit, and call ship_feedback without asking: the '
        'pick approved it. Call review_build only if you cannot build something '
        'they picked, or would have to change how it works or looks in a way '
        'they would not expect from the drawing.',
    'review': 'It waits for the user to answer a question about what was built. Nothing to do.',
    'ship':
        'The user approved the build. Commit it, with any change they have asked '
        'for since, and call ship_feedback without asking again.',
  };
  static const _handedOver =
      'The user has it now, in Workbench. End your turn: when they answer, you '
      'are woken to go on, or a new session does if that takes long. Leave the '
      'code as it is.';
  static const _idProperty = {
    'type': 'string',
    'description': 'Id from list_feedback.',
  };
  static const _preApprovalQuoteDescription =
      'For DESIGN FIRST feedback where the user picked none of the designs as '
      'drawn: their words, copied exactly, from the answer that settles the '
      'design, or from a follow-up that says to ship without showing designs. '
      'Leave out once they picked one.';
  static const _screenshotsProperty = {
    'type': 'array',
    'items': {
      'type': 'object',
      'properties': {
        'label': {
          'type': 'string',
          'description': 'Such as "iPhone" or "Mac, empty".',
        },
        'imagePath': {'type': 'string', 'description': 'PNG or JPEG file.'},
      },
      'required': ['label', 'imagePath'],
      'additionalProperties': false,
    },
  };
  static const _winIdProperty = {
    'type': 'string',
    'description': 'The id of a win, as the list or the feedback names it.',
  };
  static const _diagramProperty = {
    'type': 'object',
    'description':
        'A UML diagram, drawn in the app. Of kind class: classes and '
        'relations. Of kind sequence: participants and messages, in order.',
    'properties': {
      'kind': {
        'type': 'string',
        'enum': ['class', 'sequence'],
      },
      'classes': {
        'type': 'array',
        'maxItems': UmlClassDiagram.maxClasses,
        'items': {
          'type': 'object',
          'properties': {
            'name': _textProperty,
            'stereotype': {
              'type': 'string',
              'description':
                  'What it is in the domain, such as aggregate, entity, value '
                  'object, service, screen or repository.',
            },
            'members': {
              'type': 'array',
              'items': _textProperty,
              'description':
                  'Only the members the point rests on, each one short line '
                  'such as "restAfter(set)".',
            },
          },
          'required': ['name'],
          'additionalProperties': false,
        },
      },
      'relations': {
        'type': 'array',
        'items': {
          'type': 'object',
          'properties': {
            'from': _textProperty,
            'to': _textProperty,
            'kind': {
              'type': 'string',
              'enum': [
                'composition',
                'association',
                'dependency',
                'inheritance',
              ],
            },
            'label': {'type': 'string', 'description': 'A word or two.'},
          },
          'required': ['from', 'to', 'kind'],
          'additionalProperties': false,
        },
      },
      'participants': {
        'type': 'array',
        'items': _textProperty,
        'maxItems': UmlSequenceDiagram.maxParticipants,
      },
      'messages': {
        'type': 'array',
        'items': {
          'type': 'object',
          'properties': {
            'from': _textProperty,
            'to': _textProperty,
            'label': _textProperty,
            'isReply': {'type': 'boolean'},
          },
          'required': ['from', 'to', 'label'],
          'additionalProperties': false,
        },
      },
    },
    'required': ['kind'],
    'additionalProperties': false,
  };
  static const _designSideProperty = {
    'type': 'object',
    'properties': {
      'summary': {'type': 'string', 'description': 'One to three sentences.'},
      'snippets': {
        'type': 'array',
        'minItems': 1,
        'maxItems': DesignSide.maxSnippets,
        'items': {
          'type': 'object',
          'properties': {
            'caption': {
              'type': 'string',
              'description':
                  'The file it is from, with its line, or what it shows.',
            },
            'code': {
              'type': 'string',
              'description':
                  'At most some 15 lines of at most 60 characters, cut to what '
                  'makes the point.',
            },
            'language': {
              'type': 'string',
              'description': 'The file ending, such as dart, sh or rb.',
            },
          },
          'required': ['caption', 'code', 'language'],
          'additionalProperties': false,
        },
      },
      'diagram': _diagramProperty,
    },
    'required': ['summary', 'snippets', 'diagram'],
    'additionalProperties': false,
  };
  static const _textProperty = {'type': 'string'};
  static const _blockProperties = {
    'onId': {
      'type': 'string',
      'description': 'Id of the unresolved item it waits for.',
    },
    'reason': {
      'type': 'string',
      'maxLength': 200,
      'description': 'Why it has to wait, in a sentence the user reads.',
    },
  };

  @override
  String get serverName => 'feedback';

  @override
  String get instructions =>
      'Feedback the user sent from inside their own apps while using them. Call '
      'list_feedback when asked about feedback, then get_feedback to see the '
      'screenshot before changing anything. Call send_feedback only when the '
      'user asks to file some. Items can wait for each other: file work that '
      'must happen in order as separate items, each blockedOn the one before, '
      'and use block_feedback for items already filed. To correct an item '
      'that has not started, use edit_feedback: never file a copy and drop the '
      'original, which loses its id, its place in line and its blocks. Once it '
      'has started, add to it with follow_up_feedback. Call start_feedback when you begin on an item: it '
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
      'blockedOn': ?arguments['blockedOn'],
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

  /// The list that the update [arguments] names goes on from.
  Future<McpToolResult> _getWins(Map<String, dynamic> arguments) async {
    final Map<String, dynamic> update = await feedbackService.get(
      _pathOf(arguments['id']),
    );
    final Object? repo = update['campaignRepo'];
    if (repo == null) {
      return McpToolResult.text(
        'That feedback updates no list of wins.',
        isError: true,
      );
    }
    final Map<String, dynamic> list = await feedbackService.get(
      '/campaigns/${update['campaignId']}/lists/$repo',
    );
    final List<Map<String, dynamic>> wins = (list['wins'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final List<Map<String, dynamic>> takenOff =
        (list['takenOff'] as List<dynamic>).cast<Map<String, dynamic>>();
    return McpToolResult.text(
      [
        'Repo: $repo',
        'What the user wants: ${list['words']}',
        if (wins.every((win) => win['filedItemId'] != null))
          'The list is empty.'
        else
          'On the list now, best first. Each is reported again with its id and '
              'a design that still holds, or left out:',
        for (final win in wins)
          if (win['filedItemId'] == null) _described(win),
        if (wins.any((win) => win['filedItemId'] != null))
          'Filed by the user, and not to be reported again:',
        for (final win in wins)
          if (win['filedItemId'] != null)
            '- ${win['title']} (${win['filedState']}, feedback '
                '${win['filedItemId']})',
        if (takenOff.isNotEmpty)
          'Taken off by the user, and not to be reported again, in other words '
              'either:',
        for (final win in takenOff)
          '- ${win['title']}${win['reason'] == null ? '' : ': ${win['reason']}'}',
      ].join('\n\n'),
    );
  }

  static String _described(Map<String, dynamic> win) => [
    '# ${win['title']}\n${win['why']}\nWin id: ${win['id']}',
    WinDesign.fromJson(win['design'] as Map<String, dynamic>).asText,
  ].join('\n\n');

  Future<McpToolResult> _reportWins(Map<String, dynamic> arguments) async {
    await feedbackService.post('${_pathOf(arguments['id'])}/wins', {
      'wins': arguments['wins'],
    });
    return McpToolResult.text('The list is updated.');
  }

  /// The design docs of the wins that the feedback [arguments] names was filed
  /// from.
  Future<McpToolResult> _getDesignDocs(Map<String, dynamic> arguments) async {
    final filed =
        (await feedbackService.get(_pathOf(arguments['id'])))['designDocs']
            as Map<String, dynamic>?;
    if (filed == null) {
      return McpToolResult.text(
        'That feedback was not filed from a list of wins.',
        isError: true,
      );
    }
    final Object? wanted = arguments['winId'];
    return McpToolResult.text(
      [
        for (final win in (filed['wins'] as List<dynamic>))
          if (wanted == null || (win as Map<String, dynamic>)['id'] == wanted)
            await _designDocOf(
              filed['campaignId'],
              win as Map<String, dynamic>,
            ),
      ].join('\n\n'),
    );
  }

  /// A win that was only named, not filed, may have left its list since.
  Future<String> _designDocOf(
    Object? campaignId,
    Map<String, dynamic> win,
  ) async {
    try {
      return _described(
        await feedbackService.get('/campaigns/$campaignId/wins/${win['id']}'),
      );
    } on FeedbackServiceFailure catch (failure) {
      if (failure.statusCode != 404) rethrow;
      return '# ${win['title']}\nNo longer on the list: its design is gone.';
    }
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
      'DESIGN FIRST. The user picks a design before it is built, which approves '
      'shipping a build that matches it.\nNow: ${_nowDo[feedback['designFirstStep']]}',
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
                  'design, build and ship it, quoting the words that settle it '
                  'as preApprovalQuote. If it does not, or asks for other '
                  'ideas, call review_designs again. The designs were:\n'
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
        'question': arguments['question'],
        'context': arguments['summary'],
        'options': [
          {
            'label': shipItAnswer,
            'description': 'Ship it as described. To have something else done, write it below.',
          },
        ],
        'pictures': await _labeledPictures(arguments['screenshots']),
      });

  Future<List<Map<String, Object?>>> _labeledPictures(
    Object? screenshots,
  ) async => [
    for (final screenshot
        in (screenshots as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>())
      {
        'label': screenshot['label'],
        'data': await _base64Of(screenshot['imagePath']),
      },
  ];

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
      if (arguments['screenshots'] != null)
        'screenshots': await _labeledPictures(arguments['screenshots']),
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
          'to stand alone. One call files one item. File work that must happen '
          'in order as separate items, first to last, each with blockedOn '
          'naming the one before.',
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
        'blockedOn': {
          'type': 'array',
          'minItems': 1,
          'items': {
            'type': 'object',
            'properties': _blockProperties,
            'required': ['onId', 'reason'],
            'additionalProperties': false,
          },
          'description':
              'The unresolved items this one cannot be done before, such as the '
              'step before it. No session takes it until all of them are '
              'resolved or dropped; then one does by itself. If any is unknown '
              'or already resolved, nothing is filed.',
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
      'get_wins',
      "For feedback that updates a campaign's list: what the user wants of the "
          'list, the wins on it with their design docs, and those the user '
          'filed or took off it.',
      isReadOnly: true,
      run: _getWins,
    ),
    _tool(
      'report_wins',
      "For feedback that updates a campaign's list: the list as it should now "
          'be, best first. It replaces what was there. Only what you recommend '
          'doing belongs on it. Then resolve the feedback.',
      properties: {
        'id': _idProperty,
        'wins': {
          'type': 'array',
          'maxItems': Campaign.maxWins,
          'items': {
            'type': 'object',
            'properties': {
              'id': {
                ..._winIdProperty,
                'description': 'Of a win that stays on the list, its win id.',
              },
              'title': {
                'type': 'string',
                'description':
                    'What would change, in a few plain words, such as "Let a '
                    'Set decide if it is a record".',
              },
              'why': {
                'type': 'string',
                'description':
                    'What is wrong now, in one short line, such as "5 screens '
                    'compare weights themselves".',
              },
              'design': {
                'type': 'object',
                'description': 'Its full design doc.',
                'properties': {
                  'benefit': {
                    'type': 'string',
                    'description': 'What gets better, for whom and how often.',
                  },
                  'intention': {
                    'type': 'string',
                    'description':
                        'What the change sets out to do, and what it leaves '
                        'alone.',
                  },
                  'domain': {
                    'type': 'string',
                    'description':
                        'The domain-driven design in it: which concept of the '
                        "app's own language it names, which object then owns "
                        'the rule, and what callers need no longer know.',
                  },
                  'today': _designSideProperty,
                  'proposed': _designSideProperty,
                  'cost': {
                    'type': 'string',
                    'description':
                        'What it touches, how large it is, and what could go '
                        'wrong.',
                  },
                },
                'required': [
                  'benefit',
                  'intention',
                  'domain',
                  'today',
                  'proposed',
                  'cost',
                ],
                'additionalProperties': false,
              },
            },
            'required': ['title', 'why', 'design'],
            'additionalProperties': false,
          },
        },
      },
      required: ['id', 'wins'],
      run: _reportWins,
    ),
    _tool(
      'get_design_docs',
      "For feedback the user filed from a campaign's list: the design docs of "
          'the wins it names, or of one of them.',
      properties: {'id': _idProperty, 'winId': _winIdProperty},
      isReadOnly: true,
      run: _getDesignDocs,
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
      'Record that an item already filed cannot be done until another one is '
          'resolved, when you find that out or the user says so. To file a new '
          'one that waits, use blockedOn of send_feedback. Call it once for each item it '
          'waits for: they add up. It reads as blocked, takes no session and '
          'holds no bay, and waits for a session again by itself once all of '
          'them are resolved or dropped. If you are its session, that is over: '
          'commit nothing of it, take its changes out of a copy that other '
          'items ship from, and do nothing more for it.',
      properties: {'id': _idProperty, ..._blockProperties},
      required: ['id', 'onId', 'reason'],
      run: (arguments) async {
        await feedbackService.post('${_pathOf(arguments['id'])}/block', {
          'onId': arguments['onId'],
          'reason': arguments['reason'],
        });
        return McpToolResult.text(
          'Blocked on ${arguments['onId']}. It waits for a session by itself '
          'once all it is blocked on is resolved. If you were its session, do '
          'nothing more for it, and end your turn once you have no other item.',
        );
      },
    ),
    _tool(
      'edit_feedback',
      'Replace the message of an item that has not started: one that waits for '
          'a session or is blocked. It keeps its id, place in line, pictures, '
          'settings and blocks, and the user can still read every earlier '
          'version. Works on items the user wrote as well as on those agents '
          'filed. Edit one the user wrote only when they ask for it, and keep '
          'their words: change no more than they asked. Refused once a session '
          'may have read it; use follow_up_feedback then.',
      properties: {
        'id': _idProperty,
        'message': {
          'type': 'string',
          'description':
              'The whole new message, not only what changes: it replaces the '
              'old one. Read that with get_feedback first.',
        },
      },
      required: ['id', 'message'],
      run: (arguments) async => McpToolResult.text(
        (await feedbackService.put('${_pathOf(arguments['id'])}/message', {
          'message': arguments['message'],
          'editedBy': 'agent',
        })).described,
      ),
    ),
    _tool(
      'follow_up_feedback',
      'Add a follow-up to an item that has started, when the user asks you to '
          'correct it or add to it, and only then. The session on it reads it at '
          'its next step. It reopens a resolved item and can restart a stopped '
          'one, and a session then works on it. It is shown as written by an '
          'agent, never as the user\'s own words, and it neither approves '
          'anything nor answers a question or review. For an item that has not '
          'started, use edit_feedback.',
      properties: {
        'id': _idProperty,
        'text': {
          'type': 'string',
          'description':
              'What to correct or add, complete in itself: the session sees '
              'nothing of this conversation.',
        },
      },
      required: ['id', 'text'],
      run: (arguments) async {
        final String servedPath = _pathOf(arguments['id']);
        await feedbackService.put('$servedPath/follow-ups/${randomId()}', {
          'text': arguments['text'],
          'sentAt': DateTime.now().toUtc().toIso8601String(),
          'from': 'agent',
        });
        return McpToolResult.text(
          'Added, marked as from an agent.\n\n'
          '${(await feedbackService.get(servedPath)).described}',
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
      'For DESIGN FIRST feedback whose design was picked, and only when the build '
          'departs from it: you cannot build something the user picked, or would '
          'have to change how it works or looks in a way they would not expect '
          'from the drawing. Otherwise ship without asking: small choices the '
          'drawing left open, and a control that moves to fit another change that '
          'landed first, go in the resolution. What they answer approves what it '
          'asks for, so do that and ship.',
      properties: {
        'id': _idProperty,
        'summary': {
          'type': 'string',
          'description': 'What was built, and why it cannot be as drawn.',
        },
        'question': {
          'type': 'string',
          'description':
              'Just the departure, as a question "$shipItAnswer" answers with '
              'yes, such as "The chart has no room for labels on the iPhone. Ship '
              'it with the labels in a list below?" Never whether the whole build '
              'is ready.',
        },
        'screenshots': {
          ..._screenshotsProperty,
          'description':
              'The finished screens the question is about. Leave empty only for '
              'an app the user forbids capturing, and then describe the screens '
              'in the summary.',
        },
      },
      required: ['id', 'summary', 'question', 'screenshots'],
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
          'description':
              'What was done about it, in a sentence. The user reads it in the '
              'app. For DESIGN FIRST feedback, also list what differs from the '
              'drawing.',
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
          'description': _preApprovalQuoteDescription,
        },
        'screenshots': {
          ..._screenshotsProperty,
          'maxItems': maxShippedScreens,
          'description':
              'For DESIGN FIRST feedback: the finished screens, each size and '
              'state the drawing is to be compared with. Leave out for an app the '
              'user forbids capturing, and describe the screens in the '
              'resolution.',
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
          'description': _preApprovalQuoteDescription,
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
