import '../chat/chat_models.dart';
import '../projects/project.dart';
import '../projects/project_store.dart';
import 'code_checker.dart';

Map<String, Object?> _tool(
  String name,
  String description,
  Map<String, Object?> properties,
  List<String> required,
) => {
  'name': name,
  'description': description,
  'eager_input_streaming': true,
  'input_schema': {
    'type': 'object',
    'properties': properties,
    'required': required,
    'additionalProperties': false,
  },
};

const _path = {
  'type': 'string',
  'description': 'Path relative to the project root, e.g. lib/main.dart',
};

final agentToolDefinitions = [
  _tool(
    'list_files',
    'List every file in the project. Generated folders and platform folders '
        '(android, ios, web, build) are left out, but you can still read and '
        'write files in them by path.',
    {},
    [],
  ),
  _tool('read_file', 'Read a file as text.', {'path': _path}, ['path']),
  _tool(
    'write_file',
    'Create or overwrite a file with the complete new contents.',
    {
      'path': _path,
      'content': {'type': 'string', 'description': 'Full file contents.'},
    },
    ['path', 'content'],
  ),
  _tool('delete_file', 'Delete a file.', {'path': _path}, ['path']),
  _tool(
    'run_analyze',
    'Check the project: runs dart analyze when available and the preview '
        'compiler. Returns the errors found.',
    {},
    [],
  ),
];

class ToolOutcome {
  const ToolOutcome(this.content, {this.isError = false});

  final String content;
  final bool isError;
}

/// Executes the agent's tool calls against one project and records which
/// files changed in this turn.
class AgentToolbox {
  AgentToolbox(this._store, this._checker, this.project);

  final ProjectStore _store;
  final CodeChecker _checker;
  final Project project;

  /// Path -> change, in first-touched order.
  final changes = <String, FileChange>{};

  /// True when files changed after the last successful check.
  bool dirty = false;
  CheckResult? lastCheck;

  Future<ToolOutcome> run(String name, Map<String, Object?> input) async {
    try {
      switch (name) {
        case 'list_files':
          final files = await _store.listFiles(project);
          return ToolOutcome(files.isEmpty ? '(no files)' : files.join('\n'));
        case 'read_file':
          final path = ProjectStore.safePath(_string(input, 'path'));
          final content = await _store.readFile(project, path);
          return content == null
              ? ToolOutcome('File not found: $path', isError: true)
              : ToolOutcome(content);
        case 'write_file':
          final path = ProjectStore.safePath(_string(input, 'path'));
          final content = _string(input, 'content');
          final existed = await _store.readFile(project, path) != null;
          await _store.writeFile(project, path, content);
          _record(path, existed ? ChangeKind.edited : ChangeKind.created);
          return ToolOutcome('Wrote $path (${content.length} characters).');
        case 'delete_file':
          final path = ProjectStore.safePath(_string(input, 'path'));
          if (await _store.readFile(project, path) == null) {
            return ToolOutcome('File not found: $path', isError: true);
          }
          await _store.deleteFile(project, path);
          _record(path, ChangeKind.deleted);
          return ToolOutcome('Deleted $path.');
        case 'run_analyze':
          final result = await check();
          return ToolOutcome(result.describe(), isError: !result.ok);
        default:
          return ToolOutcome('Unknown tool: $name', isError: true);
      }
    } on ArgumentError catch (error) {
      return ToolOutcome('${error.message}', isError: true);
    } catch (error) {
      return ToolOutcome('Tool failed: $error', isError: true);
    }
  }

  Future<CheckResult> check() async {
    final result = await _checker.check(project);
    lastCheck = result;
    if (result.ok) dirty = false;
    return result;
  }

  void _record(String path, ChangeKind kind) {
    dirty = true;
    final previous = changes[path];
    if (previous == null) {
      changes[path] = FileChange(path, kind);
    } else if (previous.kind == ChangeKind.created &&
        kind == ChangeKind.deleted) {
      changes.remove(path);
    } else if (previous.kind == ChangeKind.created) {
      // Still new from the user's point of view.
    } else {
      changes[path] = FileChange(path, kind);
    }
  }

  static String _string(Map<String, Object?> input, String key) {
    final value = input[key];
    if (value is! String) {
      throw ArgumentError('"$key" must be a string.');
    }
    return value;
  }
}
