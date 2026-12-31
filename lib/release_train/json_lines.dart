import 'dart:convert';
import 'dart:io';

/// A file of one JSON object a line, as the release train keeps its records.
class const JsonLines(final String file) {
  List<Map<String, dynamic>> read() {
    final records = File(file);
    if (!records.existsSync()) return [];
    return [
      for (final line in records.readAsStringSync().split('\n'))
        if (line.isNotEmpty) jsonDecode(line) as Map<String, dynamic>,
    ];
  }

  void append(Iterable<Map<String, Object?>> records) =>
      File(file).writeAsStringSync(
        [for (final record in records) '${jsonEncode(record)}\n'].join(),
        mode: FileMode.append,
      );

  void write(Iterable<Map<String, Object?>> records) => File(file)
      .writeAsStringSync(
        [for (final record in records) '${jsonEncode(record)}\n'].join(),
      );
}
