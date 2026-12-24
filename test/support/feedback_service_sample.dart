import 'dart:convert';
import 'dart:io';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// The nucbox's feedback service answering with [received], in its own JSON.
FeedbackService sampleFeedbackService({
  List<ReceivedFeedback> received = const [],
  bool Function()? isReachable,
}) => FeedbackService(
  app: 'workbench',
  password: 'password',
  resolveBaseUrl: () async =>
      isReachable?.call() ?? true ? 'http://nucbox.test:3005' : null,
  httpClient: MockClient(
    (request) async => request.url.path.endsWith('/screenshot')
        ? http.Response.bytes(
            File('screenshots/history-iphone14promax.png').readAsBytesSync(),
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
                      'hasScreenshot': feedback.hasScreenshot,
                      'startedAt': ?feedback.startedAt
                          ?.toUtc()
                          .toIso8601String(),
                      'resolvedAt': ?feedback.resolvedAt
                          ?.toUtc()
                          .toIso8601String(),
                      'resolution': ?feedback.resolution,
                    },
                ],
              }),
            ),
            200,
          ),
  ),
);
