import 'package:workbench/deploy/deploy_job.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('compact time left rounds up to whole minutes', () {
    expect(
      DeployJob.compactTimeLeftCaption(
        const Duration(minutes: 12, seconds: 1),
      ),
      '~13m left',
    );
    expect(
      DeployJob.compactTimeLeftCaption(const Duration(minutes: 3)),
      '~3m left',
    );
  });

  test('compact time left counts seconds in the last minute', () {
    expect(
      DeployJob.compactTimeLeftCaption(const Duration(seconds: 40)),
      '~40s left',
    );
  });

  test('compact time left says Overdue past the typical time', () {
    expect(DeployJob.compactTimeLeftCaption(Duration.zero), 'Overdue');
  });

  test('compact time left is absent without an estimate', () {
    expect(DeployJob.compactTimeLeftCaption(null), isNull);
  });
}
