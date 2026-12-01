import 'package:path/path.dart' as p;

import 'project.dart';
import 'project_store_io.dart'
    if (dart.library.js_interop) 'project_store_web.dart'
    as impl;

/// Folders the agent never sees in a listing. They are either generated,
/// private to AppForge, or platform scaffolding the AI rarely needs.
const hiddenDirs = {
  '.appforge',
  '.dart_tool',
  '.git',
  '.idea',
  'build',
  'android',
  'ios',
  'web',
  'linux',
  'macos',
  'windows',
};

/// File access for one storage backend: the device file system on Android,
/// IndexedDB on web.
abstract class ProjectStore {
  static ProjectStore create() => impl.createProjectStore();

  /// Whether projects are plain folders the built-in toolchain can build.
  bool get isFileSystem;

  /// Folder new projects go into when the user did not pick one.
  /// Null when the backend is not a file system.
  Future<String?> defaultRoot();

  /// Relative paths of every file, minus [hiddenDirs].
  Future<List<String>> listFiles(Project project);
  Future<String?> readFile(Project project, String path);
  Future<void> writeFile(Project project, String path, String content);
  Future<void> deleteFile(Project project, String path);

  /// Removes everything the store holds for [project].
  Future<void> deleteProject(Project project);

  static bool isHidden(String relativePath) =>
      hiddenDirs.contains(p.posix.split(relativePath).first);

  /// Normalises an agent-supplied path and rejects escapes from the project.
  static String safePath(String path) {
    final normalized = p.posix.normalize(path.replaceAll('\\', '/'));
    if (normalized.isEmpty ||
        normalized == '.' ||
        p.posix.isAbsolute(normalized) ||
        normalized.startsWith('..')) {
      throw ArgumentError('Path must be inside the project: $path');
    }
    return normalized;
  }
}
