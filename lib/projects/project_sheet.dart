import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/settings_repository.dart';
import '../git/github_service.dart';
import '../settings/settings_sheet.dart';
import 'project.dart';
import 'project_store.dart';
import 'projects_cubit.dart';

/// Pick, create, open or clone a project. Also the way into Settings.
class ProjectSheet extends StatelessWidget {
  const ProjectSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const ProjectSheet(),
  );

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProjectsCubit>().state;
    final store = context.read<ProjectStore>();
    final theme = Theme.of(context);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text('Projects', style: theme.textTheme.titleLarge),
            ),
            for (final project in state.projects)
              ListTile(
                contentPadding: const EdgeInsets.only(left: 24, right: 8),
                leading: Icon(
                  project.id == state.currentId
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: project.id == state.currentId
                      ? theme.colorScheme.primary
                      : null,
                ),
                title: Text(project.name),
                subtitle: Text(
                  project.githubRepo ?? project.path ?? 'Saved in this browser',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: 'Remove project',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _confirmRemove(context, project),
                ),
                onTap: () {
                  context.read<ProjectsCubit>().select(project.id);
                  Navigator.pop(context);
                },
              ),
            if (state.projects.isNotEmpty) const Divider(height: 24),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: const Icon(Icons.add),
              title: const Text('New project'),
              onTap: () => _create(context),
            ),
            if (store.isFileSystem)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                leading: const Icon(Icons.folder_open_outlined),
                title: const Text('Open a folder'),
                subtitle: const Text(
                  'An existing Flutter project on this phone',
                ),
                onTap: () => _openFolder(context),
              ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: const Icon(Icons.cloud_download_outlined),
              title: const Text('Clone from GitHub'),
              onTap: () => _clone(context),
            ),
            const Divider(height: 24),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: const Icon(Icons.settings_outlined),
              title: const Text('Settings'),
              onTap: () {
                Navigator.pop(context);
                SettingsSheet.show(context);
              },
            ),
          ],
        ),
      ),
    );
  }

  static Future<bool> _ensureStorage(BuildContext context) async {
    final store = context.read<ProjectStore>();
    if (!store.isFileSystem ||
        Theme.of(context).platform != TargetPlatform.android) {
      return true;
    }
    if (await Permission.manageExternalStorage.request().isGranted) return true;
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'AppForge needs "All files access" to open folders on shared storage.',
          ),
        ),
      );
    }
    return false;
  }

  Future<void> _create(BuildContext context) async {
    final cubit = context.read<ProjectsCubit>();
    final store = context.read<ProjectStore>();
    final result = await showDialog<_NewProject>(
      context: context,
      builder: (_) => _NewProjectDialog(store: store),
    );
    if (result == null || !context.mounted) return;
    if (result.parentDir != null && !await _ensureStorage(context)) return;
    await cubit.create(result.name, parentDir: result.parentDir);
    if (context.mounted) Navigator.pop(context);
  }

  Future<void> _openFolder(BuildContext context) async {
    final cubit = context.read<ProjectsCubit>();
    final store = context.read<ProjectStore>();
    if (!await _ensureStorage(context)) return;
    final folder = await pickFolderPath('Choose a Flutter project');
    if (folder == null || !context.mounted) return;
    final project = await cubit.openFolder(folder);
    final hasPubspec = await store.readFile(project, 'pubspec.yaml') != null;
    if (!context.mounted) return;
    Navigator.pop(context);
    if (!hasPubspec) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No pubspec.yaml in that folder. Ask the AI to set it up as a Flutter app.',
          ),
        ),
      );
    }
  }

  Future<void> _clone(BuildContext context) async {
    final token = await context.read<SettingsRepository>().githubToken();
    if (!context.mounted) return;
    if (token == null) {
      Navigator.pop(context);
      await SettingsSheet.show(
        context,
        reason: 'Add a GitHub token to clone a repository.',
      );
      return;
    }
    final repo = await showDialog<GitHubRepo>(
      context: context,
      builder: (_) => _RepoPicker(service: GitHubService(token)),
    );
    if (repo == null || !context.mounted) return;

    final cubit = context.read<ProjectsCubit>();
    final store = context.read<ProjectStore>();
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    messenger.showSnackBar(SnackBar(content: Text('Cloning ${repo.fullName}')));
    try {
      final project = await cubit.createEmpty(
        repo.fullName.split('/').last,
        githubRepo: repo.fullName,
      );
      await cubit.update(project.copyWith(githubBranch: repo.defaultBranch));
      final result = await GitHubService(token).clone(repo, store, project);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            result.skipped == 0
                ? 'Cloned ${result.files} files.'
                : 'Cloned ${result.files} files. Skipped ${result.skipped} binary or large files.',
          ),
        ),
      );
    } on GitHubException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _confirmRemove(BuildContext context, Project project) async {
    final store = context.read<ProjectStore>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${project.name}?'),
        content: Text(
          store.isFileSystem
              ? 'AppForge forgets this project and its chat. The folder and your files stay on the phone.'
              : 'This deletes the project and its chat from this browser. It cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await context.read<ProjectsCubit>().remove(project);
    }
  }
}

/// Lets the user pick a folder and returns its file-system path, which
/// the build tools need. Storage Access Framework tree URIs on shared storage are
/// mapped back to their `/storage/...` path; other providers return null.
Future<String?> pickFolderPath(String title) async {
  final uri = await FilePicker.pickDirectory(dialogTitle: title);
  if (uri == null) return null;
  if (uri.scheme == 'file') return uri.toFilePath();
  final segments = uri.pathSegments;
  final tree = segments.indexOf('tree');
  if (uri.authority != 'com.android.externalstorage.documents' ||
      tree == -1 ||
      tree + 1 >= segments.length) {
    return null;
  }
  final documentId = segments[tree + 1];
  final colon = documentId.indexOf(':');
  if (colon == -1) return null;
  final volume = documentId.substring(0, colon);
  final relative = documentId.substring(colon + 1);
  final base = volume == 'primary' ? '/storage/emulated/0' : '/storage/$volume';
  return relative.isEmpty ? base : '$base/$relative';
}

class _NewProject {
  const _NewProject(this.name, this.parentDir);
  final String name;
  final String? parentDir;
}

class _NewProjectDialog extends StatefulWidget {
  const _NewProjectDialog({required this.store});

  final ProjectStore store;

  @override
  State<_NewProjectDialog> createState() => _NewProjectDialogState();
}

class _NewProjectDialogState extends State<_NewProjectDialog> {
  final _name = TextEditingController();
  String? _parentDir;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, _NewProject(name, _parentDir));
  }

  Future<void> _chooseLocation() async {
    final folder = await pickFolderPath('Where to create the project');
    if (folder != null) setState(() => _parentDir = folder);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New project'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'App name'),
            onSubmitted: (_) => _submit(),
          ),
          if (widget.store.isFileSystem) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _parentDir ?? 'In the AppForge folder',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                TextButton(
                  onPressed: _chooseLocation,
                  child: const Text('Change'),
                ),
              ],
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ListenableBuilder(
          listenable: _name,
          builder: (context, _) => FilledButton(
            onPressed: _name.text.trim().isEmpty ? null : _submit,
            child: const Text('Create'),
          ),
        ),
      ],
    );
  }
}

class _RepoPicker extends StatefulWidget {
  const _RepoPicker({required this.service});

  final GitHubService service;

  @override
  State<_RepoPicker> createState() => _RepoPickerState();
}

class _RepoPickerState extends State<_RepoPicker> {
  late final Future<List<GitHubRepo>> _repos = widget.service.repos();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Clone a repository'),
      contentPadding: const EdgeInsets.only(top: 16, bottom: 8),
      content: SizedBox(
        width: double.maxFinite,
        height: 400,
        child: FutureBuilder<List<GitHubRepo>>(
          future: _repos,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Text('${snapshot.error}'),
              );
            }
            final repos = snapshot.data;
            if (repos == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (repos.isEmpty) {
              return const Center(child: Text('No repositories found.'));
            }
            return ListView(
              children: [
                for (final repo in repos)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                    leading: Icon(
                      repo.isPrivate ? Icons.lock_outline : Icons.public,
                    ),
                    title: Text(repo.fullName),
                    onTap: () => Navigator.pop(context, repo),
                  ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
