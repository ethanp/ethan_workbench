import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

/// What one fresh Claude said and what it cost.
class const EvaluatorReply({
  required final String text,
  required final int inputTokens,
  required final int cacheWriteTokens,
  required final int cacheReadTokens,
  required final int outputTokens,
  required final int modelMs,
}) {
  Map<String, Object?> get tokensJson => {
    'input': inputTokens,
    'cacheWrite': cacheWriteTokens,
    'cacheRead': cacheReadTokens,
    'output': outputTokens,
  };
}

/// A Claude that knows only what it is given: no settings, project rules,
/// files or tools beyond [mcpServers] and [builtInTools].
class const EvaluatorAgent({
  required final String model,
  final double maxUsd = 0.6,
  final Duration limit = const Duration(minutes: 6),
}) {
  /// [folder] becomes its working directory, which should hold nothing it must
  /// not read.
  Future<EvaluatorReply> ask(
    String prompt, {
    required String folder,
    required String systemPrompt,
    Map<String, Object?> mcpServers = const {},
    String builtInTools = '',
  }) async {
    Directory(folder).createSync(recursive: true);
    final config = File(path.join(folder, 'mcp.json'))
      ..writeAsStringSync(jsonEncode({'mcpServers': mcpServers}));
    final Process process = await Process.start('claude', [
      '-p',
      '--model',
      model,
      '--system-prompt',
      systemPrompt,
      '--tools',
      builtInTools,
      '--strict-mcp-config',
      '--mcp-config',
      config.path,
      '--setting-sources',
      '',
      '--disable-slash-commands',
      '--no-session-persistence',
      '--max-budget-usd',
      '$maxUsd',
      '--output-format',
      'json',
      '--allowedTools',
      [
        for (final server in mcpServers.keys) 'mcp__$server',
        if (builtInTools.isNotEmpty) builtInTools,
      ].join(','),
    ], workingDirectory: folder);
    process.stdin.write(prompt);
    await process.stdin.close();
    final Future<String> output = process.stdout.transform(utf8.decoder).join();
    final Future<String> errors = process.stderr.transform(utf8.decoder).join();
    final timeout = Timer(limit, process.kill);
    final int exitCode = await process.exitCode;
    timeout.cancel();
    final String printed = await output;
    if (printed.trim().isEmpty) {
      throw StateError('claude gave nothing ($exitCode): ${await errors}');
    }
    final result = jsonDecode(printed) as Map<String, dynamic>;
    final usage = result['usage'] as Map<String, dynamic>? ?? const {};
    return EvaluatorReply(
      text: result['result'] as String? ?? '${result['subtype']}',
      inputTokens: usage['input_tokens'] as int? ?? 0,
      cacheWriteTokens: usage['cache_creation_input_tokens'] as int? ?? 0,
      cacheReadTokens: usage['cache_read_input_tokens'] as int? ?? 0,
      outputTokens: usage['output_tokens'] as int? ?? 0,
      modelMs: result['duration_api_ms'] as int? ?? 0,
    );
  }
}
