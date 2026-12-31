import 'dart:convert';
import 'dart:io';

/// A file of Claude Code's that has one JSON entry to a line, and may be being
/// written.
class const Transcript(final String file) {
  /// The entries of the lines that contain [marker], oldest first; none when
  /// the file cannot be read. Looking for the marker first saves decoding the
  /// rest of a long transcript.
  Future<List<Map<String, dynamic>>> entriesContaining(String marker) async {
    final String written;
    try {
      written = utf8.decode(
        await File(file).readAsBytes(),
        allowMalformed: true,
      );
    } on FileSystemException {
      return const [];
    }
    return [
      for (final line in written.split('\n'))
        if (line.contains(marker)) ?_entryOf(line),
    ];
  }

  /// Null for the last line while it is still being written.
  static Map<String, dynamic>? _entryOf(String line) {
    try {
      final Object? entry = jsonDecode(line);
      return entry is Map<String, dynamic> ? entry : null;
    } on FormatException {
      return null;
    }
  }

  /// The parts of the message of [entry]; none when it is plain text.
  static List<Map<String, dynamic>> partsOf(Map<String, dynamic> entry) =>
      switch (entry['message']) {
        {'content': final List<dynamic> content} =>
          content.whereType<Map<String, dynamic>>().toList(),
        _ => const [],
      };
}
