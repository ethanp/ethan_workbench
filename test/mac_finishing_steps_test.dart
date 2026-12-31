import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:workbench/feedback_service/feedback_service_client.dart';
import 'package:workbench/finishing/finishing_steps.dart';
import 'package:workbench/finishing/mac_finishing_steps.dart';
import 'package:workbench/finishing/shipped_change.dart';

const _change = ShippedChange(
  feedbackId: 'a',
  shipmentId: 'ship',
  apps: ['workbench'],
  resolution: 'Fixed.',
  changeSummary: 'Fixed.',
);

MacFinishingSteps _answeredWith(int status) => MacFinishingSteps(
  codeRoot: Directory.systemTemp.path,
  feedbackService: FeedbackServiceClient(
    urls: ['http://feedback'],
    password: 'secret',
    httpClient: MockClient(
      (request) async => http.Response(
        jsonEncode({'error': 'refused'}),
        request.url.path == '/health' ? 200 : status,
      ),
    ),
  ),
  log: (_) {},
);

void main() {
  test('what the service answers decides whose fault a refusal is', () async {
    for (final (status, failure) in [
      (412, isA<SupersededShipment>()),
      (409, isA<FinishingFailure>()),
      (500, isA<FinishingInterrupted>()),
    ]) {
      await expectLater(
        _answeredWith(status).sendBack(_change, reason: 'why', cause: 'what'),
        throwsA(failure),
      );
    }
  });
}
