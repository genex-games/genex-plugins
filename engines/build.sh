#!/usr/bin/env bash
# Builds one local generation engine for one computer, for Genex's "Local AI game dev tools" plugin:
#   engines/build.sh <sd|trellis> <darwin-arm64|win32-x64|linux-x64>
# Writes dist/<engine>-<platform>.<tar.gz|zip>, holding bin/ (the program, its licence and the
# licences of every library compiled into it), and
# dist/<engine>-<platform>.json with the facts the plugin's install pin needs. Every program is
# linked statically, so it runs from its own folder inside the plugin's sandbox: nothing but the
# system's own libraries (and the graphics driver's Vulkan loader on Windows and Linux).
set -euo pipefail

engine=${1:?engine: sd or trellis}
platform=${2:?platform: darwin-arm64, win32-x64 or linux-x64}
name=$engine-$platform

# The engines' exact sources: the commits measured on a Mac on 2026-12-13.
SD_REPO=https://github.com/leejet/stable-diffusion.cpp
SD_TAG=master-1239-786ac39 # its build prints this tag as its version
SD_SHA=786ac39b36526c7d1b880b4f5bb316d278dc7b75
TRELLIS_REPO=https://github.com/pwilkin/trellis.cpp
TRELLIS_SHA=7c600c64b547fddb989c66df0b1cb045add788ed # main after v0.8.1
TRELLIS_VERSION=0.8.1 # the release that commit follows; the patched --version prints it

here=$(cd "$(dirname "$0")" && pwd)
root=$PWD
work=$root/work/$engine
stage=$root/stage/$name/bin
rm -rf "$root/stage/$name"
mkdir -p "$root/dist" "$stage"

# Windows runners name Python "python"; elsewhere it is "python3".
py=python3
"$py" -c '' 2>/dev/null || py=python

# fetch <repository> <commit> [tag]: the commit, by its tag when the build reads its version from it.
fetch() {
  rm -rf "$work"
  git init -q "$work"
  # Sources and the patch keep their own line endings on Windows too, so the patch applies.
  git -C "$work" config core.autocrlf false
  if [ -n "${3:-}" ]; then
    git -C "$work" fetch -q --depth 1 "$1" "refs/tags/$3:refs/tags/$3"
    git -C "$work" -c advice.detachedHead=false checkout -q "$3"
  else
    git -C "$work" fetch -q --depth 1 "$1" "$2"
    git -C "$work" -c advice.detachedHead=false checkout -q FETCH_HEAD
  fi
  [ "$(git -C "$work" rev-parse HEAD)" = "$2" ] || { echo "$1 is not at $2" >&2; exit 1; }
  git -C "$work" submodule update -q --init --recursive
}

# Flags every build shares: static, portable CPU code, Release.
flags=(-G Ninja -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE=OFF)
exe=""
case "$platform" in
  darwin-arm64)
    # Metal on Apple's graphics, its shaders inside the program; Macs from macOS 13.3 on.
    flags+=(-DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=13.3 -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON)
    gpu=metal
    ;;
  win32-x64)
    # Vulkan runs on NVIDIA, AMD and Intel cards; the C runtime is linked in, and ggml's own
    # thread pool replaces OpenMP, so no Visual C++ redistributable is needed.
    flags+=(-DGGML_OPENMP=OFF -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded)
    [ -n "${SPIRV_HEADERS_ROOT:-}" ] && flags+=("-DCMAKE_PREFIX_PATH=$SPIRV_HEADERS_ROOT")
    gpu=vulkan
    exe=.exe
    ;;
  linux-x64)
    # Built on Ubuntu 22.04 (glibc 2.35) with the C++ runtime linked in, for older distributions.
    flags+=(-DGGML_OPENMP=OFF "-DCMAKE_EXE_LINKER_FLAGS=-static-libstdc++ -static-libgcc")
    gpu=vulkan
    ;;
  *) echo "unknown platform $platform" >&2; exit 2 ;;
esac

case "$engine" in
  sd)
    fetch "$SD_REPO" "$SD_SHA" "$SD_TAG"
    gpu_flag=-DSD_METAL=ON
    [ "$gpu" = vulkan ] && gpu_flag=-DSD_VULKAN=ON
    cmake -S "$work" -B "$work/build" "${flags[@]}" "$gpu_flag" \
      -DSD_BUILD_SHARED_LIBS=OFF -DSD_OPENSSL=OFF -DSD_WEBP=OFF -DSD_WEBM=OFF
    cmake --build "$work/build" --target sd-cli --parallel
    program=sd-cli
    built=$(find "$work/build" -type f -name "sd-cli$exe" | head -1)
    expected="stable-diffusion.cpp version $SD_TAG"
    ;;
  trellis)
    fetch "$TRELLIS_REPO" "$TRELLIS_SHA"
    sed -e "s/@TRELLIS_VERSION@/$TRELLIS_VERSION/" -e "s/@TRELLIS_COMMIT@/${TRELLIS_SHA:0:8}/" \
      "$here/trellis-cli-version.patch" | git -C "$work" apply -
    [ "$gpu" = vulkan ] && flags+=(-DGGML_VULKAN=ON)
    # PNG textures: game engines import them everywhere; WebP needs an extension many lack.
    cmake -S "$work" -B "$work/build" "${flags[@]}" -DTRELLIS_WEBP=OFF
    cmake --build "$work/build" --target trellis-cli --parallel
    program=trellis-cli
    built=$(find "$work/build" -type f -name "trellis-cli$exe" | head -1)
    expected="trellis.cpp $TRELLIS_VERSION (${TRELLIS_SHA:0:8})"
    ;;
  *) echo "unknown engine $engine" >&2; exit 2 ;;
esac

[ -n "$built" ] || { echo "$program$exe was not built" >&2; exit 1; }
cp "$built" "$stage/$program$exe"
cp "$work/LICENSE" "$stage/LICENSE"
"$py" "$here/notices.py" "$engine" "$work" "$stage/THIRD-PARTY-NOTICES.txt"

# Nothing outside the system's own libraries.
case "$platform" in
  darwin-arm64)
    otool -L "$stage/$program" | tail -n +2 | awk '{print $1}' | grep -vE '^(/usr/lib/|/System/)' && { echo "links a library outside the system" >&2; exit 1; } || true
    ;;
  win32-x64)
    # Windows' own DLLs and the driver's vulkan-1.dll only: no Visual C++ or OpenMP runtime.
    dumpbin -nologo -dependents "$stage/$program$exe" | tr -d '\r' | grep -iE '\.dll$' | sed 's/^ *//' | tee "$root/stage/$name-dlls.txt"
    grep -iE '^(vcruntime|msvcp|vcomp|libomp|concrt|ucrtbased)' "$root/stage/$name-dlls.txt" && { echo "links a runtime the person may not have" >&2; exit 1; } || true
    ;;
  linux-x64)
    ldd "$stage/$program" | grep -vE 'linux-vdso|ld-linux|lib(c|m|pthread|dl|rt|vulkan)\.so' && { echo "links a library outside the system" >&2; exit 1; } || true
    ;;
esac

# On Windows the graphics driver puts vulkan-1.dll in System32; the build machine has no driver, so
# its check borrows the Vulkan SDK's copy. Nothing is packed with the program.
if [ "$platform" = win32-x64 ] && [ -n "${VULKAN_SDK:-}" ]; then
  runtime=$(cygpath -u "$VULKAN_SDK")/runtime/x64
  [ -f "$runtime/vulkan-1.dll" ] && export PATH="$runtime:$PATH"
fi

# The program answers its version without a graphics card, as the plugin checks it.
version=$("$stage/$program$exe" --version 2>&1 | head -5) || { echo "$program$exe did not start (exit $?)" >&2; exit 1; }
echo "$version"
case "$version" in *"$expected"*) ;; *) echo "unexpected version output" >&2; exit 1 ;; esac

if [ "$platform" = win32-x64 ]; then
  archive=$name.zip
  (cd "$root/stage/$name" && 7z a -tzip -y "$root/dist/$archive" bin >/dev/null)
  format=zip
else
  archive=$name.tar.gz
  tar -C "$root/stage/$name" -czf "$root/dist/$archive" bin
  format=tar.gz
fi

notices='["bin/LICENSE", "bin/THIRD-PARTY-NOTICES.txt"]'
"$py" - "$root/dist/$archive" "$root/stage/$name" "$platform" "bin/$program$exe" "$format" "$notices" <<'EOF' >"$root/dist/$name.json"
import hashlib, json, os, sys
archive, folder, platform, executable, fmt, notices = sys.argv[1:]
digest = hashlib.sha256(open(archive, "rb").read()).hexdigest()
unpacked = sum(os.path.getsize(os.path.join(d, f)) for d, _, files in os.walk(folder) for f in files)
print(json.dumps({
    "file": os.path.basename(archive),
    "sha256": digest,
    "bytes": os.path.getsize(archive),
    "unpackedBytes": unpacked,
    "format": fmt,
    "entry": "bin",
    "executable": executable,
    "notices": json.loads(notices),
    "platform": platform,
}, indent=2))
EOF
cat "$root/dist/$name.json"
