import 'dart:io';

/// The one-minute load average of this Mac, or 0 where it cannot be read.
double oneMinuteLoad() {
  final ProcessResult sysctl = Process.runSync('/usr/sbin/sysctl', [
    '-n',
    'vm.loadavg',
  ]);
  // `{ 2.31 2.10 1.98 }`
  final List<String> fields = '${sysctl.stdout}'.trim().split(RegExp(r'\s+'));
  return fields.length > 1 ? double.tryParse(fields[1]) ?? 0 : 0;
}
