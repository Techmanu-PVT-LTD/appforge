import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_eval/flutter_eval.dart';

import '../agent/code_checker.dart';
import '../projects/project.dart';
import '../projects/project_store.dart';

/// Runs the project's `lib/` in the flutter_eval interpreter.
class PreviewScreen extends StatefulWidget {
  const PreviewScreen({super.key, required this.project});

  final Project project;

  static Future<void> open(BuildContext context, Project project) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => PreviewScreen(project: project),
        ),
      );

  @override
  State<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends State<PreviewScreen> {
  late Future<Map<String, Map<String, String>>> _packages = _load();

  Future<Map<String, Map<String, String>>> _load() =>
      previewPackages(context.read<ProjectStore>(), widget.project);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Preview'),
        actions: [
          IconButton(
            tooltip: 'Reload',
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() => _packages = _load()),
          ),
        ],
      ),
      body: FutureBuilder<Map<String, Map<String, String>>>(
        future: _packages,
        builder: (context, snapshot) {
          final packages = snapshot.data;
          if (packages == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final package = packages.keys.first;
          if (!packages[package]!.containsKey('main.dart')) {
            return const _PreviewMessage(
              title: 'Nothing to preview yet',
              body: 'This project has no lib/main.dart. Ask the AI to build the app first.',
            );
          }
          return ClipRect(
            child: CompilerWidget(
              packages: packages,
              library: 'package:$package/main.dart',
              function: 'MyApp.',
              onError: (context, error, stackTrace) => _PreviewMessage(
                title: 'This part needs a full build',
                body:
                    'The instant preview cannot run this code. '
                    'Use the Build button to test it, or ask the AI to keep it preview-friendly.\n\n$error',
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PreviewMessage extends StatelessWidget {
  const _PreviewMessage({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.visibility_off_outlined,
              size: 40,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              body,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
