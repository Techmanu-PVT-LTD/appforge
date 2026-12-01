import 'dart:convert';

import 'package:http/http.dart' as http;

import '../chat/chat_models.dart';
import '../projects/project.dart';
import '../projects/project_store.dart';

class GitHubException implements Exception {
  const GitHubException(this.message);
  final String message;

  @override
  String toString() => message;
}

class GitHubRepo {
  const GitHubRepo(
    this.fullName,
    this.defaultBranch, {
    required this.isPrivate,
  });

  final String fullName;
  final String defaultBranch;
  final bool isPrivate;
}

class CloneResult {
  const CloneResult({required this.files, required this.skipped});

  final int files;

  /// Binary or oversized files that the text-only store cannot hold.
  final int skipped;
}

/// GitHub over its REST API with a personal access token, so cloning and
/// committing work the same on Android and web without a git binary.
class GitHubService {
  GitHubService(this._token, {http.Client? client})
    : _http = client ?? http.Client();

  static const _maxFileBytes = 1024 * 1024;

  final String _token;
  final http.Client _http;

  Future<String> login() async {
    final user = await _get('/user') as Map<String, Object?>;
    return user['login']! as String;
  }

  Future<List<GitHubRepo>> repos() async {
    final list = await _get('/user/repos?per_page=100&sort=updated') as List;
    return [for (final item in list) _repo(item as Map<String, Object?>)];
  }

  Future<GitHubRepo> createRepo(String name, {required bool isPrivate}) async {
    final json = await _send('POST', '/user/repos', {
      'name': name,
      'private': isPrivate,
      'auto_init': true,
      'description': 'Built with AppForge',
    });
    return _repo(json as Map<String, Object?>);
  }

  /// Copies every text file of [repo] into [project].
  Future<CloneResult> clone(
    GitHubRepo repo,
    ProjectStore store,
    Project project,
  ) async {
    final tree = await _get(
      '/repos/${repo.fullName}/git/trees/${repo.defaultBranch}?recursive=1',
    ) as Map<String, Object?>;
    var files = 0;
    var skipped = 0;
    for (final entry in (tree['tree']! as List).cast<Map<String, Object?>>()) {
      if (entry['type'] != 'blob') continue;
      final path = entry['path']! as String;
      if (((entry['size'] as int?) ?? 0) > _maxFileBytes) {
        skipped++;
        continue;
      }
      final blob = await _get(
        '/repos/${repo.fullName}/git/blobs/${entry['sha']}',
      ) as Map<String, Object?>;
      final bytes = base64.decode(
        (blob['content']! as String).replaceAll('\n', ''),
      );
      try {
        await store.writeFile(project, path, utf8.decode(bytes));
        files++;
      } on FormatException {
        skipped++;
      }
    }
    return CloneResult(files: files, skipped: skipped);
  }

  /// Commits [changes] (or, when null, every file) on top of the branch head.
  /// Returns the new commit SHA.
  Future<String> commit({
    required Project project,
    required ProjectStore store,
    required String message,
    List<FileChange>? changes,
  }) async {
    final repo = project.githubRepo!;
    final branch = project.githubBranch;
    final ref = await _get(
      '/repos/$repo/git/ref/heads/$branch',
    ) as Map<String, Object?>;
    final headSha = (ref['object']! as Map<String, Object?>)['sha']! as String;
    final head =
        await _get('/repos/$repo/git/commits/$headSha') as Map<String, Object?>;
    final baseTree = (head['tree']! as Map<String, Object?>)['sha']! as String;

    final entries = <Map<String, Object?>>[];
    final targets =
        changes ??
        [
          for (final path in await store.listFiles(project))
            FileChange(path, ChangeKind.edited),
        ];
    for (final change in targets) {
      final entry = <String, Object?>{
        'path': change.path,
        'mode': '100644',
        'type': 'blob',
      };
      if (change.kind == ChangeKind.deleted) {
        entry['sha'] = null;
      } else {
        final content = await store.readFile(project, change.path);
        if (content == null) continue;
        entry['content'] = content;
      }
      entries.add(entry);
    }
    if (entries.isEmpty) return headSha;

    final tree = await _send('POST', '/repos/$repo/git/trees', {
      'base_tree': baseTree,
      'tree': entries,
    }) as Map<String, Object?>;
    final commit = await _send('POST', '/repos/$repo/git/commits', {
      'message': message,
      'tree': tree['sha'],
      'parents': [headSha],
    }) as Map<String, Object?>;
    await _send('PATCH', '/repos/$repo/git/refs/heads/$branch', {
      'sha': commit['sha'],
    });
    return commit['sha']! as String;
  }

  static GitHubRepo _repo(Map<String, Object?> json) => GitHubRepo(
    json['full_name']! as String,
    (json['default_branch'] as String?) ?? 'main',
    isPrivate: (json['private'] as bool?) ?? false,
  );

  Map<String, String> get _headers => {
    'Authorization': 'Bearer $_token',
    'Accept': 'application/vnd.github+json',
    'X-GitHub-Api-Version': '2022-11-28',
  };

  Future<Object?> _get(String path) async {
    final response = await _http.get(
      Uri.parse('https://api.github.com$path'),
      headers: _headers,
    );
    return _decode(response);
  }

  Future<Object?> _send(String method, String path, Object body) async {
    final request =
        http.Request(method, Uri.parse('https://api.github.com$path'))
          ..headers.addAll({..._headers, 'Content-Type': 'application/json'})
          ..body = jsonEncode(body);
    return _decode(await http.Response.fromStream(await _http.send(request)));
  }

  static Object? _decode(http.Response response) {
    final body = response.body.isEmpty ? null : jsonDecode(response.body);
    if (response.statusCode >= 400) {
      final message = body is Map ? body['message'] : null;
      throw GitHubException(
        response.statusCode == 401
            ? 'GitHub rejected the token. Check it in Settings.'
            : 'GitHub error ${response.statusCode}: ${message ?? 'request failed'}',
      );
    }
    return body;
  }
}
