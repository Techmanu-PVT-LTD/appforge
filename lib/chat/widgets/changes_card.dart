import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../projects/project_store.dart';
import '../../projects/projects_cubit.dart';
import '../chat_models.dart';

/// Collapsed "Changed N files" summary. Code is only shown when the user
/// opens a file.
class ChangesCard extends StatelessWidget {
  const ChangesCard({super.key, required this.changes});

  final List<FileChange> changes;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final count = changes.length;
    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        leading: Icon(Icons.description_outlined, color: scheme.primary),
        title: Text('Changed $count ${count == 1 ? 'file' : 'files'}'),
        children: [
          for (final change in changes)
            ListTile(
              dense: true,
              leading: Icon(
                _icon(change.kind),
                size: 18,
                color: _color(change.kind, scheme),
              ),
              title: Text(
                change.path,
                style: const TextStyle(fontFamily: 'monospace'),
              ),
              trailing: Text(change.kind.name),
              onTap: change.kind == ChangeKind.deleted
                  ? null
                  : () => _openFile(context, change.path),
            ),
        ],
      ),
    );
  }

  static IconData _icon(ChangeKind kind) => switch (kind) {
    ChangeKind.created => Icons.add_circle_outline,
    ChangeKind.edited => Icons.edit_outlined,
    ChangeKind.deleted => Icons.remove_circle_outline,
  };

  static Color _color(ChangeKind kind, ColorScheme scheme) => switch (kind) {
    ChangeKind.created => scheme.primary,
    ChangeKind.edited => scheme.tertiary,
    ChangeKind.deleted => scheme.error,
  };

  Future<void> _openFile(BuildContext context, String path) async {
    final project = context.read<ProjectsCubit>().state.current;
    if (project == null) return;
    final content = await context.read<ProjectStore>().readFile(project, path);
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        maxChildSize: 0.95,
        builder: (context, controller) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(path, style: Theme.of(context).textTheme.titleMedium),
            ),
            Expanded(
              child: SingleChildScrollView(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                scrollDirection: Axis.vertical,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SelectableText(
                    content ?? 'This file no longer exists.',
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
