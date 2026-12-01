import 'dart:convert';

import 'package:http/http.dart' as http;

class AnthropicException implements Exception {
  const AnthropicException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  bool get isAuth => statusCode == 401 || statusCode == 403;

  @override
  String toString() => message;
}

/// One finished assistant turn: the content blocks to echo back unchanged,
/// and tool inputs that arrived as invalid JSON (keyed by tool_use id).
class AssistantTurn {
  const AssistantTurn({
    required this.content,
    required this.stopReason,
    required this.invalidToolInputs,
  });

  final List<Map<String, Object?>> content;
  final String? stopReason;
  final Map<String, String> invalidToolInputs;

  Iterable<Map<String, Object?>> get toolUses =>
      content.where((block) => block['type'] == 'tool_use');
}

/// Minimal Messages API client over raw HTTP + SSE (there is no official
/// Dart SDK). The user's own API key is sent straight to Anthropic.
class AnthropicClient {
  AnthropicClient({
    required this.apiKey,
    required this.model,
    http.Client? client,
  }) : _http = client ?? http.Client();

  static final _endpoint = Uri.parse('https://api.anthropic.com/v1/messages');

  final String apiKey;
  final String model;
  final http.Client _http;

  /// Streams one assistant turn. [onText] receives text as it arrives.
  Future<AssistantTurn> stream({
    required String system,
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    required void Function(String text) onText,
  }) async {
    final request = http.Request('POST', _endpoint)
      ..headers.addAll({
        'content-type': 'application/json',
        'x-api-key': apiKey,
        'anthropic-version': '2026-10-21',
        'anthropic-beta': 'server-side-fallback-2026-07-01',
        // Needed on web; the key is the user's own and never leaves their device
        // except to Anthropic.
        'anthropic-dangerous-direct-browser-access': 'true',
      })
      ..body = jsonEncode({
        'model': model,
        'max_tokens': 64000,
        'stream': true,
        'thinking': {'type': 'adaptive'},
        'output_config': {'effort': 'high'},
        'fallbacks': 'default',
        'cache_control': {'type': 'ephemeral'},
        'system': system,
        'tools': tools,
        'messages': messages,
      });

    final http.StreamedResponse response;
    try {
      response = await _http.send(request);
    } on http.ClientException catch (error) {
      throw AnthropicException('Could not reach Claude: ${error.message}');
    }

    if (response.statusCode != 200) {
      final body = await response.stream.bytesToString();
      throw AnthropicException(
        _errorMessage(body) ?? 'Claude returned HTTP ${response.statusCode}.',
        statusCode: response.statusCode,
      );
    }

    final blocks = <int, Map<String, Object?>>{};
    final partialJson = <int, StringBuffer>{};
    final invalid = <String, String>{};
    String? stopReason;

    final lines = response.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter());

    await for (final line in lines) {
      if (!line.startsWith('data:')) continue;
      final event =
          jsonDecode(line.substring(5).trim()) as Map<String, Object?>;
      switch (event['type']) {
        case 'content_block_start':
          final index = event['index']! as int;
          blocks[index] = Map.of(
            event['content_block']! as Map<String, Object?>,
          );
          if (blocks[index]!['type'] == 'tool_use') {
            partialJson[index] = StringBuffer();
          }
        case 'content_block_delta':
          final index = event['index']! as int;
          final block = blocks[index]!;
          final delta = event['delta']! as Map<String, Object?>;
          switch (delta['type']) {
            case 'text_delta':
              final text = delta['text']! as String;
              block['text'] = '${block['text'] ?? ''}$text';
              onText(text);
            case 'input_json_delta':
              partialJson[index]!.write(delta['partial_json']);
            case 'thinking_delta':
              block['thinking'] =
                  '${block['thinking'] ?? ''}${delta['thinking']}';
            case 'signature_delta':
              block['signature'] = delta['signature'];
          }
        case 'content_block_stop':
          final index = event['index']! as int;
          final buffer = partialJson[index];
          if (buffer != null) {
            final block = blocks[index]!;
            final raw = buffer.toString();
            try {
              block['input'] = raw.isEmpty
                  ? <String, Object?>{}
                  : jsonDecode(raw);
            } on FormatException {
              block['input'] = <String, Object?>{};
              invalid[block['id']! as String] = raw;
            }
          }
        case 'message_delta':
          final delta = event['delta'] as Map<String, Object?>?;
          stopReason = delta?['stop_reason'] as String? ?? stopReason;
        case 'error':
          final error = event['error'] as Map<String, Object?>?;
          throw AnthropicException(
            (error?['message'] as String?) ?? 'Claude stream failed.',
          );
      }
    }

    final ordered = blocks.keys.toList()..sort();
    return AssistantTurn(
      content: [for (final index in ordered) blocks[index]!],
      stopReason: stopReason,
      invalidToolInputs: invalid,
    );
  }

  static String? _errorMessage(String body) {
    try {
      final json = jsonDecode(body) as Map<String, Object?>;
      return (json['error'] as Map<String, Object?>?)?['message'] as String?;
    } on FormatException {
      return null;
    }
  }
}
