import 'dart:convert';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:workbench/feedback/feedback_reading.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/received_feedback.dart';

void main() {
  test('reads everything received, with its status', () async {
    final List<http.Request> requests = [];
    final service = FeedbackService(
      app: 'workbench',
      password: 'shared password',
      resolveBaseUrl: () async => 'http://nucbox.test:3005',
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'feedback': [
                for (final (id, status, times) in [
                  ('a', 'waiting', <String, String>{}),
                  ('b', 'working', {'startedAt': '2026-12-24T19:00:00Z'}),
                  // What it says it is, whatever its times suggest.
                  ('c', 'waiting', {'startedAt': '2026-12-24T19:00:00Z'}),
                  (
                    'd',
                    'resolved',
                    {
                      'startedAt': '2026-12-24T19:00:00Z',
                      'resolvedAt': '2026-12-24T20:00:00Z',
                      'resolution': 'Moved the timer — done',
                      'changeSummary': 'Moved the timer.',
                    },
                  ),
                ])
                  {
                    'id': id,
                    'status': status,
                    'app': 'workouts',
                    'message': '',
                    'sentAt': '2026-12-24T18:00:00Z',
                    'platform': 'iOS 430x932',
                    'hasScreenshot': true,
                    ...times,
                  },
              ],
            }),
          ),
          200,
        );
      }),
    );
    final List<ReceivedFeedback> received = await service.fetchReceived();
    expect(received.map((feedback) => feedback.status), [
      FeedbackStatus.waiting,
      FeedbackStatus.working,
      FeedbackStatus.waiting,
      FeedbackStatus.resolved,
    ]);
    expect(received.last.resolution, 'Moved the timer — done');
    expect(received.last.changeSummary, 'Moved the timer.');
    expect(requests.single.headers['Authorization'], 'Bearer shared password');
  });
}
