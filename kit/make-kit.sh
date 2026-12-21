#!/bin/bash
# Makes the user kits (Linux .tar.gz, Windows .zip, Mac .zip) from this repository and the Pandory toolchain checkout:
#   bash kit/make-kit.sh --toolchain /opt/pandorydx --out DIR
# The kit holds the builder, the patch, the part of the Linaro compiler and of the device's libraries the build uses, and the
# API headers (EGL, GLES2, gbm, libdrm, alsa, libudev, zlib). Needs the PC's own copies of those headers to copy from.
set -eu
REPO="$(cd "$(dirname "$0")/.." && pwd)"
TC=/opt/pandorydx; OUT=""
while [ $# -gt 0 ]; do case "$1" in --toolchain) TC="$2"; shift ;; --out) OUT="$2"; shift ;; *) echo "bad argument $1"; exit 2 ;; esac; shift; done
[ -n "$OUT" ] || { echo "usage: $0 [--toolchain DIR] --out DIR"; exit 2; }
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
LIN="$TC/existing_toolchain_gcc_6.3.1_linaro"; DEV="$TC/libraries_from_pandoradx"
[ -x "$LIN/bin/arm-linux-gnueabihf-gcc" ] && [ -d "$DEV" ] || { echo "$TC is not the Pandory toolchain checkout"; exit 1; }
STAGE="$(mktemp -d)"; trap 'rm -rf "$STAGE"' EXIT
K="$STAGE/retroarch-builder"; S="$K/sdk"
mkdir -p "$K/builder/mac" "$S/existing_toolchain_gcc_6.3.1_linaro" "$S/libraries_from_pandoradx" "$S/include"

# the builder
cp "$REPO"/{pandorydx-build.sh,Makefile.pandorydx,redirect.sh,audit_pkg.sh,retroarch-pandorydx-source.patch,cores.txt} "$K/builder/"
cp -r "$REPO/core-patches" "$K/builder/"   # patches for the cores' source (applied by the builder to each core it builds)
cp "$REPO"/kit/{windows.ps1,windows-run.sh,mac-in-container.sh} "$K/builder/"; cp "$REPO/kit/mac/Dockerfile" "$K/builder/mac/"
cp "$REPO/kit/Build RetroArch (Linux).sh" "$REPO/kit/Build RetroArch (Windows).bat" "$REPO/kit/README.txt" "$K/"
chmod +x "$K/Build RetroArch (Linux).sh" "$K"/builder/*.sh

# the compiler (without debugger, Fortran, docs) and the C library it links with (headers and libraries; no locale/gconv data)
L="$S/existing_toolchain_gcc_6.3.1_linaro"
mkdir -p "$L/bin" "$L/libexec" "$L/lib" "$L/arm-linux-gnueabihf"
for f in "$LIN"/bin/arm-linux-gnueabihf-*; do case "$f" in *gdb*|*gfortran*|*gcov*|*dwp*|*gprof*|*addr2line*|*elfedit*) ;; *) cp -a "$f" "$L/bin/" ;; esac; done
cp -a "$LIN/libexec" "$L/"; rm -f "$L"/libexec/gcc/arm-linux-gnueabihf/*/f951
cp -a "$LIN/lib/gcc" "$L/lib/"; cp -a "$LIN"/lib/lib{gmp,mpc,mpfr}* "$L/lib/" 2>/dev/null || true
cp -a "$LIN/arm-linux-gnueabihf/include" "$L/arm-linux-gnueabihf/"
mkdir -p "$L/arm-linux-gnueabihf/bin"; cp -a "$LIN"/arm-linux-gnueabihf/bin/* "$L/arm-linux-gnueabihf/bin/" 2>/dev/null || true
cp -a "$LIN/arm-linux-gnueabihf/lib" "$L/arm-linux-gnueabihf/lib"
rm -rf "$L"/arm-linux-gnueabihf/lib/{debug,*.a.gdb*} 2>/dev/null || true
C="$LIN/arm-linux-gnueabihf/libc"; D="$L/arm-linux-gnueabihf/libc"; mkdir -p "$D"
cp -a "$C/usr" "$D/"; cp -a "$C/lib" "$D/"; [ -d "$C/sbin" ] || true
rm -rf "$D"/usr/share "$D"/usr/lib/locale "$D"/usr/lib/gconv "$D"/usr/libexec "$D"/usr/bin "$D"/usr/sbin "$D"/sbin 2>/dev/null || true

# the device's libraries: what the build links, and what those need in turn
RE="$LIN/bin/arm-linux-gnueabihf-readelf"
SEED="libc.so.6 libm.so.6 libpthread.so.0 libdl.so.2 librt.so.1 libgcc_s.so.1 libstdc++.so.6 libz.so.1 libasound.so.2 libudev.so.1 libgbm.so libdrm.so.2 libGLESv2.so libMali.so libEGL.so libGLESv1_CM.so libSDL2-2.0.so.0 libutil.so.1 libresolv.so.2 libnsl.so.1"
DONE=" "; QUEUE="$SEED"
while [ -n "${QUEUE# }" ]; do
    set -- $QUEUE; f="$1"; shift; QUEUE="$*"
    case "$DONE" in *" $f "*) continue ;; esac; DONE="$DONE$f "
    [ -e "$DEV/$f" ] || continue
    cp -aL "$DEV/$f" "$S/libraries_from_pandoradx/$f"
    for n in $("$RE" -d "$DEV/$f" 2>/dev/null | sed -n 's/.*Shared library: \[\(.*\)\]/\1/p'); do QUEUE="$QUEUE $n"; done
done
cp -aL "$DEV"/ld-*.so* "$S/libraries_from_pandoradx/" 2>/dev/null || true

# the API headers (declarations only)
for f in KHR EGL GLES2 GLES3 gbm.h libdrm xf86drm.h xf86drmMode.h alsa libudev.h zlib.h zconf.h; do
    for d in /usr/include "$TC/ports/.cache/zlib-inc"; do [ -e "$d/$f" ] && { cp -rL "$d/$f" "$S/include/"; break; }; done
done
find "$K" -xtype l -delete
du -sh "$K" "$S" "$L" "$S/libraries_from_pandoradx"

rm -f "$OUT"/retroarch-builder-{linux.tar.gz,windows.zip,mac.zip}
tar -C "$STAGE" -czf "$OUT/retroarch-builder-linux.tar.gz" retroarch-builder
W="$STAGE/win"; mkdir -p "$W"; cp -rL "$K" "$W/"; ( cd "$W" && zip -qr -X "$OUT/retroarch-builder-windows.zip" retroarch-builder )
M="$STAGE/mac"; mkdir -p "$M"; cp -rL "$K" "$M/"; rm -f "$M/retroarch-builder/Build RetroArch (Windows).bat"
cp "$REPO/kit/Build RetroArch (Mac).command" "$M/retroarch-builder/"; chmod +x "$M/retroarch-builder/Build RetroArch (Mac).command"
( cd "$M" && zip -qr "$OUT/retroarch-builder-mac.zip" retroarch-builder )
ls -l "$OUT"/retroarch-builder-*
