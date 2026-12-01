import 'package:flutter_bloc/flutter_bloc.dart';

import '../agent/agent_runner.dart';
import '../agent/agent_tools.dart';
import '../agent/anthropic_client.dart';
import '../agent/code_checker.dart';
import '../core/settings_repository.dart';
import '../git/github_service.dart';
import 'chat_models.dart';
import '../projects/project.dart';
import '../projects/project_store.dart';

class ChatState {
  const ChatState({
    this.messages = const [],
    this.busy = false,
    this.status,
    this.draft,
  });

  final List<ChatMessage> messages;
  final bool busy;

  /// What the agent is doing right now, e.g. "Writing lib/main.dart".
  final String? status;

  /// The assistant reply while it streams in.
  final String? draft;
}

enum SendResult { sent, needsApiKey, needsProject }

class ChatCubit extends Cubit<ChatState> {
  ChatCubit(this._settings, this._store, this._checker)
    : super(const ChatState());

  static const _chatPath = '.appforge/chat.json';

  final SettingsRepository _settings;
  final ProjectStore _store;
  final CodeChecker _checker;

  Project? _project;

  Future<void> openProject(Project? project) async {
    _project = project;
    if (project == null) {
      emit(const ChatState());
      return;
    }
    final raw = await _store.readFile(project, _chatPath);
    if (_project?.id != project.id) return;
    emit(ChatState(messages: raw == null ? const [] : decodeChat(raw)));
  }

  Future<SendResult> send(String text, Project? project) async {
    final request = text.trim();
    if (request.isEmpty || state.busy) return SendResult.sent;
    if (project == null) return SendResult.needsProject;
    final apiKey = await _settings.anthropicKey();
    if (apiKey == null) return SendResult.needsApiKey;
    _project = project;

    final history = apiHistory(state.messages);
    final messages = [
      ...state.messages,
      ChatMessage(role: ChatRole.user, text: request),
    ];
    emit(ChatState(messages: messages, busy: true, draft: ''));

    final toolbox = AgentToolbox(_store, _checker, project);
    final runner = AgentRunner(
      AnthropicClient(apiKey: apiKey, model: _settings.model),
      toolbox,
    );

    ChatMessage reply;
    try {
      final result = await runner.run(
        history: history,
        request: request,
        onText: (draft) => _update(draft: draft),
        onStatus: (status) =>
            _update(status: status, clearStatus: status == null),
      );
      reply = ChatMessage(
        role: ChatRole.assistant,
        text: result.text,
        changes: result.changes,
        note: _noteFor(result),
      );
      if (result.changes.isNotEmpty && (result.check?.ok ?? true)) {
        final gitNote = await _autoCommit(project, request, result);
        if (gitNote != null) {
          reply = reply.copyWith(
            note: [reply.note, gitNote].whereType<String>().join('\n'),
          );
        }
      }
    } on AnthropicException catch (error) {
      reply = ChatMessage(
        role: ChatRole.assistant,
        text: error.isAuth
            ? 'Your Anthropic API key was rejected. Check it in Settings.'
            : error.message,
        changes: toolbox.changes.values.toList(),
        isError: true,
      );
    } catch (error) {
      reply = ChatMessage(
        role: ChatRole.assistant,
        text: 'Something went wrong: $error',
        changes: toolbox.changes.values.toList(),
        isError: true,
      );
    }

    final finished = [...messages, reply];
    if (_project?.id == project.id) {
      emit(ChatState(messages: finished));
    }
    await _store.writeFile(project, _chatPath, encodeChat(finished));
    return SendResult.sent;
  }

  Future<void> clear() async {
    final project = _project;
    if (project == null || state.busy) return;
    emit(const ChatState());
    await _store.deleteFile(project, _chatPath);
  }

  void _update({String? draft, String? status, bool clearStatus = false}) {
    if (!state.busy) return;
    emit(
      ChatState(
        messages: state.messages,
        busy: true,
        draft: draft ?? state.draft,
        status: clearStatus ? null : (status ?? state.status),
      ),
    );
  }

  static String? _noteFor(AgentResult result) {
    final check = result.check;
    if (check == null) return null;
    if (!check.ok) {
      return 'Some errors are still left after ${AgentRunner.maxFixAttempts} '
          'fix attempts. Ask me to try again.';
    }
    if (check.previewError != null) {
      return 'This version needs a full build to test: the instant preview '
          'cannot run all of it.';
    }
    return null;
  }

  Future<String?> _autoCommit(
    Project project,
    String request,
    AgentResult result,
  ) async {
    if (project.githubRepo == null || !_settings.autoCommit) return null;
    final token = await _settings.githubToken();
    if (token == null) return null;
    final summary = request.split('\n').first;
    final message = summary.length > 72
        ? '${summary.substring(0, 69)}...'
        : summary;
    try {
      await GitHubService(token).commit(
        project: project,
        store: _store,
        message: message,
        changes: result.changes,
      );
      return 'Saved to GitHub.';
    } on GitHubException catch (error) {
      return 'Could not save to GitHub: ${error.message}';
    } catch (error) {
      return 'Could not save to GitHub: $error';
    }
  }
}
