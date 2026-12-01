import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import 'toolchain_cubit.dart';
import 'toolchain_installer.dart';

/// First-launch screen that downloads the Flutter toolchain onto the phone.
/// Also opened from Settings and the Build sheet.
class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key, this.onDone});

  /// Called when setup finishes or is skipped. When null the screen pops.
  final VoidCallback? onDone;

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => const SetupScreen(),
    ),
  );

  void _finish(BuildContext context) {
    if (onDone != null) {
      onDone!();
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ToolchainCubit>().state;
    final cubit = context.read<ToolchainCubit>();
    final theme = Theme.of(context);
    final installing = state.phase == ToolchainPhase.installing;

    return PopScope(
      canPop: !installing,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Build tools'),
          automaticallyImplyLeading: onDone == null && !installing,
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                  children: [
                    Text(
                      state.isReady
                          ? 'Your phone can build apps'
                          : 'Download the build tools',
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      state.isReady
                          ? 'Flutter, Java and the Android SDK are installed. '
                                'AppForge checks your code and builds installable apps on this phone.'
                          : 'AppForge installs Flutter, Java and the Android SDK on this phone '
                                'so it can check your code and build real, installable apps. '
                                'This is a one-time download of about '
                                '${((state.downloadMb ?? 2500) / 1000).toStringAsFixed(1)} GB. '
                                'Use Wi-Fi and keep AppForge open until it finishes.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 24),
                    for (var i = 0; i < ToolchainInstaller.steps.length; i++)
                      _StepTile(
                        step: ToolchainInstaller.steps[i],
                        status: _statusFor(state, i),
                        progress: state.step == i ? state.progress : null,
                      ),
                    if (state.phase == ToolchainPhase.failed) ...[
                      const SizedBox(height: 16),
                      Text(
                        state.error ?? 'Setup failed.',
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ],
                    if (state.log.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      _LogPanel(lines: state.log),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                child: _Actions(
                  state: state,
                  onInstall: cubit.install,
                  onSkip: () async {
                    await cubit.skipSetup();
                    if (context.mounted) _finish(context);
                  },
                  onDone: () => _finish(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static _StepStatus _statusFor(ToolchainState state, int index) {
    if (state.isReady) return _StepStatus.done;
    if (state.phase == ToolchainPhase.installing) {
      if (index < state.step) return _StepStatus.done;
      if (index == state.step) return _StepStatus.running;
    }
    if (state.phase == ToolchainPhase.failed) {
      if (index < state.step) return _StepStatus.done;
      if (index == state.step) return _StepStatus.failed;
    }
    return _StepStatus.pending;
  }
}

class _Actions extends StatelessWidget {
  const _Actions({
    required this.state,
    required this.onInstall,
    required this.onSkip,
    required this.onDone,
  });

  final ToolchainState state;
  final VoidCallback onInstall;
  final VoidCallback onSkip;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    switch (state.phase) {
      case ToolchainPhase.ready:
        return SizedBox(
          width: double.infinity,
          child: FilledButton(onPressed: onDone, child: const Text('Done')),
        );
      case ToolchainPhase.installing:
        return const SizedBox(
          width: double.infinity,
          child: FilledButton(onPressed: null, child: Text('Installing')),
        );
      case ToolchainPhase.checking:
      case ToolchainPhase.unsupported:
      case ToolchainPhase.notInstalled:
      case ToolchainPhase.failed:
        return Column(
          children: [
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: state.phase == ToolchainPhase.checking
                    ? null
                    : onInstall,
                child: Text(
                  state.phase == ToolchainPhase.failed
                      ? 'Try again'
                      : 'Download and install',
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: onSkip,
                child: const Text('Set up later'),
              ),
            ),
          ],
        );
    }
  }
}

enum _StepStatus { pending, running, done, failed }

class _StepTile extends StatelessWidget {
  const _StepTile({required this.step, required this.status, this.progress});

  final ToolchainStep step;
  final _StepStatus status;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final Widget leading = switch (status) {
      _StepStatus.done => Icon(Icons.check_circle, color: scheme.primary),
      _StepStatus.failed => Icon(Icons.error_outline, color: scheme.error),
      _StepStatus.running => const SizedBox.square(
        dimension: 22,
        child: Padding(
          padding: EdgeInsets.all(2),
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
      ),
      _StepStatus.pending => Icon(
        Icons.radio_button_unchecked,
        color: scheme.outline,
      ),
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 24, child: leading),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(step.title, style: theme.textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(
                  step.detail,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (status == _StepStatus.running) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: progress),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LogPanel extends StatelessWidget {
  const _LogPanel({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = lines.join('\n');
    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        title: const Text('Details'),
        subtitle: Text(
          lines.last,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall,
        ),
        children: [
          Container(
            height: 240,
            width: double.infinity,
            color: theme.colorScheme.surfaceContainerHighest,
            padding: const EdgeInsets.all(12),
            child: SingleChildScrollView(
              reverse: true,
              child: SelectableText(
                text,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('Copy'),
              onPressed: () => Clipboard.setData(ClipboardData(text: text)),
            ),
          ),
        ],
      ),
    );
  }
}
