import 'package:dart_eval/dart_eval.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_eval/flutter_eval.dart';

import '../projects/project.dart';
import '../projects/project_store.dart';
import '../toolchain/toolchain_installer.dart';

class CheckResult {
  const CheckResult({
    required this.analyzerErrors,
    required this.previewError,
    required this.analyzerRan,
  });

  /// Errors from a real `dart analyze` (Android with the toolchain installed).
  final List<String> analyzerErrors;

  /// Why the code cannot run in the on-device preview, or null if it can.
  final String? previewError;
  final bool analyzerRan;

  /// Errors the agent must fix before the result is shown. With a real
  /// analyzer, preview limitations are reported but not forced; without one,
  /// the preview compiler is the only check, so its errors block.
  List<String> get blocking => analyzerRan ? analyzerErrors : [?previewError];

  bool get ok => blocking.isEmpty;

  String describe() {
    final buffer = StringBuffer();
    if (analyzerRan) {
      buffer.writeln(
        analyzerErrors.isEmpty
            ? 'dart analyze: no errors.'
            : 'dart analyze errors:\n${analyzerErrors.join('\n')}',
      );
    } else {
      buffer.writeln('dart analyze is not available on this device.');
    }
    buffer.writeln(
      previewError == null
          ? 'Preview: the app compiles in the preview runtime.'
          : 'Preview runtime cannot run this code: $previewError',
    );
    return buffer.toString().trim();
  }
}

/// Checks a project with the on-device preview compiler and, once the
/// built-in toolchain is installed, a real `dart analyze`.
class CodeChecker {
  CodeChecker(this._store, this._toolchain);

  final ProjectStore _store;
  final ToolchainInstaller _toolchain;

  Future<CheckResult> check(Project project) async {
    final previewError = await _previewCompile(project);
    final path = project.path;

    if (!_store.isFileSystem ||
        path == null ||
        !await _toolchain.isInstalled()) {
      return CheckResult(
        analyzerErrors: const [],
        previewError: previewError,
        analyzerRan: false,
      );
    }
    final runtime = _toolchain.runtime;
    final result = await runtime.capture(
      'flutter pub get > /dev/null 2>&1; dart analyze --format=machine 2>&1',
      workdir: await runtime.guestPath(path),
    );
    return CheckResult(
      analyzerErrors: _parseMachineOutput(result.output),
      previewError: previewError,
      analyzerRan: true,
    );
  }

  /// Machine format: SEVERITY|TYPE|CODE|FILE|LINE|COLUMN|LENGTH|MESSAGE
  static List<String> _parseMachineOutput(String output) {
    final errors = <String>[];
    for (final line in output.split('\n')) {
      final parts = line.split('|');
      if (parts.length < 8 || parts[0] != 'ERROR') continue;
      final file = parts[3].replaceAll(RegExp(r'^.*?/lib/'), 'lib/');
      errors.add('$file:${parts[4]}:${parts[5]} ${parts.sublist(7).join('|')}');
    }
    return errors;
  }

  Future<String?> _previewCompile(Project project) async {
    final packages = await previewPackages(_store, project);
    return compute(_compileError, packages);
  }
}

/// Source files under `lib/`, shaped the way flutter_eval expects:
/// `{packageName: {pathInsideLib: source}}`.
Future<Map<String, Map<String, String>>> previewPackages(
  ProjectStore store,
  Project project,
) async {
  final files = <String, String>{};
  for (final path in await store.listFiles(project)) {
    if (!path.startsWith('lib/') || !path.endsWith('.dart')) continue;
    final source = await store.readFile(project, path);
    if (source != null) files[path.substring(4)] = source;
  }
  final pubspec = await store.readFile(project, 'pubspec.yaml') ?? '';
  final name = RegExp(
    r'^name:\s*(\S+)',
    multiLine: true,
  ).firstMatch(pubspec)?.group(1);
  return {name ?? 'app': files};
}

String? _compileError(Map<String, Map<String, String>> packages) {
  try {
    (Compiler()..addPlugin(flutterEvalPlugin)).compile(packages);
    return null;
  } catch (error) {
    return error.toString();
  }
}
