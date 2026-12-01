import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../projects/project.dart';
import '../projects/project_store.dart';
import '../projects/project_template.dart';
import '../toolchain/linux_runtime.dart';
import '../toolchain/setup_screen.dart';
import '../toolchain/toolchain_cubit.dart';

enum _Phase { idle, building, done, failed }

/// Builds a release APK on the phone with the built-in toolchain, then
/// offers to install it.
class BuildSheet extends StatefulWidget {
  const BuildSheet({super.key, required this.project});

  final Project project;

  static Future<void> show(BuildContext context, Project project) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        isDismissible: true,
        builder: (_) => BuildSheet(project: project),
      );

  @override
  State<BuildSheet> createState() => _BuildSheetState();
}

class _BuildSheetState extends State<BuildSheet> {
  static const _maxLogLines = 300;

  _Phase _phase = _Phase.idle;
  final _log = <String>[];

  String get _apkPath => p.join(
    widget.project.path ?? '',
    'build/app/outputs/flutter-apk/app-release.apk',
  );

  Future<void> _build() async {
    final runtime = context.read<LinuxRuntime>();
    final store = context.read<ProjectStore>();
    setState(() {
      _phase = _Phase.building;
      _log.clear();
    });
    final pubspec = await store.readFile(widget.project, 'pubspec.yaml') ?? '';
    final package =
        RegExp(
          r'^name:\s*(\S+)',
          multiLine: true,
        ).firstMatch(pubspec)?.group(1) ??
        packageName(widget.project.name);
    // The Android folder is generated on the first build. Only arm64 is
    // built: it is the only target AppForge's release compiler supports.
    final script =
        '''
set -eo pipefail
[ -d android ] || flutter create --platforms android --project-name $package .
flutter build apk --release --target-platform android-arm64
''';
    final code = await runtime.run(
      script,
      workdir: await runtime.guestPath(widget.project.path!),
      onLine: (line) {
        if (!mounted) return;
        setState(() {
          _log.add(line);
          if (_log.length > _maxLogLines) _log.removeAt(0);
        });
      },
    );
    if (mounted) {
      setState(() => _phase = code == 0 ? _Phase.done : _Phase.failed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Build ${widget.project.name}',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              ..._body(context, theme),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _body(BuildContext context, ThemeData theme) {
    final toolchain = context.watch<ToolchainCubit>().state;
    if (toolchain.phase == ToolchainPhase.unsupported ||
        !context.read<ProjectStore>().isFileSystem) {
      return const [
        Text(
          'Installable builds are made on Android. On iPhone, use the '
          'Preview button to try your app.',
        ),
      ];
    }
    if (!toolchain.isReady) {
      return [
        const Text(
          'Building needs the build tools on this phone. '
          'It is a one-time download.',
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () {
            Navigator.pop(context);
            SetupScreen.open(context);
          },
          child: const Text('Set up build tools'),
        ),
      ];
    }

    switch (_phase) {
      case _Phase.idle:
        return [
          const Text(
            'Builds a release APK on this phone. It takes a few minutes; '
            'keep AppForge open until it finishes.',
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            icon: const Icon(Icons.rocket_launch_outlined),
            label: const Text('Build APK'),
            onPressed: _build,
          ),
        ];
      case _Phase.building:
        return [
          const LinearProgressIndicator(),
          const SizedBox(height: 12),
          const Text('Building. Keep AppForge open.'),
          const SizedBox(height: 12),
          _Log(lines: _log),
        ];
      case _Phase.done:
        return [
          Row(
            children: [
              Icon(
                Icons.check_circle_outline,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 12),
              const Expanded(child: Text('Your app is built.')),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            icon: const Icon(Icons.install_mobile),
            label: const Text('Install'),
            onPressed: () => context.read<LinuxRuntime>().installApk(_apkPath),
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: _build, child: const Text('Build again')),
        ];
      case _Phase.failed:
        return [
          Text(
            'The build failed.',
            style: TextStyle(color: theme.colorScheme.error),
          ),
          const SizedBox(height: 12),
          _Log(lines: _log),
          const SizedBox(height: 12),
          const Text('Copy the log into the chat and ask the AI to fix it.'),
          const SizedBox(height: 12),
          Row(
            children: [
              OutlinedButton(
                onPressed: () =>
                    Clipboard.setData(ClipboardData(text: _log.join('\n'))),
                child: const Text('Copy log'),
              ),
              const SizedBox(width: 12),
              FilledButton(onPressed: _build, child: const Text('Try again')),
            ],
          ),
        ];
    }
  }
}

class _Log extends StatelessWidget {
  const _Log({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      height: 240,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: SingleChildScrollView(
        reverse: true,
        child: SelectableText(
          lines.isEmpty ? 'Starting...' : lines.join('\n'),
          style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
        ),
      ),
    );
  }
}
