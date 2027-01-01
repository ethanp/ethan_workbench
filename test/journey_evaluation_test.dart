import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/journeys/journey.dart';
import 'package:workbench/journeys/journey_step.dart';
import 'package:workbench/journeys/resource_limits.dart';

void main() {
  test('a fact the answer does not state is named', () {
    expect(
      Journey.missingFrom('BOOKS failed:\nthe phone timed out', [
        'books.*timed out',
        'fixed',
      ]),
      ['fixed'],
    );
  });

  test('a replayed tap finds its words again, not its old point', () {
    const tap = JourneyStep(
      action: 'tap',
      targetLabel: 'Factory',
      x: 10,
      y: 20,
    );
    expect(tap.replayCommand, {
      'do': 'tapTarget',
      'label': 'Factory',
      'index': 0,
    });
  });

  test('going back to a screen already left is a backtrack', () {
    const walk = [
      JourneyStep(action: 'look', screen: 'Actions'),
      JourneyStep(action: 'tap', screen: 'Factory'),
      JourneyStep(action: 'scroll', screen: 'Factory'),
      JourneyStep(action: 'tap', screen: 'Actions'),
    ];
    expect(walk.actions, hasLength(3));
    expect(walk.backtracks, 1);
  });

  test('only a figure over its limit is reported', () {
    const limits = ResourceLimits({
      'phone': {'idleFrames': 0, 'peakMemoryMB': 600},
    });
    expect(
      limits.exceededBy({
        'phone': <String, Object?>{'idleFrames': 3, 'peakMemoryMB': 600},
      }),
      ['phone idleFrames: 3, limit 0'],
    );
  });
}
