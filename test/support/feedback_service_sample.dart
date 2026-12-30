import 'dart:convert';
import 'dart:io';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:workbench/feedback/received_feedback.dart';

/// The nucbox's feedback service answering with [received], in its own JSON.
FeedbackService sampleFeedbackService({
  List<ReceivedFeedback> received = const [],
  bool Function()? isReachable,

  /// Whether it answers with something only a newer Workbench understands.
  bool Function()? isNewerThanApp,

  /// What `GET /questions` lists, in the service's JSON.
  List<Map<String, Object?>> questions = const [],
  void Function(http.Request answer)? onAnswerPosted,
  void Function(http.Request followUp)? onFollowUpSent,
  void Function(http.Request stop)? onStopPosted,
  void Function(http.Request interrupt)? onInterruptPosted,

  /// What a picture kept with a review or message is, by its file name.
  List<int> Function(String file)? keptPicture,
}) => FeedbackService(
  app: 'workbench',
  password: 'password',
  resolveBaseUrl: () async =>
      isReachable?.call() ?? true ? 'http://nucbox.test:3005' : null,
  httpClient: MockClient(
    (request) async => request.url.path.startsWith('/questions')
        ? _answerAboutQuestions(request, questions, onAnswerPosted)
        : request.url.path.contains('/follow-ups/')
        ? _takeFollowUp(request, onFollowUpSent)
        : request.url.path.endsWith('/stop')
        ? _takeStop(request, onStopPosted)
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
                      'status': isNewerThanApp?.call() ?? false
                          ? 'addedLater'
                          : feedback.status.name,
                      'hasScreenshot': feedback.hasScreenshot,
                      'designFirstStep': ?feedback.designFirstStep?.name,
                      'canStop': feedback.canStop,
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
                        },
                      if (feedback.sharedSession case final shared?)
                        'sharedSession': {
                          'id': shared.feedbackId,
                          'isUnread': shared.isUnread,
                        },
                      'hasMarkedScreenshot': feedback.hasMarkedScreenshot,
                      if (feedback.markNotes.isNotEmpty)
                        'screenshotMarkup': {
                          'marks': [
                            for (final note in feedback.markNotes)
                              {'note': note},
                          ],
                        },
                      'startedAt': ?feedback.startedAt
                          ?.toUtc()
                          .toIso8601String(),
                      'resolvedAt': ?feedback.resolvedAt
                          ?.toUtc()
                          .toIso8601String(),
                      'summary': ?feedback.summary,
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
                            'from': message.isFromUser ? 'user' : 'claude',
                            'text': message.text,
                            'at': message.at.toUtc().toIso8601String(),
                            if (message.isUnread) 'kind': 'followUp',
                            'pictures': [
                              for (final picture in message.pictures)
                                {'label': picture.label, 'file': picture.file},
                            ],
                          },
                      ],
                      'hasBeforeScreenshot': feedback.hasBeforeScreenshot,
                      'hasAfterScreenshot': feedback.hasAfterScreenshot,
                      if (feedback.progress case final progress?)
                        'progress': {
                          'step': progress.step,
                          'updatedAt': _utc(progress.updatedAt),
                          'stoppedAt': ?_utcOrNull(progress.stoppedAt),
                          'plan': [
                            for (final planStep in progress.plan)
                              {
                                'title': planStep.title,
                                'doneAt': ?_utcOrNull(planStep.doneAt),
                              },
                          ],
                          'diary': [
                            for (final sentence in progress.diary)
                              {'at': _utc(sentence.at), 'text': sentence.text},
                          ],
                          'spans': [
                            for (final span in progress.spans)
                              {
                                'at': _utc(span.startedAt),
                                'activity': span.activity.name,
                              },
                          ],
                          'files': List.filled(
                            progress.changedFileCount,
                            'lib/a.dart',
                          ),
                          'filesChangedAt': ?_utcOrNull(
                            progress.filesChangedAt,
                          ),
                          if (progress.testRun case final testRun?)
                            'tests': {
                              'passed': testRun.passed,
                              'at': _utc(testRun.at),
                              'count': testRun.count,
                              'isSinceLastChange': testRun.isSinceLastChange,
                            },
                          'landedAt': ?_utcOrNull(progress.landedAt),
                          'serverDeployedAt': ?_utcOrNull(
                            progress.serverDeployedAt,
                          ),
                          'installs': [
                            if (progress.macInstalledAt case final at?)
                              {'at': _utc(at), 'onPhone': false},
                            if (progress.phoneInstalledAt case final at?)
                              {'at': _utc(at), 'onPhone': true},
                          ],
                          'needsServerDeploy': progress.needsServerDeploy,
                          'needsPhoneInstall': progress.needsPhoneInstall,
                        },
                    },
                ],
              }),
            ),
            200,
          ),
  ),
);

String _utc(DateTime moment) => moment.toUtc().toIso8601String();

String? _utcOrNull(DateTime? moment) => moment?.toUtc().toIso8601String();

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
