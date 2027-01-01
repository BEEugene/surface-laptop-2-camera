#!/bin/bash
# Build ipu-bridge.ko and ov9734.ko against the kernel-surface headers of the
# running kernel. Output: build/modules/*.ko
#
#   scripts/build-kernel-modules.sh
#
# Environment:
#   KVER    kernel version to build for        (default: uname -r)
#   KDIR    kernel headers tree                (default: /usr/src/kernels/$KVER)
#   JOBS    parallel jobs                      (default: nproc)
#
# The script works around two things met on distributions whose userland is
# older than the toolchain that built the kernel headers (RED OS 8, RHEL 9
# clones): the prebuilt objtool in the headers tree may need a newer glibc,
# and GCC 13 does not know the GCC 14 flag -fmin-function-alignment. Both are
# detected and handled; on a recent distribution they are no-ops.
set -euo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd)
SRC="$REPO/kernel/src"
BUILD="$REPO/build/modules"
KVER=${KVER:-$(uname -r)}
KDIR=${KDIR:-/usr/src/kernels/$KVER}
JOBS=${JOBS:-$(nproc)}

[[ -d $KDIR ]] || { echo "Kernel headers not found: $KDIR (install the -devel package of the running kernel)" >&2; exit 1; }
[[ $KVER == *surface* ]] || echo "note: kernel '$KVER' is not a linux-surface kernel; the modules need the linux-surface camera patches in the running kernel." >&2
mkdir -p "$BUILD"

# Tells whether a host program from the headers tree executes on this machine:
# one that needs a newer glibc is refused by the loader with a "not found" message.
runs() { [[ -x $1 ]] || return 1; local out; out=$("$1" 2>&1 >/dev/null); [[ $out != *"not found"* ]]; }

# 1. A writable copy of the headers tree: the build produces modpost in it.
KWORK="$BUILD/kdir"
if [[ ! -d $KWORK || $KDIR/Makefile -nt $KWORK/Makefile ]]; then
    echo ">>> copying the headers tree to $KWORK"
    rm -rf "$KWORK"; cp -a "$KDIR" "$KWORK"
fi

# 2. objtool: use the one from the tree if it runs, build a local one otherwise.
OBJTOOL=$KWORK/tools/objtool/objtool
if ! runs "$OBJTOOL"; then
    echo ">>> the shipped objtool does not run here, building a local one"
    mkdir -p "$BUILD/objtool"
    # The headers tree of some distributions lacks two files that objtool's
    # build needs: tools/build/Build (the object list of the helper tools) and
    # the script that generates CPU feature names (present since Linux 6.19).
    [[ -f $KWORK/tools/build/Build ]] || echo 'fixdep-y := fixdep.o' > "$KWORK/tools/build/Build"
    if [[ ! -f $KWORK/tools/arch/x86/tools/gen-cpu-feature-names-x86.awk ]]; then
        KVERSRC=$(make -s -C "$KWORK" kernelversion); KVERSRC=${KVERSRC%%-*}
        curl -fsSL -m 60 -o "$KWORK/tools/arch/x86/tools/gen-cpu-feature-names-x86.awk" \
            "https://raw.githubusercontent.com/gregkh/linux/v$KVERSRC/tools/arch/x86/tools/gen-cpu-feature-names-x86.awk" || true
    fi
    make -C "$KWORK/tools/objtool" O="$BUILD/objtool" CONFIG_SHELL="$REPO/scripts/sh-nosync" -j"$JOBS" >/dev/null
    # External modules always call tools/objtool/objtool from the tree: replace it.
    mv -f "$KWORK/tools/objtool/objtool" "$KWORK/tools/objtool/objtool.dist"
    cp "$BUILD/objtool/objtool" "$KWORK/tools/objtool/objtool"
    OBJTOOL=$KWORK/tools/objtool/objtool
fi

# 2b. modpost: same story. Kbuild builds it with "make modules_prepare"; the
#     kernel-devel tree of some distributions lacks arch/x86/tools/cpufeaturemasks.awk,
#     which that target needs, so fetch it from the kernel sources of the same version.
MODPOST=$KWORK/scripts/mod/modpost
if [[ -x $MODPOST ]] && ! runs "$MODPOST"; then
    echo ">>> the shipped modpost does not run here, rebuilding it"
    rm -f "$MODPOST"
fi
if ! runs "$MODPOST"; then
    if [[ ! -f $KWORK/arch/x86/tools/cpufeaturemasks.awk ]]; then
        KVERSRC=$(make -s -C "$KWORK" kernelversion); KVERSRC=${KVERSRC%%-*}
        echo ">>> fetching arch/x86/tools/cpufeaturemasks.awk for Linux $KVERSRC"
        curl -fsSL -m 60 -o "$KWORK/arch/x86/tools/cpufeaturemasks.awk" \
            "https://raw.githubusercontent.com/gregkh/linux/v$KVERSRC/arch/x86/tools/cpufeaturemasks.awk"
    fi
    # modules_prepare on a devel tree does not finish; stop once modpost is there.
    timeout 120 make -C "$KWORK" -j"$JOBS" HOSTCC="${HOSTCC:-gcc}" scripts >/dev/null 2>&1 || true
    timeout 240 make -C "$KWORK" -j"$JOBS" HOSTCC="${HOSTCC:-gcc}" modules_prepare >/dev/null 2>&1 || true
    runs "$MODPOST" || { echo "could not build modpost" >&2; exit 1; }
fi

# 3. Compiler: the system one unless it rejects the GCC 14 flag.
CC=${CC:-gcc}
if ! $CC -fmin-function-alignment=16 -x c -fsyntax-only /dev/null 2>/dev/null && \
      $CC -falign-functions=16 -x c -fsyntax-only /dev/null 2>/dev/null; then
    echo ">>> $CC is older than the compiler of the headers, using scripts/gcc-wrap"
    CC="$REPO/scripts/gcc-wrap"
fi

echo ">>> building for $KVER"
make -C "$KWORK" M="$SRC" CC="$CC" objtool="$OBJTOOL" OBJTOOL="$OBJTOOL" -j"$JOBS" modules >/dev/null
cp "$SRC"/*.ko "$BUILD/"
rm -f "$SRC"/*.ko "$SRC"/*.o "$SRC"/*.mod* "$SRC"/modules.order "$SRC"/Module.symvers
find "$SRC" -maxdepth 1 -name ".*" ! -name "." ! -name ".." -delete

echo ">>> built:"
for m in "$BUILD"/*.ko; do echo "    $m  (vermagic $(modinfo -F vermagic "$m" | cut -d' ' -f1))"; done
