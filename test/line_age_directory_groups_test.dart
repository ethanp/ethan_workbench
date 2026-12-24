import 'package:workbench/line_age/line_age_legend.dart';
import 'package:workbench/line_age/line_age_report.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:workbench/line_age/line_age_directory_groups.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('directory key uses parent path capped at three segments', () {
    expect(LineAgeDirectoryGroups.keyForFile('main.dart'), '(repo root)');
    expect(LineAgeDirectoryGroups.keyForFile('lib/main.dart'), 'lib');
    expect(
      LineAgeDirectoryGroups.keyForFile('lib/screens/home.dart'),
      'lib/screens',
    );
    expect(
      LineAgeDirectoryGroups.keyForFile('lib/screens/home/body.dart'),
      'lib/screens/home',
    );
    expect(
      LineAgeDirectoryGroups.keyForFile('lib/features/cardio/detail.dart'),
      'lib/features/cardio',
    );
    expect(
      LineAgeDirectoryGroups.keyForFile(
        'lib/services/repositories/cardio_import.dart',
      ),
      'lib/services/repositories',
    );
    expect(
      LineAgeDirectoryGroups.keyForFile('test/ui/trends/a_test.dart'),
      'test',
    );
    expect(LineAgeDirectoryGroups.keyForFile('test/a_test.dart'), 'test');
    expect(
      LineAgeDirectoryGroups.keyForFile(
        'apps/music_listen/test/ui/a_test.dart',
      ),
      'apps/music_listen/test',
    );
    expect(
      LineAgeDirectoryGroups.keyForFile('apps/music_listen/lib/main.dart'),
      'apps/music_listen/lib',
    );
    expect(
      LineAgeDirectoryGroups.keyForFile('apps/music_listen/lib/ui/home.dart'),
      'apps/music_listen/lib',
    );
  });

  test(
    'legend keeps top directories distinct and folds the rest into other',
    () {
      final files = <String, int>{
        for (var index = 0; index < 24; index++)
          'pkg$index/lib/a.dart': 100 - index,
      };
      final report = LineAgeReport(
        repoName: 'demo',
        months: [
          LineAgeMonth(
            month: '2026-01',
            totalLines: files.values.fold(0, (sum, n) => sum + n),
            segments: files.entries.mapL(
              (entry) =>
                  LineAgeSegment(file: entry.key, lineCount: entry.value),
            ),
          ),
        ],
        totalLinesByFile: files,
        totalLines: files.values.fold(0, (sum, n) => sum + n),
        fileCount: files.length,
      );

      final legend = LineAgeLegend.groupedBy(
        LineAgeDirectoryGroups.keyForFile,
        report,
      );
      expect(legend.orderedKeys.length, 21); // 20 + other
      expect(legend.orderedKeys.last, LineAgeLegend.otherKey);
      expect(legend.resolveKey('pkg22/lib/a.dart'), LineAgeLegend.otherKey);
      expect(legend.colorForKey('pkg0/lib'), isNot(const Color(0xFF64748B)));
    },
  );
}
