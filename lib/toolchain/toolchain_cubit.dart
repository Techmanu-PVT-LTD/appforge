import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'toolchain_installer.dart';
import 'toolchain_manifest.dart';

enum ToolchainPhase {
  checking,

  /// Web/iOS: no local builds.
  unsupported,
  notInstalled,
  installing,
  ready,
  failed,
}

class ToolchainState {
  const ToolchainState({
    this.phase = ToolchainPhase.checking,
    this.step = 0,
    this.progress,
    this.log = const [],
    this.error,
    this.downloadMb,
    this.setupSkipped = false,
  });

  final ToolchainPhase phase;

  /// Index into [ToolchainInstaller.steps] of the step running or failed.
  final int step;
  final double? progress;
  final List<String> log;
  final String? error;
  final int? downloadMb;

  /// The user chose "Set up later" on the first-launch screen.
  final bool setupSkipped;

  bool get isReady => phase == ToolchainPhase.ready;

  ToolchainState copyWith({
    ToolchainPhase? phase,
    int? step,
    double? progress,
    bool clearProgress = false,
    List<String>? log,
    String? error,
    bool clearError = false,
    int? downloadMb,
    bool? setupSkipped,
  }) {
    return ToolchainState(
      phase: phase ?? this.phase,
      step: step ?? this.step,
      progress: clearProgress ? null : (progress ?? this.progress),
      log: log ?? this.log,
      error: clearError ? null : (error ?? this.error),
      downloadMb: downloadMb ?? this.downloadMb,
      setupSkipped: setupSkipped ?? this.setupSkipped,
    );
  }
}

class ToolchainCubit extends Cubit<ToolchainState> {
  ToolchainCubit(this._installer, this._prefs)
    : super(
        ToolchainState(setupSkipped: _prefs.getBool(_skippedKey) ?? false),
      ) {
    check();
  }

  static const _skippedKey = 'toolchain_setup_skipped';
  static const _maxLogLines = 400;

  final ToolchainInstaller _installer;
  final SharedPreferences _prefs;

  Future<void> check() async {
    if (!_installer.runtime.isSupported) {
      emit(state.copyWith(phase: ToolchainPhase.unsupported));
      return;
    }
    final installed = await _installer.isInstalled();
    emit(
      state.copyWith(
        phase: installed ? ToolchainPhase.ready : ToolchainPhase.notInstalled,
      ),
    );
  }

  Future<void> skipSetup() async {
    await _prefs.setBool(_skippedKey, true);
    emit(state.copyWith(setupSkipped: true));
  }

  /// Fetches the latest toolchain description and installs (or updates)
  /// whatever is missing.
  Future<void> install() async {
    if (state.phase == ToolchainPhase.installing) return;
    emit(
      state.copyWith(
        phase: ToolchainPhase.installing,
        step: 0,
        clearProgress: true,
        clearError: true,
        log: const [],
      ),
    );
    try {
      final manifest = await ToolchainManifest.fetchLatest();
      emit(state.copyWith(downloadMb: manifest.downloadMb));
      await _installer.install(
        manifest,
        onStep: (index) =>
            emit(state.copyWith(step: index, clearProgress: true)),
        onProgress: (fraction) => emit(
          fraction == null
              ? state.copyWith(clearProgress: true)
              : state.copyWith(progress: fraction),
        ),
        onLog: _log,
      );
      emit(state.copyWith(phase: ToolchainPhase.ready, clearProgress: true));
    } catch (error) {
      emit(
        state.copyWith(
          phase: ToolchainPhase.failed,
          error: '$error',
          clearProgress: true,
        ),
      );
    }
  }

  void _log(String line) {
    final log = [...state.log, line];
    emit(
      state.copyWith(
        log: log.length > _maxLogLines
            ? log.sublist(log.length - _maxLogLines)
            : log,
      ),
    );
  }
}
