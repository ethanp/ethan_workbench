import 'dart:convert';
import 'dart:io';

/// What a tool gave back: MCP content blocks, and whether it is an error.
class const McpToolResult(
  final List<Map<String, Object?>> content, {
  final bool isError = false,
}) {
  new text(String text, {bool isError = false})
    : this([
        {'type': 'text', 'text': text},
      ], isError: isError);
}

/// One tool a server offers. Whatever [run] throws is reported as the tool's
/// error.
class McpTool({
  required final String name,
  required final String description,
  required final Map<String, Object?> properties,
  required final List<String> required,

  /// Changes nothing, so a client may call it without asking the user.
  final bool isReadOnly = false,
  required final Future<McpToolResult> Function(Map<String, dynamic> arguments)
  run,
}) {
  Map<String, Object?> get descriptor => {
    'name': name,
    'description': description,
    'inputSchema': {
      'type': 'object',
      'properties': properties,
      'required': required,
      'additionalProperties': false,
    },
    'annotations': {'readOnlyHint': isReadOnly},
  };
}

class _UnknownRequest(final String message) implements Exception;

/// MCP over stdio, which is newline-delimited JSON-RPC 2.0.
abstract class StdioMcpServer() {
  /// Newest first; the same list as ethan_sync's stdio_mcp.mjs.
  static const _protocolVersions = [
    '2025-11-25',
    '2025-06-18',
    '2025-03-26',
    '2024-11-05',
  ];

  /// The name it is registered under.
  String get serverName;

  /// What it reaches and what to be careful of.
  String get instructions;

  List<McpTool> get tools;

  /// Serves stdin and stdout until stdin closes.
  Future<void> serveStdio() => serve(
    stdin.transform(utf8.decoder).transform(const LineSplitter()),
    stdout.writeln,
  );

  /// Answers each request of [lines] as it finishes, not in the order asked, so
  /// a tool that waits (a deploy) does not hold up the others.
  Future<void> serve(
    Stream<String> lines,
    void Function(String reply) writeReply,
  ) async {
    final answering = <Future<void>>[];
    await for (final line in lines) {
      if (line.trim().isEmpty) continue;
      final Object? message;
      try {
        message = jsonDecode(line);
      } on FormatException {
        writeReply(jsonEncode(_error(null, -32700, 'Parse error')));
        continue;
      }
      if (message is! Map<String, dynamic>) {
        writeReply(jsonEncode(_error(null, -32600, 'Invalid request')));
        continue;
      }
      answering.add(
        handle(message).then((reply) {
          if (reply != null) writeReply(jsonEncode(reply));
        }),
      );
    }
    await Future.wait(answering);
  }

  /// The JSON-RPC reply to [message], or null for a notification.
  Future<Map<String, dynamic>?> handle(Map<String, dynamic> message) async {
    final id = message['id'];
    if (id == null) return null;
    try {
      return {'jsonrpc': '2.0', 'id': id, 'result': await _resultFor(message)};
    } on _UnknownRequest catch (problem) {
      return _error(id, -32601, problem.message);
    }
  }

  Future<Map<String, Object?>> _resultFor(Map<String, dynamic> message) async {
    final params = message['params'] as Map<String, dynamic>? ?? const {};
    switch (message['method']) {
      case 'initialize':
        return {
          'protocolVersion':
              _protocolVersions.contains(params['protocolVersion'])
              ? params['protocolVersion']
              : _protocolVersions.first,
          'capabilities': {'tools': <String, Object?>{}},
          'serverInfo': {'name': serverName, 'version': '1.0.0'},
          'instructions': instructions,
        };
      case 'ping':
        return {};
      case 'tools/list':
        return {'tools': tools.map((tool) => tool.descriptor).toList()};
      case 'tools/call':
        return _callTool(
          params['name'] as String,
          params['arguments'] as Map<String, dynamic>? ?? const {},
        );
    }
    throw _UnknownRequest('Unknown method: ${message['method']}');
  }

  Future<Map<String, Object?>> _callTool(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final tool = tools.where((candidate) => candidate.name == name).firstOrNull;
    if (tool == null) throw _UnknownRequest('Unknown tool: $name');
    McpToolResult result;
    try {
      result = await tool.run(arguments);
    } catch (problem) {
      // Uncaught, it would end the server and every call it is answering.
      result = McpToolResult.text('$problem', isError: true);
    }
    return {'content': result.content, 'isError': result.isError};
  }

  Map<String, dynamic> _error(Object? id, int code, String message) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  };
}
