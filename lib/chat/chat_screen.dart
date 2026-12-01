import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../build/build_sheet.dart';
import '../preview/preview_screen.dart';
import '../projects/project_sheet.dart';
import '../projects/projects_cubit.dart';
import '../settings/settings_sheet.dart';
import 'chat_cubit.dart';
import 'widgets/composer.dart';
import 'widgets/message_tile.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();

  @override
  void initState() {
    super.initState();
    context.read<ChatCubit>().openProject(
      context.read<ProjectsCubit>().state.current,
    );
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _send([String? text]) async {
    final message = text ?? _input.text;
    final project = context.read<ProjectsCubit>().state.current;
    final result = await context.read<ChatCubit>().send(message, project);
    if (!mounted) return;
    switch (result) {
      case SendResult.sent:
        if (text == null) _input.clear();
      case SendResult.needsApiKey:
        if (text != null) _input.text = text;
        await SettingsSheet.show(
          context,
          reason: 'Add your Anthropic API key to start building.',
        );
      case SendResult.needsProject:
        if (text != null) _input.text = text;
        await ProjectSheet.show(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final project = context.select(
      (ProjectsCubit cubit) => cubit.state.current,
    );
    final busy = context.select((ChatCubit cubit) => cubit.state.busy);

    return BlocListener<ProjectsCubit, ProjectsState>(
      listenWhen: (previous, next) =>
          previous.currentId != next.currentId ||
          previous.projects.length != next.projects.length,
      listener: (context, state) =>
          context.read<ChatCubit>().openProject(state.current),
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 16,
          title: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => ProjectSheet.show(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('AppForge'),
                  Text(
                    project?.name ?? 'No project',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            IconButton(
              tooltip: 'Project',
              icon: const Icon(Icons.folder_outlined),
              onPressed: () => ProjectSheet.show(context),
            ),
            IconButton(
              tooltip: 'Preview',
              icon: const Icon(Icons.play_arrow_rounded),
              onPressed: project == null || busy
                  ? null
                  : () => PreviewScreen.open(context, project),
            ),
            IconButton(
              tooltip: 'Build',
              icon: const Icon(Icons.rocket_launch_outlined),
              onPressed: project == null || busy
                  ? null
                  : () => BuildSheet.show(context, project),
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: project == null
                    ? _NoProject(onCreate: () => ProjectSheet.show(context))
                    : _Messages(onSuggestion: _send),
              ),
              Composer(controller: _input, busy: busy, onSend: _send),
            ],
          ),
        ),
      ),
    );
  }
}

class _Messages extends StatelessWidget {
  const _Messages({required this.onSuggestion});

  final ValueChanged<String> onSuggestion;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ChatCubit>().state;
    if (state.messages.isEmpty && !state.busy) {
      return _EmptyChat(onSuggestion: onSuggestion);
    }
    final items = [
      ...state.messages.map((message) => MessageTile(message: message)),
      if (state.busy)
        StreamingTile(text: state.draft ?? '', status: state.status),
    ].reversed.toList();

    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      itemCount: items.length,
      itemBuilder: (context, index) => items[index],
    );
  }
}

class _EmptyChat extends StatelessWidget {
  const _EmptyChat({required this.onSuggestion});

  final ValueChanged<String> onSuggestion;

  static const _suggestions = [
    'A habit tracker with daily check-ins',
    'A tip calculator that splits the bill',
    'A recipe list with a details page',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'What do you want to build?',
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              'Describe your app and I will build it.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final suggestion in _suggestions)
                  ActionChip(
                    label: Text(suggestion),
                    onPressed: () => onSuggestion(suggestion),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _NoProject extends StatelessWidget {
  const _NoProject({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.folder_open_outlined,
              size: 48,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text('Start a project', style: theme.textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text(
              'Each app you build lives in its own project.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton(onPressed: onCreate, child: const Text('New project')),
          ],
        ),
      ),
    );
  }
}
