import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../feedback_service/campaign.dart';
import '../release_train/feedback_copies.dart';
import 'served_feedback.dart';

/// What a session for a piece of feedback is started with.
extension SessionSetup on ServedFeedback {
  static const _reviewTools = [
    'mcp__feedback__review_designs',
    'mcp__feedback__review_build',
  ];

  /// How to handle feedback, then how to take it through its reviews when it is
  /// design-first. The app's name and the messages stay out, so the session
  /// reads them as feedback and not as instructions.
  String sessionInstructions({
    required String promptPath,
    String? designFirstPromptPath,
    Map<CampaignStep, String> campaignPromptPaths = const {},
    String? copyFolder,
  }) => [
    for (final prompt in [
      promptPath,
      if (isDesignFirst) designFirstPromptPath!,
      if (campaignStep case final step?) campaignPromptPaths[step]!,
    ])
      File(prompt).readAsStringSync().trim(),
    if (copyFolder != null) 'Your copy of the code: $copyFolder',
    if (copyFolder != null &&
        FileSystemEntity.typeSync(
              path.join(copyFolder, FeedbackCopies.earlierCopy),
            ) !=
            FileSystemEntityType.notFound)
      'An earlier session had this item together with others. What it left unfinished is in ${path.join(copyFolder, FeedbackCopies.earlierCopy)}. '
          'Take over from there only what belongs to this item, and change nothing in that folder.',
    'Feedback id: $id',
    if (campaignId != null) 'Campaign id: $campaignId',
  ].join('\n\n');

  /// Settings for this item's session alone: it reports its progress and what is
  /// said in it, and Remote Control lists it in the Claude app, where it can be
  /// followed and answered. [ownerSettings] adds to these; it cannot replace
  /// `hooks` or Remote Control. It goes without [leftOutMcpServers], and without
  /// the tools for design and build reviews unless the feedback is
  /// design-first.
  String sessionSettings(
    String hookPath, {
    Map<String, dynamic> ownerSettings = const {},
    List<String> leftOutMcpServers = const [],
  }) {
    List<Object> report({bool wakes = false}) => [
      {
        'hooks': [
          {
            'type': 'command',
            'command': '"$hookPath" $id',
            'async': true,
            // Lets it wake the session that stopped, when there is something
            // new for it.
            if (wakes) 'asyncRewake': true,
          },
        ],
      },
    ];
    // A bare test run takes no test slot, so it is refused.
    final String testRunnerHook = path.normalize(
      path.join(
        path.dirname(hookPath),
        '../../agent_work/require-test-runner-hook.sh',
      ),
    );
    final permissions =
        ownerSettings['permissions'] as Map<String, dynamic>? ?? const {};
    return jsonEncode({
      ...ownerSettings,
      'remoteControlAtStartup': true,
      'permissions': {
        ...permissions,
        'deny': [
          ...?permissions['deny'] as List<dynamic>?,
          if (!isDesignFirst) ..._reviewTools,
        ],
      },
      'disabledMcpjsonServers': [
        ...?ownerSettings['disabledMcpjsonServers'] as List<dynamic>?,
        ...leftOutMcpServers,
      ],
      'hooks': {
        'PreToolUse': [
          ...report(),
          {
            'matcher': 'Bash',
            'hooks': [
              {'type': 'command', 'command': '"$testRunnerHook"'},
            ],
          },
        ],
        'UserPromptSubmit': report(),
        'PostToolUse': report(),
        'PostToolUseFailure': report(),
        'Stop': report(wakes: true),
      },
    });
  }
}

/// The project's MCP servers the user has not approved yet. Claude Code asks
/// about each before a session begins, and nobody is there to answer a
/// background one.
List<String> unapprovedMcpServers(String projectDir, {required String home}) {
  Map<String, dynamic> read(String file) => File(file).existsSync()
      ? jsonDecode(File(file).readAsStringSync()) as Map<String, dynamic>
      : const {};
  final servers =
      read(path.join(projectDir, '.mcp.json'))['mcpServers']
          as Map<String, dynamic>? ??
      const {};
  final List<Map<String, dynamic>> settings = [
    read(path.join(home, '.claude/settings.json')),
    read(path.join(projectDir, '.claude/settings.json')),
    read(path.join(projectDir, '.claude/settings.local.json')),
  ];
  if (settings.any((each) => each['enableAllProjectMcpServers'] == true)) {
    return const [];
  }
  final Set<Object?> approved = {
    for (final each in settings)
      ...?each['enabledMcpjsonServers'] as List<dynamic>?,
  };
  return [
    for (final name in servers.keys)
      if (!approved.contains(name)) name,
  ];
}
