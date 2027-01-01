#!/usr/bin/env bash

# Immutable upstream inputs for Nightfall's patched Android Godot runtime and
# OpenXR-aware godot-cpp bindings. Keep these values in source control so a
# fresh checkout does not depend on whatever happens to be at a branch tip.
NIGHTFALL_PINNED_GODOT_REPOSITORY="https://github.com/godotengine/godot.git"
NIGHTFALL_PINNED_GODOT_COMMIT="5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88"
NIGHTFALL_PINNED_GODOT_CPP_REPOSITORY="https://github.com/godotengine/godot-cpp.git"
NIGHTFALL_PINNED_GODOT_CPP_COMMIT="05057de73de4b99f114d36c40d84ca46926c0e25"
# When upgrading Godot: if the new version includes godotengine/godot#126438,
# remove the temporary isLeakedByGodot() workaround from GodotApp.java.
NIGHTFALL_GODOT_TEMPLATE_VERSION="4.7.stable"
NIGHTFALL_ANDROID_NDK_VERSION="29.0.14206865"
NIGHTFALL_OPENXR_VENDORS_VERSION="5.2.0"
NIGHTFALL_OPENXR_VENDORS_SHA256="2a3958fff0de2dbdc4f1a036b5e4cfcea12ae7e45f8deebf4b45e5e9718c4e35"
NIGHTFALL_LITERT_GPU_AAR_SHA256="f8b5ac0eb523b307d7d7cb4e024941f0cf64fd9a12f72726ed2d6d7e81928700"

NIGHTFALL_ENGINE_PATCH_NAMES=(
  godot-4.7-ahb.patch
  godot-4.7-projectionless.patch
  godot-4.7-projectionless-lifecycle.patch
  godot-4.7-compositor-filter.patch
  godot-4.7-gles3-render-target-override.patch
  godot-4.7-equirect-bands.patch
)

# The official release's Android engine, which fetch_release_engine.sh downloads
# so an APK can be built without compiling Godot. It stands in for a local build
# only while the Godot commit and patches above are the ones it was built from
# (ENGINE_INPUTS). If they change, compile the engine, or move all four values to
# a release that was built from the new ones.
NIGHTFALL_RELEASE_ENGINE_VERSION="0.9.3"
NIGHTFALL_RELEASE_ENGINE_APK_SHA256="997bb43385ce31faa24b9edb52f8b5d399d84f636dd2cafa9ac9a18a14c28935"
NIGHTFALL_RELEASE_ENGINE_SHA256="954dd4b8754357fc71b505f051f1a3581ce135554cd8b709beb7e03f520d70a1"
NIGHTFALL_RELEASE_ENGINE_INPUTS_SHA256="7caa7b264a76ce3a02c6c3a2a2dac240ce38a2c5a5727b58a9b77819b63f16e0"

nightfall_engine_inputs() {
  local root="$1" patch_name
  printf 'Godot %s\n' "$NIGHTFALL_PINNED_GODOT_COMMIT"
  for patch_name in "${NIGHTFALL_ENGINE_PATCH_NAMES[@]}"; do
    printf '%s  %s\n' "$(sha256sum "$root/patches/$patch_name" | cut -d' ' -f1)" "$patch_name"
  done
}

# True while the release engine was built from this checkout's Godot and patches.
nightfall_release_engine_matches() {
  [[ "$(nightfall_engine_inputs "$1" | sha256sum | cut -d' ' -f1)" == "$NIGHTFALL_RELEASE_ENGINE_INPUTS_SHA256" ]]
}

# A source-tree stamp alone cannot prove that a cached binary was rebuilt.
nightfall_runtime_build_stamp() {
  local root="$1" runtime="$2"
  nightfall_engine_inputs "$root"
  printf 'Runtime %s\n' "$(sha256sum "$runtime" | cut -d' ' -f1)"
}

# Accepts an engine built here (it has a matching stamp) or the release engine.
nightfall_validate_runtime_build() {
  local root="$1" runtime="$2" expected
  [[ -f "$runtime" ]] || return 1
  if [[ "$(sha256sum "$runtime" | cut -d' ' -f1)" == "$NIGHTFALL_RELEASE_ENGINE_SHA256" ]]; then
    nightfall_release_engine_matches "$root"
    return
  fi
  [[ -f "$runtime.build-stamp" ]] || return 1
  expected="$(nightfall_runtime_build_stamp "$root" "$runtime")" || return 1
  [[ "$(cat "$runtime.build-stamp")" == "$expected" ]]
}
