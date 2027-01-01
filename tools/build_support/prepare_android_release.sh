#!/usr/bin/env bash
# Gets a fresh checkout ready for ./build.sh --release without compiling Godot:
# the release engine, depth models, Meta OpenXR add-on, godot-cpp bindings and the
# streaming library. The Release workflow uses it.
#
# usage: prepare_android_release.sh <new folder>
# Then:  source <folder>/build.env && ./build.sh --release --version ...
#
# Needs the tools listed in BUILD.md, with NIGHTFALL_GODOT_EDITOR, VCPKG_ROOT,
# ANDROID_HOME and ANDROID_NDK_ROOT set.
set -euo pipefail

TOOL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$TOOL_DIR/../.." && pwd)"
# shellcheck source=native_xr_versions.sh
source "$TOOL_DIR/native_xr_versions.sh"
: "${NIGHTFALL_GODOT_EDITOR:?}" "${VCPKG_ROOT:?}" "${ANDROID_HOME:?}" "${ANDROID_NDK_ROOT:?}"

OUT="${1:?Pass a new folder}"
[[ ! -e "$OUT" ]] || { echo "$OUT already exists" >&2; exit 1; }
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"

"$TOOL_DIR/fetch_release_engine.sh" "$OUT/release"
cp -n "$OUT"/release/models/*.tflite "$ROOT/models/"

if [[ ! -e "$ROOT/addons/godotopenxrvendors" ]]; then
  curl -fsSL --retry 3 -o "$OUT/vendors.zip" \
    "https://github.com/GodotVR/godot_openxr_vendors/releases/download/$NIGHTFALL_OPENXR_VENDORS_VERSION-stable/godotopenxrvendorsaddon.zip"
  echo "$NIGHTFALL_OPENXR_VENDORS_SHA256  $OUT/vendors.zip" | sha256sum -c --quiet
  unzip -q "$OUT/vendors.zip" -d "$OUT/vendors"
  cp -a "$OUT/vendors/asset/addons/godotopenxrvendors" "$ROOT/addons/"
fi

# nightfall-xr needs Godot's OpenXR headers, and bindings that include the OpenXR
# classes. None of the engine patches change either, so stock Godot provides both.
git clone --quiet --filter=blob:none --no-checkout "$NIGHTFALL_PINNED_GODOT_REPOSITORY" "$OUT/godot"
git -C "$OUT/godot" sparse-checkout set thirdparty/openxr
git -C "$OUT/godot" checkout --quiet --detach "$NIGHTFALL_PINNED_GODOT_COMMIT"
git clone --quiet --filter=blob:none --no-checkout "$NIGHTFALL_PINNED_GODOT_CPP_REPOSITORY" "$OUT/godot-cpp"
git -C "$OUT/godot-cpp" checkout --quiet --detach "$NIGHTFALL_PINNED_GODOT_CPP_COMMIT"
(
  cd "$OUT/godot-cpp"
  "$NIGHTFALL_GODOT_EDITOR" --headless --dump-extension-api \
    --dump-gdextension-interface-json --dump-gdextension-interface
  cp gdextension_interface.json gdextension/gdextension_interface.json
)

(
  cd "$ROOT/addons/nightfall-stream"
  export ANDROID_NDK_HOME="$ANDROID_NDK_ROOT" ANDROID_ABI=arm64-v8a VCPKG_DEFAULT_TRIPLET=arm64-android
  cmake --preset android -B build/android-release -DCMAKE_BUILD_TYPE=Release \
    -DVCPKG_OVERLAY_TRIPLETS="$ROOT/vcpkg-overlay/triplets"
  cmake --build build/android-release --parallel "${NIGHTFALL_BUILD_JOBS:-$(nproc)}"
)

# A fresh checkout has no imported textures or class list, which the export needs.
"$NIGHTFALL_GODOT_EDITOR" --headless --xr-mode off --path "$ROOT" --import

{
  printf 'export NIGHTFALL_GODOT_ANDROID_RUNTIME=%q\n' "$OUT/release/libgodot_android.so"
  printf 'export NIGHTFALL_GODOT_SOURCE=%q\n' "$OUT/godot"
  printf 'export NIGHTFALL_GODOT_CPP=%q\n' "$OUT/godot-cpp"
} > "$OUT/build.env"
echo "Ready. Run: source $OUT/build.env && ./build.sh --release --version ..."
