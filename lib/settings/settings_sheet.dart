import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../chat/chat_cubit.dart';
import '../core/settings_repository.dart';
import '../git/github_service.dart';
import '../projects/project_store.dart';
import '../projects/projects_cubit.dart';
import '../toolchain/setup_screen.dart';
import '../toolchain/toolchain_cubit.dart';

class SettingsSheet extends StatefulWidget {
  const SettingsSheet({super.key, this.reason});

  /// Why the sheet was opened, shown at the top (e.g. a missing API key).
  final String? reason;

  static Future<void> show(BuildContext context, {String? reason}) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => SettingsSheet(reason: reason),
      );

  @override
  State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  final _apiKey = TextEditingController();
  final _githubToken = TextEditingController();
  final _model = TextEditingController();
  bool _hasApiKey = false;
  String? _githubLogin;
  String? _githubError;
  bool _working = false;

  SettingsRepository get _settings => context.read<SettingsRepository>();

  @override
  void initState() {
    super.initState();
    _model.text = _settings.model;
    _load();
  }

  Future<void> _load() async {
    final key = await _settings.anthropicKey();
    final token = await _settings.githubToken();
    if (!mounted) return;
    setState(() => _hasApiKey = key != null);
    if (token != null) await _checkGitHub(token);
  }

  @override
  void dispose() {
    _apiKey.dispose();
    _githubToken.dispose();
    _model.dispose();
    super.dispose();
  }

  Future<void> _saveApiKey() async {
    await _settings.setAnthropicKey(_apiKey.text);
    _apiKey.clear();
    final key = await _settings.anthropicKey();
    if (mounted) setState(() => _hasApiKey = key != null);
  }

  Future<void> _removeApiKey() async {
    await _settings.setAnthropicKey(null);
    if (mounted) setState(() => _hasApiKey = false);
  }

  Future<void> _saveGitHubToken() async {
    final token = _githubToken.text.trim();
    if (token.isEmpty) return;
    setState(() => _working = true);
    await _checkGitHub(token);
    if (_githubLogin != null) {
      await _settings.setGithubToken(token);
      _githubToken.clear();
    }
    if (mounted) setState(() => _working = false);
  }

  Future<void> _checkGitHub(String token) async {
    try {
      final login = await GitHubService(token).login();
      _setGitHub(login, null);
    } catch (error) {
      _setGitHub(null, '$error');
    }
  }

  void _setGitHub(String? login, String? error) {
    if (!mounted) return;
    setState(() {
      _githubLogin = login;
      _githubError = error;
    });
  }

  Future<void> _disconnectGitHub() async {
    await _settings.setGithubToken(null);
    _setGitHub(null, null);
  }

  Future<void> _createRepo() async {
    final cubit = context.read<ProjectsCubit>();
    final store = context.read<ProjectStore>();
    final messenger = ScaffoldMessenger.of(context);
    final project = cubit.state.current;
    final token = await _settings.githubToken();
    if (project == null || token == null || !mounted) return;
    setState(() => _working = true);
    try {
      final service = GitHubService(token);
      final repo = await service.createRepo(
        project.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-'),
        isPrivate: true,
      );
      final linked = project.copyWith(
        githubRepo: repo.fullName,
        githubBranch: repo.defaultBranch,
      );
      await service.commit(
        project: linked,
        store: store,
        message: 'Initial commit from AppForge',
      );
      await cubit.update(linked);
      messenger.showSnackBar(
        SnackBar(content: Text('Created ${repo.fullName}')),
      );
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('$error')));
    }
    if (mounted) setState(() => _working = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final project = context.select(
      (ProjectsCubit cubit) => cubit.state.current,
    );
    final toolchain = context.watch<ToolchainCubit>().state;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.9,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            children: [
              Text('Settings', style: theme.textTheme.titleLarge),
              if (widget.reason != null) ...[
                const SizedBox(height: 12),
                _Banner(text: widget.reason!),
              ],
              const _Section('Anthropic API key'),
              if (_hasApiKey)
                Row(
                  children: [
                    Icon(
                      Icons.check_circle_outline,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    const Expanded(child: Text('Key saved on this device')),
                    TextButton(
                      onPressed: _removeApiKey,
                      child: const Text('Remove'),
                    ),
                  ],
                )
              else ...[
                TextField(
                  controller: _apiKey,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'sk-ant-...',
                    helperText: 'Create one at console.anthropic.com. It stays on this device.',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _saveApiKey(),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: _saveApiKey,
                    child: const Text('Save key'),
                  ),
                ),
              ],
              const _Section('GitHub'),
              if (_githubLogin != null) ...[
                Row(
                  children: [
                    Icon(
                      Icons.check_circle_outline,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text('Connected as $_githubLogin')),
                    TextButton(
                      onPressed: _disconnectGitHub,
                      child: const Text('Disconnect'),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Save every change to GitHub'),
                  subtitle: const Text(
                    'Commits after each successful AI change',
                  ),
                  value: _settings.autoCommit,
                  onChanged: (value) async {
                    await _settings.setAutoCommit(value);
                    setState(() {});
                  },
                ),
                if (project != null)
                  project.githubRepo != null
                      ? ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.link),
                          title: Text(project.githubRepo!),
                          subtitle: Text('Branch ${project.githubBranch}'),
                        )
                      : OutlinedButton(
                          onPressed: _working ? null : _createRepo,
                          child: Text(
                            'Create a private repo for ${project.name}',
                          ),
                        ),
              ] else ...[
                TextField(
                  controller: _githubToken,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'Personal access token',
                    helperText:
                        'Fine-grained token with Contents: read and write, '
                        'and Administration: write to create repos.',
                    helperMaxLines: 3,
                    errorText: _githubError,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: _working ? null : _saveGitHubToken,
                    child: const Text('Connect'),
                  ),
                ),
              ],
              if (toolchain.phase != ToolchainPhase.unsupported) ...[
                const _Section('Build tools'),
                Row(
                  children: [
                    Icon(
                      toolchain.isReady
                          ? Icons.check_circle_outline
                          : Icons.download_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        toolchain.isReady
                            ? 'Installed. Code is checked and apps are built on this phone.'
                            : 'Not installed. Needed to check code and build APKs.',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () {
                    Navigator.pop(context);
                    SetupScreen.open(context);
                  },
                  child: Text(
                    toolchain.isReady
                        ? 'Check for updates'
                        : 'Set up build tools',
                  ),
                ),
              ],
              const _Section('Advanced'),
              TextField(
                controller: _model,
                decoration: const InputDecoration(
                  labelText: 'Claude model',
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) {
                  final model = value.trim();
                  _settings.setModel(
                    model.isEmpty ? SettingsRepository.defaultModel : model,
                  );
                },
              ),
              if (project != null) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () async {
                    await context.read<ChatCubit>().clear();
                    if (context.mounted) Navigator.pop(context);
                  },
                  child: const Text('Clear this project\'s chat'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 28, bottom: 12),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall
            ?.copyWith(color: Theme.of(context).colorScheme.primary),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline, color: scheme.onSecondaryContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: scheme.onSecondaryContainer),
            ),
          ),
        ],
      ),
    );
  }
}
