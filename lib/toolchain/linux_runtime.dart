import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

class CommandResult {
  const CommandResult({required this.exitCode, required this.output});

  final int exitCode;
  final String output;

  bool get ok => exitCode == 0;
}

/// Where the runtime lives on the device.
class RuntimePaths {
  const RuntimePaths({
    required this.nativeLibraryDir,
    required this.filesDir,
    required this.cacheDir,
  });

  final String nativeLibraryDir;
  final String filesDir;
  final String cacheDir;

  String get proot => p.join(nativeLibraryDir, 'libproot.so');
  String get rootfs => p.join(filesDir, 'rootfs');
  String get projects => p.join(filesDir, 'projects');
  String get markers => p.join(filesDir, 'toolchain');
  String get tmp => p.join(cacheDir, 'proot-tmp');
}

/// An Ubuntu ARM64 user space run through proot, which AppForge ships in its
/// native library folder (Android 10+ only lets apps execute files there).
/// The Flutter toolchain is installed inside it by the toolchain installer.
class LinuxRuntime {
  static const _channel = MethodChannel('appforge/system');

  /// Paths inside the Linux environment.
  static const flutterHome = '/opt/flutter';
  static const androidHome = '/opt/android-sdk';
  static const projectsMount = '/projects';

  RuntimePaths? _paths;

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<RuntimePaths> paths() async {
    final cached = _paths;
    if (cached != null) return cached;
    final map = (await _channel.invokeMapMethod<String, String>('paths'))!;
    return _paths = RuntimePaths(
      nativeLibraryDir: map['nativeLibraryDir']!,
      filesDir: map['filesDir']!,
      cacheDir: map['cacheDir']!,
    );
  }

  /// Whether this APK was built with the proot binaries in jniLibs.
  Future<bool> hasProot() async => File((await paths()).proot).exists();

  /// Maps a host folder to the path the Linux environment sees.
  Future<String> guestPath(String hostPath) async {
    final projects = (await paths()).projects;
    if (p.isWithin(projects, hostPath) || p.equals(projects, hostPath)) {
      return p.posix.join(
        projectsMount,
        p.relative(hostPath, from: projects).replaceAll('\\', '/'),
      );
    }
    return hostPath;
  }

  /// Runs [script] in a login bash inside the Linux environment, streaming
  /// combined stdout and stderr lines to [onLine]. Returns the exit code.
  Future<int> run(
    String script, {
    String? workdir,
    void Function(String line)? onLine,
  }) async {
    final paths = await this.paths();
    await Directory(paths.tmp).create(recursive: true);
    await Directory(paths.projects).create(recursive: true);

    final args = [
      '--kill-on-exit',
      '--link2symlink',
      '-0',
      '-r',
      paths.rootfs,
      '-b',
      '/dev',
      '-b',
      '/proc',
      '-b',
      '/sys',
      '-b',
      '/proc/self/fd:/dev/fd',
      '-b',
      '${p.join(paths.rootfs, 'tmp')}:/dev/shm',
      '-b',
      '${paths.projects}:$projectsMount',
      if (await Directory('/storage').exists()) ...['-b', '/storage'],
      '-w',
      workdir ?? '/root',
      '/usr/bin/env',
      '-i',
      'HOME=/root',
      'USER=root',
      'LANG=C.UTF-8',
      'TERM=dumb',
      'TMPDIR=/tmp',
      'PATH=$flutterHome/bin:$androidHome/cmdline-tools/latest/bin:'
          '/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin',
      'ANDROID_HOME=$androidHome',
      'ANDROID_SDK_ROOT=$androidHome',
      'JAVA_HOME=/usr/lib/jvm/java-17-openjdk-arm64',
      'GRADLE_OPTS=-Dorg.gradle.daemon=false',
      'FLUTTER_SUPPRESS_ANALYTICS=true',
      'PUB_ENVIRONMENT=appforge',
      'DEBIAN_FRONTEND=noninteractive',
      '/bin/bash',
      '-lc',
      script,
    ];

    final process = await Process.start(
      paths.proot,
      args,
      environment: {
        'PROOT_TMP_DIR': paths.tmp,
        'PROOT_LOADER': p.join(paths.nativeLibraryDir, 'libproot-loader.so'),
        'PROOT_LOADER_32': p.join(
          paths.nativeLibraryDir,
          'libproot-loader32.so',
        ),
        'LD_LIBRARY_PATH': paths.nativeLibraryDir,
      },
    );

    Future<void> pipe(Stream<List<int>> stream) => stream
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .forEach((line) => onLine?.call(line));

    await Future.wait([pipe(process.stdout), pipe(process.stderr)]);
    return process.exitCode;
  }

  /// Like [run] but collects the output.
  Future<CommandResult> capture(String script, {String? workdir}) async {
    final output = StringBuffer();
    final code = await run(script, workdir: workdir, onLine: output.writeln);
    return CommandResult(exitCode: code, output: output.toString());
  }

  /// Opens the system installer for an APK the toolchain produced.
  Future<void> installApk(String hostPath) =>
      _channel.invokeMethod('installApk', {'path': hostPath});
}
