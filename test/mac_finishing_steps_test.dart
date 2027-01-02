import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/feedback_service/feedback_service_client.dart';
import 'package:workbench/finishing/finishing_steps.dart';
import 'package:workbench/finishing/mac_finishing_steps.dart';
import 'package:workbench/finishing/shipped_change.dart';
import 'package:workbench/release_train/json_lines.dart';

const _change = ShippedChange(
  feedbackId: 'a',
  shipmentId: 'ship',
  apps: ['workbench'],
  resolution: 'Fixed.',
  changeSummary: 'Fixed.',
);

MacFinishingSteps _answeredWith(int status, {String? codeRoot}) =>
    MacFinishingSteps(
      codeRoot: codeRoot ?? Directory.systemTemp.path,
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

  test('a deploy it queues is noted for the train that landed the change, even '
      'when it then fails', () async {
    final Directory codeRoot = Directory.systemTemp.createTempSync('deploys');
    addTearDown(() => codeRoot.deleteSync(recursive: true));
    void script(String file, String body) {
      File('${codeRoot.path}/$file')
        ..createSync(recursive: true)
        ..writeAsStringSync('#!/bin/sh\n$body');
      Process.runSync('chmod', ['+x', '${codeRoot.path}/$file']);
    }

    script('Flutter/workouts/scripts/wait_for_open_workout.sh', 'exit 0\n');
    script(
      'Flutter/workbench/scripts/workbench',
      'case "\$1 \$2 \$3" in\n'
          '"deploy workouts --wait")\n'
          '  printf "job-phone\\tworkouts\\tios\\twaiting\\n"\n'
          '  printf "job-phone\\tfailed\\n"; exit 1;;\n'
          'deploy*) printf "job-mac\\tworkouts\\tmacos\\twaiting\\n";;\n'
          'esac\n',
    );
    final Directory trainFolder = Directory(
      '${codeRoot.path}/.feedback_copies/.release_train',
    )..createSync(recursive: true);
    final MacFinishingSteps steps = _answeredWith(200, codeRoot: codeRoot.path);

    await steps.queueDeploy(
      const UnqueuedDeploy(appId: 'workouts', platform: DeployPlatform.macos),
      changes: [_change],
    );
    await expectLater(
      steps.installWorkoutsOnPhone([_change]),
      throwsA(isA<FinishingFailure>()),
    );

    expect(
      [
        for (final noted in JsonLines(
          '${trainFolder.path}/later_deploys.jsonl',
        ).read())
          (noted['job'], noted['items'].toString(), noted['isAfterWorkout']),
      ],
      [('job-mac', '[a]', false), ('job-phone', '[a]', true)],
    );
  });
}
