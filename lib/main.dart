import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'agent/code_checker.dart';
import 'chat/chat_cubit.dart';
import 'chat/chat_screen.dart';
import 'core/settings_repository.dart';
import 'projects/project_store.dart';
import 'projects/projects_cubit.dart';
import 'toolchain/linux_runtime.dart';
import 'toolchain/setup_screen.dart';
import 'toolchain/toolchain_cubit.dart';
import 'toolchain/toolchain_installer.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final settings = SettingsRepository(prefs);
  final store = ProjectStore.create();
  final runtime = LinuxRuntime();
  final installer = ToolchainInstaller(runtime);
  final checker = CodeChecker(store, installer);

  runApp(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider.value(value: settings),
        RepositoryProvider.value(value: store),
        RepositoryProvider.value(value: runtime),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider(create: (_) => ToolchainCubit(installer, prefs)),
          BlocProvider(create: (_) => ProjectsCubit(prefs, store)),
          BlocProvider(create: (_) => ChatCubit(settings, store, checker)),
        ],
        child: const AppForge(),
      ),
    ),
  );
}

class AppForge extends StatelessWidget {
  const AppForge({super.key});

  static const _seed = Color(0xFF4F46E5);

  ThemeData _theme(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: brightness,
    );
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      bottomSheetTheme: const BottomSheetThemeData(showDragHandle: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AppForge',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      home: const _Home(),
    );
  }
}

/// Shows the build-tools setup on first launch (Android), then the chat.
class _Home extends StatefulWidget {
  const _Home();

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  bool _setupClosed = false;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ToolchainCubit>().state;
    if (state.phase == ToolchainPhase.checking) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final needsSetup =
        state.phase != ToolchainPhase.unsupported &&
        !state.setupSkipped &&
        !_setupClosed &&
        (state.phase != ToolchainPhase.ready ||
            // After a fresh install, stay until the user taps Done.
            state.log.isNotEmpty);
    if (needsSetup) {
      return SetupScreen(onDone: () => setState(() => _setupClosed = true));
    }
    return const ChatScreen();
  }
}
