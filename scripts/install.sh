#!/bin/bash
# Install what the two build scripts produced:
#   - ipu-bridge.ko and ov9734.ko into /lib/modules/<running kernel>/updates/
#     (the distribution's own modules stay untouched, "updates" wins);
#   - libcamera into /usr/local (the distribution package stays in /usr/lib64,
#     /usr/local is searched first because it is added to the loader path).
# Then the user's PipeWire services are restarted, since the running ones keep
# the old library mapped and the camera breaks in applications until restarted.
#
#   sudo scripts/install.sh
#
# Do not run this while an application is using the camera.
set -euo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd)
BUILD="$REPO/build"
KVER=$(uname -r)
PW_UNITS=(pipewire.socket pipewire.service pipewire-pulse.service pipewire-pulse.socket wireplumber.service)

[[ $EUID -eq 0 ]] || { echo "Run as root: sudo $0" >&2; exit 1; }
[[ -f $BUILD/modules/ipu-bridge.ko && -f $BUILD/modules/ov9734.ko ]] || { echo "kernel modules are not built: run scripts/build-kernel-modules.sh first" >&2; exit 1; }
[[ -f $BUILD/libcamera-stage/usr/local/lib64/libcamera.so.0.4.0 ]] || { echo "libcamera is not built: run scripts/build-libcamera.sh first" >&2; exit 1; }
for m in ipu-bridge ov9734; do
    [[ $(modinfo -F vermagic "$BUILD/modules/$m.ko" | cut -d' ' -f1) == "$KVER" ]] || { echo "$m.ko is built for another kernel" >&2; exit 1; }
done

echo ">>> [1/4] kernel modules for $KVER"
install -D -m 644 "$BUILD/modules/ipu-bridge.ko" "/lib/modules/$KVER/updates/ipu-bridge.ko"
install -D -m 644 "$BUILD/modules/ov9734.ko"    "/lib/modules/$KVER/updates/ov9734.ko"
depmod -a "$KVER"
modinfo -n ipu-bridge ov9734 | sed 's/^/    active module: /'

echo ">>> [2/4] libcamera to /usr/local"
cp -a "$BUILD/libcamera-stage/usr/local/." /usr/local/
# The loader does not search /usr/local/lib64 by default on many distributions.
grep -qsxF '/usr/local/lib64' /etc/ld.so.conf.d/*.conf || echo '/usr/local/lib64' > /etc/ld.so.conf.d/local-lib64.conf
ldconfig
echo "    $(ldconfig -p | grep -m1 'libcamera.so.0.4 ' | awk '{print $NF}')"

if command -v restorecon >/dev/null 2>&1; then
    echo ">>> [3/4] SELinux labels"
    restorecon -RF /usr/local/lib64/libcamera.so.0.4.0 /usr/local/lib64/libcamera-base.so.0.4.0 \
        /usr/local/lib64/libcamera /usr/local/libexec/libcamera /usr/local/share/libcamera \
        /usr/local/bin/cam "/lib/modules/$KVER/updates" 2>/dev/null || true
else
    echo ">>> [3/4] SELinux not present, skipped"
fi

echo ">>> [4/4] restarting the user's PipeWire services"
# They are user units; root has no user bus of its own, so act for the sudo user.
U=${SUDO_USER:-}
if [[ -n $U ]] && systemctl --user -M "$U@" is-active pipewire.service >/dev/null 2>&1; then
    systemctl --user -M "$U@" restart "${PW_UNITS[@]}"
    sleep 2
    echo "    services: $(systemctl --user -M "$U@" is-active pipewire wireplumber pipewire-pulse | tr '\n' ' ')"
else
    echo "    could not find the session of '${U:-?}'. Restart them yourself as your user:" >&2
    echo "    systemctl --user restart ${PW_UNITS[*]}" >&2
fi

cat <<EOM

Done.
  * The kernel modules take effect after a reboot (the sensor is probed at boot).
  * Restart applications that had the camera open.
  * After every kernel update run scripts/build-kernel-modules.sh and this script again.
  * Check: cam --list ; cam -c 1 --stream width=1280,height=720 --capture=10
EOM
