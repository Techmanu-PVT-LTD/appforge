import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'linux_runtime.dart';
import 'toolchain_manifest.dart';

class ToolchainException implements Exception {
  const ToolchainException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Reports progress of the running step: a fraction for downloads, null
/// while a command runs.
typedef ProgressCallback = void Function(double? fraction);
typedef LogCallback = void Function(String line);

class ToolchainStep {
  const ToolchainStep(this.id, this.title, this.detail);

  final String id;
  final String title;
  final String detail;
}

/// Installs the Flutter toolchain inside the Linux runtime, one resumable
/// step at a time. Each finished step writes a marker holding a fingerprint
/// of what it installed; a step re-runs when its fingerprint changes, and so
/// does every step after it.
class ToolchainInstaller {
  ToolchainInstaller(this.runtime, {http.Client? client})
    : _http = client ?? http.Client();

  final LinuxRuntime runtime;
  final http.Client _http;

  static const steps = [
    ToolchainStep(
      'rootfs',
      'Linux environment',
      'Ubuntu base system, about 30 MB',
    ),
    ToolchainStep(
      'packages',
      'Java and system tools',
      'OpenJDK 17, git, unzip, about 250 MB',
    ),
    ToolchainStep('flutter', 'Flutter SDK', 'Flutter and Dart, about 900 MB'),
    ToolchainStep(
      'android-sdk',
      'Android SDK',
      'Platform and build tools, about 250 MB',
    ),
    ToolchainStep('aapt2', 'Android packaging tool', 'ARM64 build of aapt2'),
    ToolchainStep(
      'gen-snapshot',
      'Release compiler',
      'ARM64 build of Flutter\'s gen_snapshot',
    ),
    ToolchainStep(
      'warmup',
      'First build',
      'Downloads Gradle and its libraries, about 600 MB',
    ),
  ];

  /// True when every step has been installed at least once.
  Future<bool> isInstalled() async {
    if (!runtime.isSupported || !await runtime.hasProot()) return false;
    final markers = (await runtime.paths()).markers;
    for (final step in steps) {
      if (!await File(p.join(markers, step.id)).exists()) return false;
    }
    return true;
  }

  Future<void> install(
    ToolchainManifest manifest, {
    required void Function(int index) onStep,
    required ProgressCallback onProgress,
    required LogCallback onLog,
  }) async {
    if (!await runtime.hasProot()) {
      throw const ToolchainException(
        'This copy of AppForge was built without its Linux runtime (libproot.so).',
      );
    }
    final paths = await runtime.paths();
    await Directory(paths.markers).create(recursive: true);

    var forceRest = false;
    for (var i = 0; i < steps.length; i++) {
      final step = steps[i];
      final fingerprint = _fingerprint(step.id, manifest);
      final marker = File(p.join(paths.markers, step.id));
      if (!forceRest &&
          await marker.exists() &&
          await marker.readAsString() == fingerprint) {
        continue;
      }
      forceRest = true;
      onStep(i);
      onProgress(null);
      await _runStep(step.id, manifest, paths, onProgress, onLog);
      await marker.writeAsString(fingerprint);
    }
  }

  String _fingerprint(String id, ToolchainManifest m) => switch (id) {
    'rootfs' => '${m.asset('rootfs')}',
    'packages' => 'openjdk-17;v1',
    'flutter' => m.flutterVersion,
    'android-sdk' =>
      '${m.androidPlatform};${m.buildTools};${m.asset('cmdlineTools')}',
    'aapt2' => '${m.asset('aapt2')}',
    'gen-snapshot' =>
      '${m.asset('genSnapshotRelease')};${m.asset('genSnapshotProfile')}',
    _ => m.version,
  };

  Future<void> _runStep(
    String id,
    ToolchainManifest m,
    RuntimePaths paths,
    ProgressCallback onProgress,
    LogCallback onLog,
  ) async {
    final staging = p.join(paths.rootfs, 'opt', 'appforge');

    switch (id) {
      case 'rootfs':
        await _installRootfs(m, paths, onProgress, onLog);
      case 'packages':
        await _script(onLog, '''
apt-get update
apt-get install -y --no-install-recommends \\
  openjdk-17-jdk-headless git curl unzip zip xz-utils ca-certificates
''');
      case 'flutter':
        await _script(onLog, '''
rm -rf ${LinuxRuntime.flutterHome}
git clone --depth 1 --branch ${m.flutterVersion} https://github.com/flutter/flutter.git ${LinuxRuntime.flutterHome}
git config --global --add safe.directory ${LinuxRuntime.flutterHome}
flutter config --no-analytics --no-cli-animations --enable-android --no-enable-web --no-enable-linux-desktop
dart --disable-analytics || true
flutter precache --android --no-ios --no-web --no-linux --no-macos --no-windows --no-fuchsia
''');
      case 'android-sdk':
        await _download(
          m.asset('cmdlineTools'),
          p.join(staging, 'cmdline-tools.zip'),
          onProgress,
          onLog,
        );
        onProgress(null);
        await _script(onLog, '''
rm -rf ${LinuxRuntime.androidHome}/cmdline-tools /tmp/cmdline
mkdir -p ${LinuxRuntime.androidHome}/cmdline-tools
unzip -q /opt/appforge/cmdline-tools.zip -d /tmp/cmdline
mv /tmp/cmdline/cmdline-tools ${LinuxRuntime.androidHome}/cmdline-tools/latest
rm -rf /tmp/cmdline /opt/appforge/cmdline-tools.zip
yes | sdkmanager --licenses > /dev/null || true
sdkmanager "platforms;${m.androidPlatform}" "build-tools;${m.buildTools}"
flutter config --android-sdk ${LinuxRuntime.androidHome}
''');
      case 'aapt2':
        await _download(
          m.asset('aapt2'),
          p.join(paths.rootfs, 'opt', 'aapt2', 'aapt2'),
          onProgress,
          onLog,
        );
        onProgress(null);
        // Google only publishes aapt2 for x86_64 Linux; Gradle must use ours.
        await _script(onLog, '''
chmod +x /opt/aapt2/aapt2
/opt/aapt2/aapt2 version
mkdir -p /root/.gradle
cat > /root/.gradle/gradle.properties <<'PROPS'
android.aapt2FromMavenOverride=/opt/aapt2/aapt2
org.gradle.daemon=false
org.gradle.parallel=false
org.gradle.jvmargs=-Xmx1536m -XX:MaxMetaspaceSize=512m
PROPS
''');
      case 'gen-snapshot':
        for (final mode in ['release', 'profile']) {
          final key = mode == 'release'
              ? 'genSnapshotRelease'
              : 'genSnapshotProfile';
          await _download(
            m.asset(key),
            p.join(staging, 'gen_snapshot-$mode.zip'),
            onProgress,
            onLog,
          );
        }
        onProgress(null);
        // flutter_tools looks for gen_snapshot under <mode>/<host platform>,
        // and Google does not publish a linux-arm64 host build.
        await _script(onLog, '''
engine=${LinuxRuntime.flutterHome}/bin/cache/artifacts/engine
for mode in release profile; do
  dir=\$engine/android-arm64-\$mode/linux-arm64
  rm -rf \$dir && mkdir -p \$dir
  unzip -q -o /opt/appforge/gen_snapshot-\$mode.zip -d \$dir
  chmod +x \$dir/gen_snapshot
  rm /opt/appforge/gen_snapshot-\$mode.zip
done
test -x \$engine/android-arm64-release/linux-arm64/gen_snapshot
''');
      case 'warmup':
        await _script(onLog, '''
rm -rf /root/warmup
flutter create --platforms android --project-name warmup /root/warmup
cd /root/warmup
flutter build apk --release --target-platform android-arm64
rm -rf /root/warmup
''');
    }
  }

  Future<void> _installRootfs(
    ToolchainManifest m,
    RuntimePaths paths,
    ProgressCallback onProgress,
    LogCallback onLog,
  ) async {
    final archive = File(p.join(paths.filesDir, 'downloads', 'rootfs.tar.gz'));
    await _download(m.asset('rootfs'), archive.path, onProgress, onLog);
    onProgress(null);

    final rootfs = Directory(paths.rootfs);
    if (await rootfs.exists()) await rootfs.delete(recursive: true);
    await rootfs.create(recursive: true);

    onLog('Extracting the Linux environment');
    // Android's own toybox tar: the only extractor we can run before the
    // Linux environment exists. Ownership errors are expected as a normal
    // app user, so success is judged by the result, not the exit code.
    final result = await Process.run('/system/bin/tar', [
      '-xzf',
      archive.path,
      '-C',
      rootfs.path,
    ]);
    if (!await File(p.join(rootfs.path, 'usr', 'bin', 'bash')).exists()) {
      throw ToolchainException(
        'Could not extract the Linux environment.\n${result.stderr}',
      );
    }
    await archive.delete();

    // DNS and apt settings for running as a fake root without systemd.
    final resolv = p.join(rootfs.path, 'etc', 'resolv.conf');
    if (await FileSystemEntity.type(resolv, followLinks: false) !=
        FileSystemEntityType.notFound) {
      await File(resolv).delete();
    }
    await File(resolv)
        .writeAsString('nameserver 8.8.8.8\nnameserver 1.1.1.1\n');
    await File(p.join(rootfs.path, 'etc', 'apt', 'apt.conf.d', '01appforge'))
        .writeAsString('APT::Sandbox::User "root";\nAcquire::Retries "3";\n');
    await Directory(p.join(rootfs.path, 'opt', 'appforge'))
        .create(recursive: true);
    await Directory(p.join(rootfs.path, 'tmp')).create(recursive: true);
  }

  Future<void> _script(LogCallback onLog, String script) async {
    final code = await runtime.run('set -euo pipefail\n$script', onLine: onLog);
    if (code != 0) {
      throw ToolchainException(
        'A setup command failed (exit code $code). See the log.',
      );
    }
  }

  Future<void> _download(
    Uri url,
    String target,
    ProgressCallback onProgress,
    LogCallback onLog,
  ) async {
    onLog('Downloading ${url.pathSegments.last}');
    final file = File(target);
    await file.parent.create(recursive: true);
    final partial = File('$target.part');

    final response = await _http.send(http.Request('GET', url));
    if (response.statusCode != 200) {
      throw ToolchainException(
        'Download failed (HTTP ${response.statusCode}): $url',
      );
    }
    final total = response.contentLength;
    var received = 0;
    final sink = partial.openWrite();
    try {
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total != null && total > 0) onProgress(received / total);
      }
    } finally {
      await sink.close();
    }
    await partial.rename(file.path);
  }
}
