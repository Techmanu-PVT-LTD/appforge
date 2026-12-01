import 'package:idb_shim/idb_browser.dart';

import 'project.dart';
import 'project_store.dart';

ProjectStore createProjectStore() => WebProjectStore();

/// Projects live in IndexedDB, one record per file keyed `projectId/path`.
class WebProjectStore implements ProjectStore {
  static const _dbName = 'appforge';
  static const _storeName = 'files';

  Future<Database>? _db;

  Future<Database> get _database => _db ??= idbFactoryBrowser.open(
    _dbName,
    version: 1,
    onUpgradeNeeded: (event) {
      event.database.createObjectStore(_storeName);
    },
  );

  Future<ObjectStore> _store(String mode) async {
    final db = await _database;
    return db.transaction(_storeName, mode).objectStore(_storeName);
  }

  String _key(Project project, String path) =>
      '${project.id}/${ProjectStore.safePath(path)}';

  @override
  bool get isFileSystem => false;

  @override
  Future<String?> defaultRoot() async => null;

  Future<List<String>> _allPaths(Project project) async {
    final store = await _store(idbModeReadOnly);
    final prefix = '${project.id}/';
    final keys = await store.getAllKeys(KeyRange.bound(prefix, '$prefix￿'));
    return [for (final key in keys) (key as String).substring(prefix.length)];
  }

  @override
  Future<List<String>> listFiles(Project project) async {
    final paths = await _allPaths(project);
    return paths.where((path) => !ProjectStore.isHidden(path)).toList()..sort();
  }

  @override
  Future<String?> readFile(Project project, String path) async {
    final store = await _store(idbModeReadOnly);
    return await store.getObject(_key(project, path)) as String?;
  }

  @override
  Future<void> writeFile(Project project, String path, String content) async {
    final store = await _store(idbModeReadWrite);
    await store.put(content, _key(project, path));
  }

  @override
  Future<void> deleteFile(Project project, String path) async {
    final store = await _store(idbModeReadWrite);
    await store.delete(_key(project, path));
  }

  @override
  Future<void> deleteProject(Project project) async {
    final paths = await _allPaths(project);
    final store = await _store(idbModeReadWrite);
    for (final path in paths) {
      await store.delete('${project.id}/$path');
    }
  }
}
