import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'project.dart';
import 'project_store.dart';

ProjectStore createProjectStore() => IoProjectStore();

/// Projects are ordinary folders. On Android they default to the app's own
/// storage, which the built-in Linux runtime mounts at /projects.
class IoProjectStore implements ProjectStore {
  @override
  bool get isFileSystem => true;

  @override
  Future<String?> defaultRoot() async {
    if (Platform.isAndroid) {
      // Same folder as RuntimePaths.projects (Context.getFilesDir()/projects).
      final files = await getApplicationSupportDirectory();
      return p.join(files.path, 'projects');
    }
    final docs = await getApplicationDocumentsDirectory();
    return p.join(docs.path, 'AppForge');
  }

  Directory _root(Project project) => Directory(project.path!);

  File _file(Project project, String path) =>
      File(p.join(project.path!, ProjectStore.safePath(path)));

  @override
  Future<List<String>> listFiles(Project project) async {
    final root = _root(project);
    if (!await root.exists()) return [];
    final files = <String>[];
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final relative = p
          .relative(entity.path, from: root.path)
          .replaceAll('\\', '/');
      if (!ProjectStore.isHidden(relative)) files.add(relative);
    }
    files.sort();
    return files;
  }

  @override
  Future<String?> readFile(Project project, String path) async {
    final file = _file(project, path);
    return await file.exists() ? file.readAsString() : null;
  }

  @override
  Future<void> writeFile(Project project, String path, String content) async {
    final file = _file(project, path);
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
  }

  @override
  Future<void> deleteFile(Project project, String path) async {
    final file = _file(project, path);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<void> deleteProject(Project project) async {
    // Only AppForge's private data is removed: the folder belongs to the user.
    final meta = Directory(p.join(project.path!, '.appforge'));
    if (await meta.exists()) await meta.delete(recursive: true);
  }
}
