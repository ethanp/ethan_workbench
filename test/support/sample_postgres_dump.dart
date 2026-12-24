import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Writes archives laid out as `pg_dump -Fc` of Postgres 16 writes them to a
/// pipe, for tests of what reads them.
abstract final class SamplePostgresDump() {
  /// [copyRowsByTable] holds each table's rows as `COPY` text lines.
  static Uint8List write(
    Map<String, List<String>> copyRowsByTable, {
    int formatMinor = 15,
    String copyEnd = '\\.\n\n\n',
  }) {
    final archive = BytesBuilder()
      ..add(ascii.encode('PGDMP'))
      ..add([1, formatMinor, 0, 4, 8, 1, 1]);
    for (var datePart = 0; datePart < 7; datePart++) {
      archive.add(_int(0));
    }
    archive
      ..add(_string('books'))
      ..add(_string('16.11'))
      ..add(_string('16.11'))
      // A table's definition comes before its data, and has no data block.
      ..add(_int(copyRowsByTable.length * 2));
    for (final (index, tableName) in copyRowsByTable.keys.indexed) {
      archive
        ..add(_contentsEntry(100 + index, tableName, 'TABLE'))
        ..add(_contentsEntry(200 + index, tableName, 'TABLE DATA'));
    }
    for (final (index, rows) in copyRowsByTable.values.indexed) {
      final List<int> compressed = zlib.encode(
        utf8.encode(rows.map((row) => '$row\n').join() + copyEnd),
      );
      // In two chunks, as pg_dump splits larger tables.
      final int half = compressed.length ~/ 2;
      archive
        ..addByte(1)
        ..add(_int(200 + index))
        ..add(_int(half))
        ..add(compressed.sublist(0, half))
        ..add(_int(compressed.length - half))
        ..add(compressed.sublist(half))
        ..add(_int(0));
    }
    return archive.takeBytes();
  }

  static List<int> _contentsEntry(int dumpId, String tag, String description) =>
      [
        ..._int(dumpId),
        ..._int(1),
        ..._string('1259'),
        ..._string('16400'),
        ..._string(tag),
        ..._string(description),
        ..._int(3),
        ..._string(''),
        ..._string(null),
        ..._string('COPY'),
        ..._string('public'),
        ..._string(null),
        ..._string('heap'),
        ..._string('books'),
        ..._string('false'),
        ..._string('99'),
        ..._string(null),
        ...List.filled(9, 1),
      ];

  static List<int> _int(int number) => [
    number < 0 ? 1 : 0,
    ...(ByteData(
      4,
    )..setUint32(0, number.abs(), Endian.little)).buffer.asUint8List(),
  ];

  static List<int> _string(String? text) =>
      text == null ? _int(-1) : [..._int(text.length), ...ascii.encode(text)];
}
