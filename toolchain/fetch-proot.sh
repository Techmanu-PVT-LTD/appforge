#!/usr/bin/env bash
# Puts an Android arm64 build of proot into the app's jniLibs, named lib*.so
# so Android extracts it to nativeLibraryDir, the only place an app targeting
# Android 10+ may execute its own files.
#
# Uses Termux's prebuilt proot and talloc packages. Needs: curl, tar, patchelf,
# and ar (binutils) or bsdtar. On macOS: brew install patchelf.
set -euo pipefail

repo="https://packages.termux.dev/apt/termux-main"
out="$(cd "$(dirname "$0")/.." && pwd)/android/app/src/main/jniLibs/arm64-v8a"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

curl -fsSL "$repo/dists/stable/main/binary-aarch64/Packages" -o "$work/Packages"

fetch() {
  local name="$1"
  local file
  file=$(awk -v pkg="$name" '
    $1 == "Package:" { current = $2 }
    $1 == "Filename:" && current == pkg { print $2; exit }
  ' "$work/Packages")
  [ -n "$file" ] || { echo "Package $name not found" >&2; exit 1; }
  echo "Fetching $file"
  mkdir -p "$work/$name"
  curl -fsSL "$repo/$file" -o "$work/$name.deb"
  (
    cd "$work/$name"
    # bsdtar (macOS) reads .deb (ar) archives; GNU ar handles them on Linux.
    if command -v bsdtar > /dev/null; then bsdtar -xf "../$name.deb"; else ar x "../$name.deb"; fi
    tar -xf data.tar.*
  )
}

fetch proot
fetch libtalloc
fetch libandroid-shmem

prefix="data/data/com.termux/files/usr"
mkdir -p "$out"
cp "$work/proot/$prefix/bin/proot" "$out/libproot.so"
cp "$work/proot/$prefix/libexec/proot/loader" "$out/libproot-loader.so"
if [ -f "$work/proot/$prefix/libexec/proot/loader32" ]; then
  cp "$work/proot/$prefix/libexec/proot/loader32" "$out/libproot-loader32.so"
fi
cp "$(readlink -f "$work/libtalloc/$prefix/lib/libtalloc.so.2")" "$out/libtalloc.so"
cp "$(readlink -f "$work/libandroid-shmem/$prefix/lib/libandroid-shmem.so")" "$out/libandroid-shmem.so"

# Android only extracts files named lib*.so, so the dependency is renamed and
# Termux's own library path is dropped.
patchelf --replace-needed libtalloc.so.2 libtalloc.so "$out/libproot.so"
patchelf --remove-rpath "$out/libproot.so"
patchelf --set-soname libtalloc.so "$out/libtalloc.so"
patchelf --remove-rpath "$out/libandroid-shmem.so" 2> /dev/null || true

# Every library must be satisfiable from nativeLibraryDir or the system.
for lib in "$out"/libproot.so "$out"/libtalloc.so "$out"/libandroid-shmem.so; do
  for needed in $(patchelf --print-needed "$lib"); do
    case "$needed" in
      libc.so | libdl.so | libm.so | liblog.so) ;;
      *) [ -f "$out/$needed" ] || { echo "$lib needs missing $needed" >&2; exit 1; } ;;
    esac
  done
done
chmod 755 "$out"/*.so

ls -l "$out"
