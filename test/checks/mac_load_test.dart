import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/release_train/check_failure.dart';
import 'package:workbench/release_train/mac_load.dart';

void main() {
  test('a Mac far over its cores or short of memory is overloaded', () {
    bool isOverloaded(double load, int pressure) => MacLoad(
      oneMinute: load,
      cores: 8,
      memoryPressure: pressure,
    ).isOverloaded;
    expect(isOverloaded(23, 1), isFalse);
    expect(isOverloaded(46, 1), isTrue);
    expect(isOverloaded(5, 2), isTrue);
  });

  test('only a failure that names other setup shows leaked state', () {
    CheckFailure failing(String error) =>
        CheckFailure(name: 'opens', error: error);
    expect(
      failing('LateInitializationError: Field has already been initialized.')
          .showsLeakedState,
      isTrue,
    );
    final CheckFailure slow = failing(
      'TimeoutException after 0:00:30.000000: Test timed out',
    );
    expect(slow.showsLeakedState, isFalse);
    expect(slow.isOutOfTime, isTrue);
  });
}
