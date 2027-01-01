#!/usr/bin/env bash
# Gets the patched Android engine and the depth models out of the official release
# APK, so a release APK can be built without compiling Godot. Refuses if this checkout's Godot
# version or engine patches differ from the ones that release was built from.
#
# usage: fetch_release_engine.sh <new folder>
# Then:  NIGHTFALL_GODOT_ANDROID_RUNTIME=<folder>/libgodot_android.so ./build.sh --release ...
set -euo pipefail

TOOL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=native_xr_versions.sh
source "$TOOL_DIR/native_xr_versions.sh"
URL="https://github.com/tB0nE/nightfall/releases/download/v$NIGHTFALL_RELEASE_ENGINE_VERSION/Nightfall-Android-v$NIGHTFALL_RELEASE_ENGINE_VERSION-arm64-v8a.apk"

OUT="${1:?Pass a new folder}"
[[ ! -e "$OUT" ]] || { echo "$OUT already exists" >&2; exit 1; }
if ! nightfall_release_engine_matches "$TOOL_DIR/../.."; then
  echo "Error: the Godot version or engine patches have changed since $NIGHTFALL_RELEASE_ENGINE_VERSION, so its engine no longer fits." >&2
  echo "Compile the engine with tools/build_support/bootstrap_native_xr.sh --android-release-only." >&2
  exit 1
fi
WORK="$(mktemp -d)"
trap 'rm -rf -- "$WORK"' EXIT

curl -fsSL --retry 3 -o "$WORK/nightfall.apk" "$URL"
echo "$NIGHTFALL_RELEASE_ENGINE_APK_SHA256  $WORK/nightfall.apk" | sha256sum -c --quiet
unzip -p "$WORK/nightfall.apk" lib/arm64-v8a/libgodot_android.so > "$WORK/engine.so"
echo "$NIGHTFALL_RELEASE_ENGINE_SHA256  $WORK/engine.so" | sha256sum -c --quiet
mkdir -p "$OUT/models"
unzip -q -j "$WORK/nightfall.apk" 'assets/*.tflite' -d "$OUT/models"
cp "$WORK/engine.so" "$OUT/libgodot_android.so"
echo "Nightfall $NIGHTFALL_RELEASE_ENGINE_VERSION's engine is at $OUT/libgodot_android.so, its depth models in $OUT/models"
