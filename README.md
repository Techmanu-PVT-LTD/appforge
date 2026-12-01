# AppForge

Build Flutter apps from your phone by chatting with Claude.

- **Android:** native Flutter app.
On first launch it offers to download its own build tools (about 2.6 GB): an Ubuntu ARM64 environment with Flutter, Java 17 and the Android SDK.
After that, every AI change is checked with a real `dart analyze`, and the Build button makes a release APK on the phone.
- **iOS:** the same app built for web and installed with Safari "Add to Home Screen".
Projects live in IndexedDB.
Chat and instant preview work; installable builds do not.

## How it works

| Piece | Where |
| --- | --- |
| Chat + agent loop (list/read/write/delete files, run_analyze) | `lib/agent/`, `lib/chat/` |
| Claude Messages API over raw HTTP + SSE, user-pasted key | `lib/agent/anthropic_client.dart` |
| Auto-check after each change, up to 3 fix rounds | `lib/agent/agent_runner.dart`, `lib/agent/code_checker.dart` |
| Instant preview (flutter_eval interpreter) | `lib/preview/` |
| Built-in Linux runtime (proot) and toolchain installer | `lib/toolchain/` |
| GitHub clone, create repo, auto-commit (REST API, personal access token) | `lib/git/` |
| Storage: app folder on Android (mounted at `/projects`), IndexedDB on web | `lib/projects/` |

### The built-in toolchain

Android 10+ only lets an app execute files from its native library folder.
AppForge ships proot there as `lib*.so` files (`android/app/src/main/jniLibs/arm64-v8a`), and proot runs everything else inside the downloaded Ubuntu environment.

Two pieces have no official ARM64 Linux build, so we publish our own:

- `gen_snapshot`, Flutter's Android release compiler (Google ships it for x64 hosts only).
It is built from the Flutter engine source on a GitHub linux-arm64 runner.
- `aapt2`, Android's resource packager (Google ships x86_64 only).
It is mirrored from a community static build.

Everything the setup screen downloads is described by `toolchain.json` on the latest release of the repository named in `lib/toolchain/toolchain_manifest.dart` (`toolchainRepo`).

## Release checklist

1. Set `toolchainRepo` in `lib/toolchain/toolchain_manifest.dart` to this repository on GitHub.
2. Run the **Publish toolchain** workflow (`.github/workflows/toolchain.yml`) with the Flutter version and an ARM64 `aapt2` URL.
It builds `gen_snapshot` (release and profile), mirrors Ubuntu base, Android command-line tools and `aapt2`, and publishes them with `toolchain.json` as the latest release.
3. To refresh the bundled proot, run **Update bundled proot** (`.github/workflows/proot.yml`) or locally:

```bash
./toolchain/fetch-proot.sh
```

Distribution is by APK download or F-Droid: Google Play does not allow apps that download and run a toolchain.

## Run

```bash
flutter run -d <android-device-id>
```

```bash
flutter build web --release
```
