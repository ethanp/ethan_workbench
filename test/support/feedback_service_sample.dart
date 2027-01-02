import 'dart:convert';
import 'dart:io';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/feedback/session_progress.dart';
import 'package:workbench/version_skew/workbench_version.dart';

import 'campaign_sample.dart';
import 'win_design_sample.dart';

http.Response _listCampaigns(List<Map<String, Object?>> campaigns) =>
    http.Response.bytes(
      utf8.encode(
        jsonEncode({'campaigns': campaigns, 'repos': sampleCampaignRepos}),
      ),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

/// A win is answered with a design; every change leaves all as it was.
http.Response _answerAboutCampaign(
  http.Request request,
  List<Map<String, Object?>> campaigns,
  void Function(http.Request change)? onChanged,
) {
  if (request.method != 'GET') {
    onChanged?.call(request);
    return _listCampaigns(campaigns);
  }
  final [_, campaignId, _, winId] = request.url.pathSegments;
  final Map<String, Object?> win =
      (campaigns.singleWhere((each) => each['id'] == campaignId)['lists']!
              as List<Map<String, Object?>>)
          .expand((list) => list['wins']! as List<Map<String, Object?>>)
          .singleWhere((each) => each['id'] == winId);
  return http.Response.bytes(
    utf8.encode(jsonEncode({...win, 'design': winDesignSample()})),
    200,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}

/// The nucbox's feedback service answering with [received], in its own JSON.
FeedbackService sampleFeedbackService({
  List<ReceivedFeedback> received = const [],
  bool Function()? isReachable,

  /// Whether it answers as a newer version would, in a way that an older
  /// Workbench cannot read.
  bool Function()? isNewerThanApp,

  /// What `GET /questions` lists, in the service's JSON.
  List<Map<String, Object?>> questions = const [],

  /// What `GET /feedback/<id>/work` lists, by feedback id.
  Map<String, List<PastSession>> workRecords = const {},

  /// What `GET /feedback/<id>/changes` answers, in the service's JSON. Listed
  /// feedback with counts has them.
  Map<String, Object?>? changes,
  void Function(http.Request answer)? onAnswerPosted,

  /// What is dismissed, changed by what is sent. Pass a growable list to keep
  /// it.
  List<Map<String, dynamic>>? dismissals,

  /// What `GET /campaigns` lists, in the service's JSON.
  List<Map<String, Object?>> campaigns = const [],
  void Function(http.Request change)? onCampaignChanged,

  /// The Mac's last Dashboard, kept for when it is away.
  Map<String, Object?>? dashboardSnapshot,

  /// When the Dashboard was last looked at.
  DateTime? dashboardMark,
  void Function(http.Request followUp)? onFollowUpSent,
  void Function(http.Request sent)? onFeedbackSent,
  void Function(http.Request cancel)? onFollowUpUnsent,
  void Function(http.Request stop)? onStopPosted,
  void Function(http.Request split)? onSplitPosted,
  void Function(http.Request block)? onBlockPosted,
  void Function(http.Request interrupt)? onInterruptPosted,

  /// What a picture kept with a review or message is, by its file name.
  List<int> Function(String file)? keptPicture,
}) => FeedbackService(
  app: 'workbench',
  password: 'password',
  resolveBaseUrl: () async =>
      isReachable?.call() ?? true ? 'http://nucbox.test:3005' : null,
  httpClient: MockClient(
    (request) async => request.url.path == '/campaigns'
        ? _listCampaigns(campaigns)
        : request.url.path.startsWith('/campaigns/')
        ? _answerAboutCampaign(request, campaigns, onCampaignChanged)
        : request.url.path == '/dashboard-look'
        ? http.Response(jsonEncode({'mark': _utcOrNull(dashboardMark)}), 200)
        : request.url.path == '/dashboard-snapshot' && dashboardSnapshot != null
        ? http.Response.bytes(
            utf8.encode(jsonEncode({'report': dashboardSnapshot})),
            200,
          )
        : request.url.path == '/dashboard-dismissals'
        ? _keepDismissals(request, dismissals ?? [])
        : request.url.path == '/phone-alerts'
        ? http.Response('{"muted": []}', 200)
        : request.method == 'PUT' &&
              request.url.pathSegments.length == 2 &&
              request.url.pathSegments.first == 'feedback' &&
              onFeedbackSent != null
        ? _takeSent(request, onFeedbackSent)
        : request.url.path.startsWith('/questions')
        ? _answerAboutQuestions(request, questions, onAnswerPosted)
        : request.url.path.endsWith('/changes') && changes != null
        ? http.Response.bytes(utf8.encode(jsonEncode(changes)), 200)
        : request.url.path.endsWith('/work')
        ? _listWork(workRecords[request.url.pathSegments[1]] ?? const [])
        : request.url.path.contains('/follow-ups/')
        ? _takeFollowUp(
            request,
            request.method == 'DELETE' ? onFollowUpUnsent : onFollowUpSent,
          )
        : request.url.path.endsWith('/stop')
        ? _takeStop(request, onStopPosted)
        : request.url.path.endsWith('block')
        ? _takeStop(request, onBlockPosted)
        : request.url.path.endsWith('/split')
        ? _takeStop(request, onSplitPosted)
        : request.url.path.endsWith('/interrupt')
        ? _takeInterrupt(request, onInterruptPosted)
        : request.url.path.contains('/pictures/') && keptPicture != null
        ? http.Response.bytes(keptPicture(request.url.pathSegments.last), 200)
        : request.url.path.endsWith('screenshot') ||
              request.url.path.contains('/pictures/')
        ? http.Response.bytes(
            File('test/support/pictures/phone.png').readAsBytesSync(),
            200,
          )
        : http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'feedback': [
                  for (final feedback in received)
                    {
                      'id': feedback.id,
                      'app': feedback.app,
                      'message': feedback.message,
                      'sentAt': feedback.sentAt.toUtc().toIso8601String(),
                      'platform': feedback.platform,
                      'pastSessionCount': ?workRecords[feedback.id]?.length,
                      'status': isNewerThanApp?.call() ?? false
                          ? null
                          : feedback.status == FeedbackStatus.shipping
                          ? FeedbackStatus.working.name
                          : feedback.status.name,
                      if (feedback.status == FeedbackStatus.shipping)
                        'isShipping': true,
                      'hasScreenshot': feedback.hasScreenshot,
                      if (feedback.changeCounts case final counts?)
                        'changes': {
                          'commitCount': counts.commitCount,
                          'repoCount': counts.repoCount,
                          'added': counts.added,
                          'removed': counts.removed,
                        },
                      'designFirstStep': ?feedback.designFirstStep?.name,
                      'canStop': feedback.canStop,
                      'urgent': feedback.isUrgent,
                      'bumpedFor': ?feedback.stoppedForFeedbackId,
                      'canInterrupt': feedback.canInterrupt,
                      'interruptRequestedAt': ?_utcOrNull(
                        feedback.interruptRequestedAt,
                      ),
                      'stopRequestedAt': ?feedback.stopRequestedAt
                          ?.toUtc()
                          .toIso8601String(),
                      'stoppedByUserAt': ?feedback.stoppedByUserAt
                          ?.toUtc()
                          .toIso8601String(),
                      'takenBackAt': ?feedback.takenBackAt
                          ?.toUtc()
                          .toIso8601String(),
                      'shippedScreens': [
                        for (final screen in feedback.shippedScreens)
                          {'label': screen.label, 'file': screen.file},
                      ],
                      'reviews': [
                        for (final review in feedback.reviews)
                          {
                            'id': review.id,
                            'kind': review.kind.name,
                            'askedAt': review.askedAt.toUtc().toIso8601String(),
                            'context': review.prose,
                            'options': [
                              for (final design in review.designs)
                                {
                                  'label': design.name,
                                  'description': design.idea,
                                },
                            ],
                            'pictures': [
                              for (final picture in review.pictures)
                                {
                                  'label': picture.label,
                                  'file': picture.file,
                                  'option': ?picture.design,
                                },
                            ],
                            'answer': ?review.answer,
                            'answeredAt': ?review.answeredAt
                                ?.toUtc()
                                .toIso8601String(),
                          },
                      ],
                      if (feedback.block case final block?)
                        'blockedOn': {
                          'id': block.blockerId,
                          'isAwaitingReview': block.isAwaitingReview,
                          'aheadCount': block.aheadCount,
                          if (block.recorded.isNotEmpty)
                            'blockers': [
                              for (final blocker in block.recorded)
                                {
                                  'id': blocker.feedbackId,
                                  'reason': blocker.reason,
                                  'isOpen': blocker.isOpen,
                                },
                            ],
                        },
                      'queuePosition': ?feedback.queuePosition,
                      'campaignRepo': ?feedback.campaignRepo,
                      'updateTurn': ?feedback.updateTurn?.toJson(),
                      if (feedback.baySession case final baySession?) ...{
                        'holdsBay': true,
                        'claudeSession': baySession,
                        'bayHeldSince': ?feedback.bayHeldSince
                            ?.toUtc()
                            .toIso8601String(),
                      },
                      'answerWait': ?feedback.answerWait?.name,
                      'shippedAt': ?feedback.shippedAt
                          ?.toUtc()
                          .toIso8601String(),
                      if (feedback.shippedAt != null)
                        'shipment': {
                          if (feedback.landed case final landed?)
                            'landed': {
                              'jobIds': landed.jobIds,
                              'notQueued': [
                                for (final deploy in landed.notQueued)
                                  deploy.toJson(),
                              ],
                              'afterAnyWorkout': landed.afterAnyWorkout,
                            },
                        },
                      if (feedback.sentBack case final sentBack?)
                        'sentBack': {
                          'cause': sentBack.cause,
                          'reason': sentBack.reason,
                        },
                      if (feedback.stuckShipment case final stuck?)
                        'stuckShipment': {
                          'since': stuck.since.toUtc().toIso8601String(),
                          'reason': stuck.reason,
                        },
                      if (feedback.sharedSession case final shared?)
                        'sharedSession': {
                          'id': shared.feedbackId,
                          'isUnread': shared.isUnread,
                          'reason': ?shared.reason,
                        },
                      'hasMarkedScreenshot': feedback.hasMarkedScreenshot,
                      if (feedback.marks.isNotEmpty)
                        'screenshotMarkup': {
                          'marks': [
                            for (final mark in feedback.marks)
                              {
                                'kind': 'point',
                                'x': mark.lineStart.x,
                                'y': mark.lineStart.y,
                                'note': mark.note,
                              },
                          ],
                        },
                      'startedAt': ?feedback.startedAt
                          ?.toUtc()
                          .toIso8601String(),
                      'resolvedAt': ?feedback.resolvedAt
                          ?.toUtc()
                          .toIso8601String(),
                      'summary': ?feedback.summary,
                      'claudeAppSession': ?feedback.claudeAppSession?.toJson(),
                      'workedInSession': ?feedback.workedInSession,
                      if (feedback.joint case final joint?)
                        'joint': {
                          'withId': joint.withId,
                          'at': joint.at.toIso8601String(),
                          'reason': ?joint.reason,
                        },
                      'resolution': ?feedback.resolution,
                      'changeSummary': ?feedback.changeSummary,
                      'pictures': [
                        for (final picture in feedback.pictures)
                          {'label': picture.label, 'file': picture.file},
                      ],
                      'conversation': [
                        for (final message in feedback.conversation)
                          {
                            'id': message.id,
                            'from': message.author.name,
                            'text': message.text,
                            'at': message.at.toUtc().toIso8601String(),
                            if (message.isUnread) 'kind': 'followUp',
                            'pickedUpAt': ?_utcOrNull(message.pickedUpAt),
                            'isAwaitingPickUp': message.isAwaitingPickUp,
                            'pictures': [
                              for (final picture in message.pictures)
                                {'label': picture.label, 'file': picture.file},
                            ],
                          },
                      ],
                      'hasBeforeScreenshot': feedback.hasBeforeScreenshot,
                      'hasAfterScreenshot': feedback.hasAfterScreenshot,
                      if (feedback.progress case final progress?)
                        'progress': _progressJson(progress),
                    },
                ],
              }),
            ),
            200,
            headers: {
              if (isNewerThanApp?.call() ?? false)
                WorkbenchVersion.headerName: '1798800000',
            },
          ),
  ),
);

String _utc(DateTime moment) => moment.toUtc().toIso8601String();

String? _utcOrNull(DateTime? moment) => moment?.toUtc().toIso8601String();

http.Response _keepDismissals(
  http.Request request,
  List<Map<String, dynamic>> dismissals,
) {
  if (request.method == 'PUT') {
    final change = jsonDecode(request.body) as Map<String, dynamic>;
    final Object? alert = change['dismiss'];
    final Object? cause = alert is Map ? alert['cause'] : change['restore'];
    dismissals.removeWhere(
      (dismissal) => (dismissal['alert'] as Map)['cause'] == cause,
    );
    if (alert != null) {
      dismissals.add({'alert': alert, 'dismissedAt': '2026-03-01T00:00:00Z'});
    }
  }
  return http.Response(jsonEncode({'dismissals': dismissals}), 200);
}

http.Response _takeStop(
  http.Request request,
  void Function(http.Request stop)? onStopPosted,
) {
  onStopPosted?.call(request);
  return http.Response('{}', 200);
}

http.Response _takeInterrupt(
  http.Request request,
  void Function(http.Request interrupt)? onInterruptPosted,
) {
  onInterruptPosted?.call(request);
  return http.Response('{}', 200);
}

http.Response _takeFollowUp(
  http.Request request,
  void Function(http.Request followUp)? onFollowUpSent,
) {
  onFollowUpSent?.call(request);
  return http.Response('{}', 200);
}

http.Response _answerAboutQuestions(
  http.Request request,
  List<Map<String, Object?>> questions,
  void Function(http.Request answer)? onAnswerPosted,
) {
  if (request.method == 'POST') onAnswerPosted?.call(request);
  if (request.url.path.contains('/pictures/')) {
    return http.Response.bytes(
      File('test/support/pictures/phone.png').readAsBytesSync(),
      200,
    );
  }
  return http.Response.bytes(
    utf8.encode(jsonEncode({'questions': questions})),
    200,
  );
}

http.Response _listWork(List<PastSession> sessions) => http.Response.bytes(
  utf8.encode(
    jsonEncode({
      'sessions': [
        for (final session in sessions)
          {
            'startedAt': _utc(session.startedAt),
            'progress': _progressJson(session.progress),
          },
      ],
    }),
  ),
  200,
);

Map<String, Object?> _progressJson(FeedbackProgress progress) => {
  'step': progress.step,
  'updatedAt': _utc(progress.updatedAt),
  'stepStartedAt': ?_utcOrNull(progress.stepStartedAt),
  'stoppedAt': ?_utcOrNull(progress.stoppedAt),
  'plan': [
    for (final planStep in progress.plan)
      {
        'title': planStep.title,
        'doneAt': ?_utcOrNull(planStep.doneAt),
        'item': ?planStep.item,
      },
  ],
  'diary': [
    for (final sentence in progress.diary)
      {
        'at': _utc(sentence.at),
        'text': sentence.text,
        'summary': ?sentence.summary,
      },
  ],
  'spans': [
    for (final span in progress.spans)
      {'at': _utc(span.startedAt), 'activity': span.activity.name},
  ],
  if (progress.tokens case final tokens?)
    'tokens': {
      'newInput': tokens.newInput,
      'reread': tokens.reread,
      'written': tokens.written,
    },
  'landedAt': ?_utcOrNull(progress.landedAt),
};

http.Response _takeSent(
  http.Request sent,
  void Function(http.Request sent) onFeedbackSent,
) {
  onFeedbackSent(sent);
  return http.Response('{}', 200);
}
