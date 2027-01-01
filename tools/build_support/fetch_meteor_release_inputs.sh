#!/usr/bin/env bash
# Gets what Meteor's AppImage needs but isn't in Git: the EdgePad ncnn models and
# the PCVR (XR) bundle. Both are taken unchanged from the official release, which
# was built from the same versions.
#
# usage: fetch_meteor_release_inputs.sh <new folder>
# Then:  METEOR_XR_BUNDLE=<folder>/xr-bundle meteor/tools/build_appimage.sh <folder>/models
set -euo pipefail

RELEASE=0.9.3
SHA256=8798a5e9418eb6db6aa9438c06ed9686014063eb4f16c704e164478071729b63
URL="https://github.com/tB0nE/nightfall/releases/download/v$RELEASE/Nightfall-Meteor-$RELEASE-x86_64.AppImage"

OUT="${1:?Pass a new folder}"
[[ ! -e "$OUT" ]] || { echo "$OUT already exists" >&2; exit 1; }
WORK="$(mktemp -d)"
trap 'rm -rf -- "$WORK"' EXIT

curl -fsSL --retry 3 -o "$WORK/meteor.AppImage" "$URL"
echo "$SHA256  $WORK/meteor.AppImage" | sha256sum -c --quiet
chmod +x "$WORK/meteor.AppImage"
(cd "$WORK" && ./meteor.AppImage --appimage-extract >/dev/null)
mkdir -p "$OUT"
cp -a "$WORK/squashfs-root/usr/share/nightfall-meteor/models" "$WORK/squashfs-root/usr/share/nightfall-meteor/xr-bundle" "$OUT/"
echo "Meteor $RELEASE's models and XR bundle are in $OUT"
