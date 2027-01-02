import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Reading an enum's name with `byName` fails on a name that a newer or older
/// version wrote. What another program wrote is read with `KnownNames`
/// (lib/version_skew/known_names.dart) instead.
void main() {
  /// Files that may read names strictly, with how many times, and why no other
  /// version can have written them.
  const strictReads = {
    // Typed on the command line.
    'lib/cli/local_run_commands.dart': 1,
    'lib/journeys/journey_commands.dart': 1,
    // The repo's own files, read by the same commit's code.
    'lib/journeys/journey.dart': 1,
    // Names this process made from folder names a moment before.
    'lib/release_train/release_train_runner.dart': 1,
    'lib/release_train/change_forecast_reader.dart': 1,
    // Asks whether a name is known, and refuses or skips it when it is not.
    'lib/dashboard/dashboard_history.dart': 1,
    'lib/feedback_service/server/feedback_server.dart': 1,
    'lib/feedback_service/server/session_progress_record.dart': 1,
    'lib/feedback_service/uml_diagram.dart': 1,
    'lib/mac_status/mac_status_kind.dart': 1,
  };
  final strictRead = RegExp(r'\.byName\b|\.asNameMap\(');

  test('what another program wrote is read with KnownNames', () {
    final Map<String, int> found = {
      for (final folder in ['lib', 'bin'])
        for (final file in Directory(folder).listSync(recursive: true))
          if (file is File && file.path.endsWith('.dart'))
            if (strictRead.allMatches(file.readAsStringSync()).length
                case final count when count > 0)
              file.path: count,
    };

    expect(
      found,
      strictReads,
      reason:
          'Read the name with values.named, namedOr or namedOrNull. Only what '
          'no other version can have written belongs in this list.',
    );
  });
}
