import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:workbench/feedback_service/feedback_service_client.dart';

void main() {
  test('a service no address reaches says what failed at each', () async {
    final client = FeedbackServiceClient(
      urls: ['http://refused:3005', 'http://silent:3005', 'http://broken:3005'],
      password: 'password',
      httpClient: MockClient(
        (request) async => switch (request.url.host) {
          'refused' => throw http.ClientException('No route to host'),
          'silent' => throw TimeoutException(null),
          _ => http.Response('', 502),
        },
      ),
    );

    await expectLater(
      client.get('/arrivals'),
      throwsA(
        isA<FeedbackServiceFailure>().having(
          (failure) => failure.message.split('\n').skip(1),
          'failure at each address',
          [
            allOf(
              startsWith('http://refused:3005 failed: '),
              contains('No route to host'),
            ),
            'http://silent:3005 gave no answer in 2 s',
            'http://broken:3005 answered 502',
          ],
        ),
      ),
    );
  });
}
