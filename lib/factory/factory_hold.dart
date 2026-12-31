import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

/// Why the factory starts nothing new, and the limits it keeps to, as
/// `factory/factory_hold.mjs` decides them: the node test runner reads it too.
class const FactoryHold(final String workbenchRoot) {
  Future<ProcessResult> _factory(String verb) => Process.run(
    '/opt/homebrew/bin/node',
    [path.join(workbenchRoot, 'factory', 'factory.mjs'), verb],
  );

  /// Why no new work may start, or null. A script that cannot run holds
  /// nothing: deploys must not depend on node being well.
  Future<String?> reason() async {
    try {
      final ProcessResult hold = await _factory('hold');
      final String printed = (hold.stdout as String).trim();
      return hold.exitCode != 0 || printed.isEmpty ? null : printed;
    } on ProcessException {
      return null;
    }
  }

  Future<int> workingFeedbackSessionLimit() async {
    final ProcessResult limits = await _factory('limits');
    if (limits.exitCode != 0) {
      throw ProcessException('factory', ['limits'], '${limits.stderr}');
    }
    return (jsonDecode(limits.stdout as String)
            as Map<String, dynamic>)['workingFeedbackSessions']
        as int;
  }
}
