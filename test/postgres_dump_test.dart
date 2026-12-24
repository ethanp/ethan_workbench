import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/backups/postgres_dump.dart';

import 'support/sample_postgres_dump.dart';

void main() {
  final Uint8List dump = SamplePostgresDump.write({
    'books': ['1\tDune', '2\tTwo\\nlines', '3\tCafé'],
    'sync_state': [],
  });

  Matcher throwsReason(String reason) => throwsA(
    isA<FormatException>().having(
      (error) => error.message,
      'message',
      contains(reason),
    ),
  );

  test('every table is counted, empty ones included', () {
    final List<DumpedTable> tables = PostgresDump.tablesIn(dump);
    expect(tables.map((table) => (table.name, table.rowCount)), [
      ('books', 3),
      ('sync_state', 0),
    ]);
    // "1\tDune\n" + "2\tTwo\\nlines\n" + "3\tCafé\n", é being two bytes.
    expect(tables.map((table) => table.byteCount), [7 + 13 + 8, 0]);
  });

  test('no cut-short file passes for a whole one', () {
    for (var length = 0; length < dump.length; length++) {
      expect(
        () => PostgresDump.tablesIn(Uint8List.sublistView(dump, 0, length)),
        throwsFormatException,
        reason: 'cut at $length of ${dump.length} bytes',
      );
    }
  });

  test('a table that stops before its end is reported by name', () {
    expect(
      () => PostgresDump.tablesIn(
        SamplePostgresDump.write({
          'books': ['1\tDune'],
        }, copyEnd: ''),
      ),
      throwsReason('books is cut short'),
    );
  });

  test('a newer pg_dump format is refused, not misread', () {
    expect(
      () =>
          PostgresDump.tablesIn(SamplePostgresDump.write({}, formatMinor: 16)),
      throwsReason('format 1.16'),
    );
  });
}
