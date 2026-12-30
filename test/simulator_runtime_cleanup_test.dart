import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/run/simulator_runtime_cleanup.dart';

Map<String, dynamic> _runtime(String platform, String version) => {
  'platformIdentifier': 'com.apple.platform.${platform}simulator',
  'runtimeIdentifier': '$platform-$version',
  'version': version,
  'deletable': true,
};

Map<String, dynamic> _device(String name, {String state = 'Shutdown'}) => {
  'name': name,
  'state': state,
};

void main() {
  final runtimesById = <String, dynamic>{
    'meSimRuntime': _runtime('iphone', '26.5'),
    'unusedIos': _runtime('iphone', '27.0'),
    'newestIos': _runtime('iphone', '27.1'),
    'oldWatch': _runtime('watch', '9.4'),
    'newestWatch': _runtime('watch', '26.5'),
  };

  test('keeps meSim\'s iOS and the newest watchOS', () {
    expect(
      const SimulatorRuntimeCleanup().unusedRuntimeIds(
        runtimesById: runtimesById,
        devicesByRuntime: {
          'iphone-26.5': [_device('meSim')],
          'iphone-27.0': [_device('iPad (A16)')],
        },
      ),
      ['unusedIos', 'newestIos', 'oldWatch'],
    );
  });

  test('keeps a runtime with a booted device', () {
    expect(
      const SimulatorRuntimeCleanup().unusedRuntimeIds(
        runtimesById: runtimesById,
        devicesByRuntime: {
          'iphone-26.5': [_device('meSim')],
          'iphone-27.1': [_device('iPhone 17', state: 'Booted')],
        },
      ),
      ['unusedIos', 'oldWatch'],
    );
  });

  test('keeps every iOS runtime while there is no meSim', () {
    expect(
      const SimulatorRuntimeCleanup().unusedRuntimeIds(
        runtimesById: runtimesById,
        devicesByRuntime: const {},
      ),
      ['oldWatch'],
    );
  });
}
