import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/factory/mac_memory.dart';

void main() {
  test('used memory is app, wired and compressed, not cached files', () {
    final memory = MacMemory.fromSystemOutput(
      vmStat: '''
Mach Virtual Memory Statistics: (page size of 16384 bytes)
Pages free:                                    16381.
Pages wired down:                             196608.
Pages purgeable:                                6554.
File-backed pages:                            273357.
Anonymous pages:                              334234.
Pages occupied by compressor:                 131072.
''',
      sysctl:
          '17179869184\n'
          'total = 2048.00M  used = 512.00M  free = 1536.00M  (encrypted)\n',
    );
    expect(memory.totalGB, 16);
    // (334234 - 6554 + 196608 + 131072) pages of 16 KB.
    expect(memory.usedGB, closeTo(10, 0.001));
    expect(memory.swapTotalGB, 2);
    expect(memory.swapUsedGB, 0.5);
  });
}
