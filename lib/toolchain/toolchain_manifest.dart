import 'dart:convert';

import 'package:http/http.dart' as http;

/// GitHub repository whose releases host the toolchain (built by the
/// workflows in `.github/workflows/`).
const toolchainRepo = 'Techmanu-PVT-LTD/appforge';

/// Describes one toolchain release: which Flutter version, and where each
/// download lives. Published as `toolchain.json` on the latest release so the
/// toolchain can be updated without updating the app.
class ToolchainManifest {
  const ToolchainManifest({
    required this.version,
    required this.flutterVersion,
    required this.androidPlatform,
    required this.buildTools,
    required this.downloadMb,
    required this.assets,
  });

  static final latestUrl = Uri.parse(
    'https://github.com/$toolchainRepo/releases/latest/download/toolchain.json',
  );

  /// Changes whenever any part of the toolchain changes; installed steps are
  /// stamped with it so an update re-runs only what is needed.
  final String version;
  final String flutterVersion;
  final String androidPlatform;
  final String buildTools;

  /// Rough total download size, shown before setup starts.
  final int downloadMb;

  /// Keys: rootfs, cmdlineTools, aapt2, genSnapshotRelease, genSnapshotProfile.
  final Map<String, Uri> assets;

  Uri asset(String key) {
    final url = assets[key];
    if (url == null) {
      throw FormatException('toolchain.json has no "$key" asset');
    }
    return url;
  }

  factory ToolchainManifest.fromJson(Map<String, Object?> json) =>
      ToolchainManifest(
        version: json['version']! as String,
        flutterVersion: json['flutterVersion']! as String,
        androidPlatform: json['androidPlatform']! as String,
        buildTools: json['buildTools']! as String,
        downloadMb: (json['downloadMb'] as int?) ?? 2500,
        assets: {
          for (final entry in (json['assets']! as Map).entries)
            entry.key as String: Uri.parse(entry.value as String),
        },
      );

  static Future<ToolchainManifest> fetchLatest({http.Client? client}) async {
    final response = await (client ?? http.Client()).get(latestUrl);
    if (response.statusCode != 200) {
      throw http.ClientException(
        'Could not get the toolchain list (HTTP ${response.statusCode}).',
        latestUrl,
      );
    }
    return ToolchainManifest.fromJson(
      jsonDecode(response.body) as Map<String, Object?>,
    );
  }
}
