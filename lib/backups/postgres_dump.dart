import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// One table's data in a dump.
class const DumpedTable({
  required final String name,
  required final int rowCount,

  /// The rows as uncompressed text, so tables compare by how much they hold
  /// rather than by how well they compress.
  required final int byteCount,
}) {
  factory fromJson(Map<String, dynamic> json) {
    return DumpedTable(
      name: json['name'] as String,
      rowCount: json['rowCount'] as int,
      byteCount: json['byteCount'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'rowCount': rowCount,
    'byteCount': byteCount,
  };
}

/// Reads what a `pg_dump -Fc` archive holds, table by table, by reading and
/// decompressing every row in it. No Postgres tools are needed: this Mac has
/// none.
///
/// The layout follows Postgres's own `pg_backup_archiver.c`: a header, a table
/// of contents, then one block of compressed `COPY` text per table. The
/// contents give no block offsets, because the server writes its dumps to a
/// pipe, so blocks are read in order.
class PostgresDump._(final Uint8List _bytes) {
  late final ByteData _byteData = ByteData.sublistView(_bytes);
  int _position = 0;

  /// Archive format 1.15, which Postgres 16 writes.
  static const _formatMajor = 1;
  static const _formatMinor = 15;
  static const _customFormat = 1;
  static const _gzip = 1;
  static const _tableDataBlock = 1;

  /// Ends every table's `COPY` text, after its last row.
  static final Uint8List _copyEnd = ascii.encode('\\.\n\n\n');

  /// The tables in [bytes], in the dump's order, empty ones included.
  ///
  /// Throws [FormatException] when the archive is cut short, damaged, or in a
  /// format this does not know.
  static List<DumpedTable> tablesIn(Uint8List bytes) {
    try {
      return PostgresDump._(bytes)._readTables();
    } on RangeError {
      throw const FormatException('The file is cut short');
    }
  }

  List<DumpedTable> _readTables() {
    _readHeader();
    final Map<int, String> tableNamesByDumpId = _readTableOfContents();
    final tables = <DumpedTable>[];
    while (_position < _bytes.length) {
      final int blockType = _readByte();
      if (blockType != _tableDataBlock) {
        throw FormatException('Unknown data block type $blockType');
      }
      final int dumpId = _readInt();
      final String? tableName = tableNamesByDumpId.remove(dumpId);
      if (tableName == null) {
        throw FormatException('Data block $dumpId is not in the contents');
      }
      tables.add(_readTableData(tableName));
    }
    if (tableNamesByDumpId.isNotEmpty) {
      throw FormatException(
        'The file ends before ${tableNamesByDumpId.values.first}',
      );
    }
    return tables;
  }

  void _readHeader() {
    if (ascii.decode(_take(5), allowInvalid: true) != 'PGDMP') {
      throw const FormatException('Not a pg_dump archive');
    }
    final int major = _readByte();
    final int minor = _readByte();
    _readByte(); // revision
    if (major != _formatMajor || minor != _formatMinor) {
      throw FormatException(
        'Workbench cannot read pg_dump format $major.$minor',
      );
    }
    final int intSize = _readByte();
    final int offsetSize = _readByte();
    final int format = _readByte();
    final int compression = _readByte();
    if (intSize != 4 ||
        offsetSize != 8 ||
        format != _customFormat ||
        compression != _gzip) {
      throw const FormatException('Not a gzip custom-format pg_dump archive');
    }
    const creationDateParts = 7;
    for (var part = 0; part < creationDateParts; part++) {
      _readInt();
    }
    _readString(); // database name
    _readString(); // server version
    _readString(); // pg_dump version
  }

  /// Table names by the id their data block carries.
  Map<int, String> _readTableOfContents() {
    final tableNamesByDumpId = <int, String>{};
    final int entryCount = _readInt();
    for (var entry = 0; entry < entryCount; entry++) {
      final int dumpId = _readInt();
      _readInt(); // had a dumper
      _readString(); // catalog table oid
      _readString(); // oid
      final String? tag = _readString();
      final String? description = _readString();
      _readInt(); // section
      _readString(); // definition
      _readString(); // drop statement
      _readString(); // copy statement
      _readString(); // schema
      _readString(); // tablespace
      _readString(); // table access method
      _readString(); // owner
      _readString(); // with oids
      while (_readString() != null) {} // dependencies, ended by a null
      _take(1 + 8); // data offset, unset in a dump written to a pipe
      if (description == 'TABLE DATA') tableNamesByDumpId[dumpId] = tag!;
    }
    return tableNamesByDumpId;
  }

  DumpedTable _readTableData(String tableName) {
    final compressedRows = BytesBuilder(copy: false);
    for (var length = _readInt(); length != 0; length = _readInt()) {
      compressedRows.add(_take(length));
    }
    final List<int> copyText = zlib.decode(compressedRows.takeBytes());
    final int rowsByteCount = copyText.length - _copyEnd.length;
    for (var index = 0; index < _copyEnd.length; index++) {
      if (rowsByteCount < 0 ||
          copyText[rowsByteCount + index] != _copyEnd[index]) {
        throw FormatException('$tableName is cut short');
      }
    }
    // COPY escapes line breaks inside values, so each one ends a row.
    const lineFeed = 0x0A;
    var rowCount = 0;
    for (var index = 0; index < rowsByteCount; index++) {
      if (copyText[index] == lineFeed) rowCount++;
    }
    return DumpedTable(
      name: tableName,
      rowCount: rowCount,
      byteCount: rowsByteCount,
    );
  }

  Uint8List _take(int length) {
    final int start = _position;
    RangeError.checkValidRange(start, start + length, _bytes.length);
    _position += length;
    return Uint8List.sublistView(_bytes, start, _position);
  }

  int _readByte() => _take(1).single;

  /// A sign byte, then the magnitude, low byte first.
  int _readInt() {
    final bool negative = _readByte() != 0;
    final int magnitude = _byteData.getUint32(_position, Endian.little);
    _position += 4;
    return negative ? -magnitude : magnitude;
  }

  /// Null is written as length -1.
  String? _readString() {
    final int length = _readInt();
    if (length < 0) return null;
    return utf8.decode(_take(length), allowMalformed: true);
  }
}
