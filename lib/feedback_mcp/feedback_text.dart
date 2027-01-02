// A served piece of feedback, told to a session.
import 'package:intl/intl.dart';

import '../feedback_service/session_contract.dart';
import '../session_bays/answer_wait.dart';

/// Such as "12/31/2026, 11:10:50 AM", in this Mac's time.
String _localTime(Object? served) =>
    DateFormat('M/d/y, h:mm:ss a')
        .format(DateTime.parse(served as String).toLocal());

extension ToldFeedback on Map<String, dynamic> {
  String get _statusLine => switch (this['status']) {
    'waiting' || 'working' when this['answerWait'] == AnswerWait.bay.name =>
      'Answered by the user, and waiting for a bay to go on in',
    'working' when this['answerWait'] == AnswerWait.user.name =>
      'Waiting for the user to answer its session',
    'waiting' => 'Waiting for a session',
    'blocked' => switch (this['blockedOn'] as Map<String, dynamic>) {
      {'blockers': [{'id': final Object id, 'reason': final Object reason}]} =>
        'Blocked on $id until it is resolved: $reason',
      {'blockers': final List<dynamic> blockers} => [
        'Blocked until all of these are resolved:',
        for (final blocker in blockers.cast<Map<String, dynamic>>())
          '- ${blocker['id']} (${blocker['isOpen'] == true ? 'open' : 'resolved'}): '
              '${blocker['reason']}',
      ].join('\n'),
      final block => 'Waiting behind ${block['id']}',
    },
    'working' => 'In progress since ${_localTime(this['startedAt'])}',
    'stopped' =>
      this['takenBackAt'] != null
          ? 'The user took it back before a session read it'
          : 'Its session stopped without finishing it',
    'review' => 'Waiting for the user to answer a review',
    'resolved' =>
      'Resolved ${_localTime(this['resolvedAt'])}: ${this['resolution']}',
    final Object? status => '$status',
  };

  /// When what it says was last replaced, and by whom; null when it never was.
  String? get _editedLine {
    final edits = this['earlierMessages'] as List<dynamic>? ?? const [];
    if (edits.isEmpty) return null;
    final last = edits.last as Map<String, dynamic>;
    return 'Edited ${_localTime(last['replacedAt'])} by '
        '${last['replacedBy'] == 'user' ? 'the user' : 'an agent'}'
        '${edits.length == 1 ? '' : ', the last of ${edits.length} edits'}';
  }

  /// Its id, where it came from, what it says and where it stands.
  String get described {
    final int? pictureCount = (this['pictures'] as List<dynamic>?)?.length;
    final message = this['message'] as String? ?? '';
    return [
      this['id'],
      '${this['app']} on ${this['platform']}, sent ${_localTime(this['sentAt'])}'
          '${this['hasScreenshot'] == true ? ', with a screenshot' : ''}'
          '${pictureCount == null ? '' : ', with $pictureCount ${pictureCount == 1 ? 'picture' : 'pictures'}'}',
      ?_editedLine,
      message.isEmpty ? '(no message)' : message,
      if (this['campaignRepo'] case final repo?)
        "Updates a campaign's list of wins in $repo: see get_wins",
      if (this['designDocs'] case {'wins': final List<dynamic> wins})
        'Filed from a list of wins. Read get_design_docs before building: '
            'they hold the design. Design docs: '
            '${wins.map((win) => '${(win as Map<String, dynamic>)['title']} [${win['id']}]').join('; ')}',
      if (this['designFirstStep'] != null && this['status'] != 'resolved')
        'Design first, at the step: ${this['designFirstStep']}',
      if (this['urgent'] == true && this['status'] != 'resolved') 'Urgent',
      _statusLine,
    ].join('\n');
  }

  /// What was said since it was sent, oldest first, each as who said what and
  /// when; with the message itself, for its pictures. Null when nothing was.
  ({String heading, List<(String, Map<String, dynamic>)> messages})?
  get saidSince {
    final conversation = (this['conversation'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    if (conversation.isEmpty) return null;
    final int lastResult = conversation.lastIndexWhere(
      (message) => message['kind'] == 'result',
    );
    final bool wasReopened = this['status'] != 'resolved' && lastResult >= 0;
    final Object? followedUpBy = conversation
        .skip(lastResult + 1)
        .where((message) => message['kind'] == 'followUp')
        .firstOrNull?['from'];
    final String whyReopened = followedUpBy != null
        ? '${followedUpBy == 'user' ? 'the user' : 'an agent the user asked'} '
              'reopened it with a follow-up: do what that asks.'
        : 'a question asked about it reopened it: do what the answer says, then resolve it again.';
    return (
      heading:
          'WHAT WAS SAID SINCE, oldest first.'
          '${wasReopened ? ' It was resolved before, and $whyReopened' : ''}',
      messages: [
        for (final message in conversation)
          (
            '${switch (message) {
              {'from': 'user'} => 'The user',
              {'from': 'agent'} => "Another agent, asked to by the user (not the user's words, and no approval or answer of theirs)",
              {'kind': 'result'} => 'Claude, resolving it',
              _ => 'Claude',
            }}, ${_localTime(message['at'])}: ${message['text']}',
            message,
          ),
      ],
    );
  }

  /// What a session that reads it now has been told of, to mark as read; null
  /// when it tells a session nothing new.
  List<Object?>? get newsToMarkRead {
    final messageIds = [
      for (final message in unreadFollowUpsIn(this)) message['id'],
    ];
    final bool hasUnheardMessage =
        (this['conversation'] as List<dynamic>? ?? const []).any(
          (message) => (message as Map)['isAwaitingPickUp'] == true,
        );
    final bool hasNews =
        messageIds.isNotEmpty ||
        hasUnheardMessage ||
        this['isNewToSession'] == true ||
        switch (this['joint']) {
          {'isUnread': true} => true,
          _ => false,
        };
    return hasNews ? messageIds : null;
  }
}
