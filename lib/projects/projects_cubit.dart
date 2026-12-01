import 'dart:convert';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'project.dart';
import 'project_store.dart';
import 'project_template.dart';

class ProjectsState {
  const ProjectsState({this.projects = const [], this.currentId});

  final List<Project> projects;
  final String? currentId;

  Project? get current {
    for (final project in projects) {
      if (project.id == currentId) return project;
    }
    return null;
  }
}

/// The list of known projects and which one is open. Persisted in prefs;
/// file contents live in the [ProjectStore].
class ProjectsCubit extends Cubit<ProjectsState> {
  ProjectsCubit(this._prefs, this.store) : super(const ProjectsState()) {
    _load();
  }

  static const _projectsKey = 'projects';
  static const _currentKey = 'current_project';

  final SharedPreferences _prefs;
  final ProjectStore store;

  void _load() {
    final raw = _prefs.getString(_projectsKey);
    final projects = raw == null
        ? <Project>[]
        : [
            for (final item in jsonDecode(raw) as List)
              Project.fromJson((item as Map).cast<String, Object?>()),
          ];
    emit(
      ProjectsState(
        projects: projects,
        currentId: _prefs.getString(_currentKey) ?? projects.firstOrNull?.id,
      ),
    );
  }

  Future<void> _save(ProjectsState next) async {
    emit(next);
    await _prefs.setString(
      _projectsKey,
      jsonEncode([for (final project in next.projects) project.toJson()]),
    );
    final currentId = next.currentId;
    if (currentId == null) {
      await _prefs.remove(_currentKey);
    } else {
      await _prefs.setString(_currentKey, currentId);
    }
  }

  /// Creates an empty project from the template. [parentDir] is only used on
  /// file-system stores; it defaults to the store's default root.
  Future<Project> create(String name, {String? parentDir}) async {
    final project = await _register(name, parentDir: parentDir);
    for (final entry in projectTemplate(name).entries) {
      await store.writeFile(project, entry.key, entry.value);
    }
    return project;
  }

  /// Registers a project without writing any files (used by GitHub clone).
  Future<Project> createEmpty(String name, {String? githubRepo}) =>
      _register(name, githubRepo: githubRepo);

  Future<Project> _register(
    String name, {
    String? parentDir,
    String? githubRepo,
  }) async {
    final id = const Uuid().v4();
    String? path;
    if (store.isFileSystem) {
      final root = parentDir ?? await store.defaultRoot();
      path = p.join(root!, packageName(name));
    }
    final project = Project(
      id: id,
      name: name,
      path: path,
      githubRepo: githubRepo,
    );
    await _save(
      ProjectsState(projects: [...state.projects, project], currentId: id),
    );
    return project;
  }

  /// Opens an existing Flutter project folder the user picked (Android).
  Future<Project> openFolder(String folder) async {
    for (final project in state.projects) {
      if (project.path == folder) {
        await select(project.id);
        return project;
      }
    }
    final project = Project(
      id: const Uuid().v4(),
      name: p.basename(folder),
      path: folder,
    );
    await _save(
      ProjectsState(
        projects: [...state.projects, project],
        currentId: project.id,
      ),
    );
    return project;
  }

  Future<void> select(String id) =>
      _save(ProjectsState(projects: state.projects, currentId: id));

  Future<void> update(Project updated) => _save(
    ProjectsState(
      projects: [
        for (final project in state.projects)
          project.id == updated.id ? updated : project,
      ],
      currentId: state.currentId,
    ),
  );

  /// Forgets the project. On web its files are deleted; on Android only
  /// AppForge's own data is, since the folder belongs to the user.
  Future<void> remove(Project project) async {
    await store.deleteProject(project);
    final remaining = [
      for (final item in state.projects)
        if (item.id != project.id) item,
    ];
    await _save(
      ProjectsState(
        projects: remaining,
        currentId: state.currentId == project.id
            ? remaining.firstOrNull?.id
            : state.currentId,
      ),
    );
  }
}
