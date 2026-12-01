import 'dart:convert';

import '../chat/chat_models.dart';
import 'agent_tools.dart';
import 'anthropic_client.dart';
import 'code_checker.dart';
import 'system_prompt.dart';

class AgentResult {
  const AgentResult({
    required this.text,
    required this.changes,
    required this.check,
  });

  final String text;
  final List<FileChange> changes;

  /// Last automatic check, or null when nothing changed.
  final CheckResult? check;
}

/// Runs one user request: the tool loop, then the automatic
/// check-and-fix loop (at most [maxFixAttempts] rounds).
class AgentRunner {
  AgentRunner(this._client, this._toolbox);

  static const maxFixAttempts = 3;

  final AnthropicClient _client;
  final AgentToolbox _toolbox;

  Future<AgentResult> run({
    required List<Map<String, Object?>> history,
    required String request,
    required void Function(String text) onText,
    required void Function(String? status) onStatus,
  }) async {
    final messages = [...history];
    if (messages.isNotEmpty && messages.last['role'] == 'user') {
      messages.last = {
        'role': 'user',
        'content': '${messages.last['content']}\n\n$request',
      };
    } else {
      messages.add({'role': 'user', 'content': request});
    }
    final reply = StringBuffer();
    var fixAttempts = 0;

    void appendText(String text) {
      reply.write(text);
      onText(reply.toString());
    }

    while (true) {
      onStatus(null);
      if (reply.isNotEmpty) appendText('\n\n');
      final turn = await _client.stream(
        system: systemPrompt,
        messages: messages,
        tools: agentToolDefinitions,
        onText: appendText,
      );
      messages.add({'role': 'assistant', 'content': turn.content});

      switch (turn.stopReason) {
        case 'refusal':
          throw const AnthropicException('Claude declined this request.');
        case 'max_tokens':
          throw const AnthropicException(
            'The reply was too long and got cut off. Try a smaller request.',
          );
        case 'tool_use':
          messages.add({
            'role': 'user',
            'content': await _runTools(turn, onStatus),
          });
          continue;
      }

      if (!_toolbox.dirty) break;

      onStatus('Checking the code');
      final check = await _toolbox.check();
      if (check.ok || fixAttempts >= maxFixAttempts) break;

      fixAttempts++;
      onStatus('Fixing errors ($fixAttempts of $maxFixAttempts)');
      messages.add({
        'role': 'user',
        'content':
            'Automatic check found problems. Fix them, then briefly '
            'tell me what you fixed.\n\n${check.describe()}',
      });
    }
    onStatus(null);

    return AgentResult(
      text: reply.toString().trim(),
      changes: _toolbox.changes.values.toList(),
      check: _toolbox.changes.isEmpty ? null : _toolbox.lastCheck,
    );
  }

  Future<List<Map<String, Object?>>> _runTools(
    AssistantTurn turn,
    void Function(String? status) onStatus,
  ) async {
    final results = <Map<String, Object?>>[];
    for (final use in turn.toolUses) {
      final id = use['id']! as String;
      final name = use['name']! as String;
      final invalid = turn.invalidToolInputs[id];
      final ToolOutcome outcome;
      if (invalid != null) {
        outcome = ToolOutcome(
          'Tool input was not valid JSON. Send the call again.\n$invalid',
          isError: true,
        );
      } else {
        final input = (use['input'] as Map).cast<String, Object?>();
        onStatus(_statusFor(name, input));
        outcome = await _toolbox.run(name, input);
      }
      results.add({
        'type': 'tool_result',
        'tool_use_id': id,
        'content': outcome.content,
        if (outcome.isError) 'is_error': true,
      });
    }
    return results;
  }

  static String _statusFor(String name, Map<String, Object?> input) {
    final path = input['path'];
    return switch (name) {
      'list_files' => 'Looking at the project',
      'read_file' => 'Reading $path',
      'write_file' => 'Writing $path',
      'delete_file' => 'Deleting $path',
      'run_analyze' => 'Checking the code',
      _ => 'Working',
    };
  }
}

/// Turns stored chat messages into a compact text-only API history.
/// Tool calls are not replayed; the agent can re-read files instead.
List<Map<String, Object?>> apiHistory(List<ChatMessage> messages) {
  final history = <Map<String, Object?>>[];
  for (final message in messages) {
    if (message.isError) continue;
    var text = message.text.trim();
    if (message.changes.isNotEmpty) {
      final files = message.changes
          .map((change) => '${change.kind.name} ${change.path}')
          .join(', ');
      text = '$text\n\n[Files changed: $files]'.trim();
    }
    if (text.isEmpty) continue;
    final role = message.role.name;
    if (history.isNotEmpty && history.last['role'] == role) {
      history.last['content'] = '${history.last['content']}\n\n$text';
    } else {
      history.add({'role': role, 'content': text});
    }
  }
  while (history.isNotEmpty && history.first['role'] != 'user') {
    history.removeAt(0);
  }
  return history;
}

String encodeChat(List<ChatMessage> messages) =>
    jsonEncode([for (final message in messages) message.toJson()]);

List<ChatMessage> decodeChat(String raw) => [
  for (final item in jsonDecode(raw) as List)
    ChatMessage.fromJson((item as Map).cast<String, Object?>()),
];
