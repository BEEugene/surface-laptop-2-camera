#!/bin/bash
# Build libcamera v0.4.0 with the patches of this repository and stage it for
# installation (scripts/install.sh copies the stage to /usr/local).
#
#   scripts/build-libcamera.sh
#
# Output:
#   build/libcamera-src/      sources on branch "surface-laptop-2"
#   build/libcamera/          build tree
#   build/libcamera-stage/    installation tree (usr/local/...)
#
# Environment:
#   LIBCAMERA_SRC   use an existing libcamera source tree (must be at v0.4.0
#                   without the patches) instead of cloning
set -euo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd)
BUILD="$REPO/build"
SRC=${LIBCAMERA_SRC:-$BUILD/libcamera-src}
JOBS=${JOBS:-$(nproc)}

if [[ ! -d $SRC/.git ]]; then
    rm -rf "$SRC"
    echo ">>> cloning libcamera v0.4.0"
    git clone --depth 1 --branch v0.4.0 https://git.libcamera.org/libcamera/libcamera.git "$SRC"
fi
[[ $(git -C "$SRC" describe --tags --exact-match 2>/dev/null) == v0.4.0 ]] || {
    echo "$SRC is not at tag v0.4.0 (the patches are made against it)" >&2; exit 1; }

echo ">>> applying the patches"
git -C "$SRC" checkout -q -B surface-laptop-2 v0.4.0
git -C "$SRC" reset -q --hard
git -C "$SRC" clean -fdqx >/dev/null
git -C "$SRC" apply "$REPO"/libcamera/*.patch

echo ">>> configuring"
# Same feature set as a distribution package, minus the parts that pull in Qt6.
meson setup "$BUILD/libcamera" "$SRC" \
    --prefix=/usr/local --buildtype=release \
    -Dpipelines=uvcvideo,vimc,simple,ipu3 -Dipas=ipu3,simple \
    -Dcam=enabled -Dqcam=disabled -Dgstreamer=disabled -Dpycamera=disabled \
    -Dv4l2=false -Dtest=false -Ddocumentation=disabled -Dtracing=disabled \
    --reconfigure >/dev/null

echo ">>> building"
ninja -C "$BUILD/libcamera" -j"$JOBS" >/dev/null

echo ">>> staging"
rm -rf "$BUILD/libcamera-stage"
DESTDIR="$BUILD/libcamera-stage" meson install -C "$BUILD/libcamera" --no-rebuild >/dev/null

echo ">>> staged $(find "$BUILD/libcamera-stage" -type f | wc -l) files, among them:"
ls "$BUILD/libcamera-stage"/usr/local/lib64/libcamera.so.0.4.0 "$BUILD/libcamera-stage"/usr/local/lib64/libcamera/ipa_ipu3.so \
   "$BUILD/libcamera-stage"/usr/local/share/libcamera/ipa/ipu3/ov9734.yaml | sed "s|$BUILD/||; s|^|    |"
