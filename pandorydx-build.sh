#!/usr/bin/env bash
# pandorydx-build.sh: build the latest STABLE RetroArch release plus as many libretro cores as
# will build, for the Pandory DX (Cortex-A7 NEON hard-float, Mali-400 GLES2, KMS/EGL), and
# package them as retroarch.zip in the Pandory DX layout (porting playbook, section 13).
#
#   ./pandorydx-build.sh                  everything: RetroArch + cores + package
#   ./pandorydx-build.sh --ra-only        only RetroArch
#   ./pandorydx-build.sh --package-only   only re-make the zip from what is already built (text changes: overrides, launcher, README)
#   ./pandorydx-build.sh --cores-only     only the cores
#   ./pandorydx-build.sh --cores "snes9x fceumm"   a custom core list (names as in libretro-super)
#   ./pandorydx-build.sh --recipe         use libretro-super's own cores-linux-arm7neonhf list
#   ./pandorydx-build.sh --ra-ref v1.22.2 pin RetroArch to a tag (default: newest vX.Y.Z tag)
#   ./pandorydx-build.sh --no-package     build only, no zip
#
# Toolchain: Linaro GCC 6.3.1 in /opt/pandorydx (override with PANDORYDX_ROOT=...), linked against the
# device's own libraries. Runs on your Linux PC, not on the device.
# Needs next to this script: Makefile.pandorydx and audit_pkg.sh. Needs: git make zip unzip.
# Output (in $OUT, default ./out): retroarch.zip, retroarch-pandory.patch, versions.lock,
#                                  BUILD_REPORT.txt, and the loose retroarch + cores/ it was made from.
#
# "Stable": RetroArch is built from its newest release tag. Cores have no release process of
# their own (libretro-super builds their default branch, which is what the libretro buildbot
# calls "latest"), so cores are the current default-branch commit, recorded in versions.lock.
#
# Cores with a dynamic recompiler (pcsx_rearmed ari64, picodrive's ARM asm and SH2/SVP recompilers,
# gpsp) are checked BEFORE they are built: the script asks each core's own Makefile what it will
# choose for this platform and skips the core, with a message, if it would build without its
# recompiler. picodrive is built with platform "...-armasm-..." because without it its Makefile
# sets NO_ARM_ASM=1 (no ARM asm, no Cyclone, no SVP recompiler).

set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ---------- settings (environment overrides) ----------
# In the user kit the toolchain pieces are in ../sdk (next to builder/); otherwise the toolchain checkout.
if [ -z "${PANDORYDX_ROOT:-}" ]; then
	if [ -d "$HERE/../sdk/existing_toolchain_gcc_6.3.1_linaro" ]; then PANDORYDX_ROOT="$(cd "$HERE/../sdk" && pwd)"; else PANDORYDX_ROOT=/opt/pandorydx; fi
fi
SYSROOT="${SYSROOT:-}"                    # default: the Linaro sysroot
WORK="${WORK:-$PWD/work}"
OUT="${OUT:-$PWD/out}"
JOBS="${JOBS:-$(nproc 2>/dev/null || echo 2)}"
PANDORY_FASTMATH="${PANDORY_FASTMATH:-0}"  # 1 adds -ffast-math to the cores (can change emulation results)
HOST_TEST="${HOST_TEST:-0}"                # 1 = build for this PC (only to test this script)
GAME=retroarch                             # folder / zip / launcher name (lowercase, no spaces)

# The short list of cores is in cores.txt next to this script (name | system | y = chosen by default); "all" means that list.
DEFAULT_CORES=""
if [ -f "$HERE/cores.txt" ]; then
	DEFAULT_CORES="$(grep -v '^#' "$HERE/cores.txt" | cut -d'|' -f1 | tr -d ' ' | grep -v '^$' | tr '\n' ' ')"
fi

# ---------- options ----------
DO_RA=1; DO_CORES=1; DO_PACKAGE=1; CORES=""; USE_RECIPE=0; RA_REF=""
while [ $# -gt 0 ]; do
	case "$1" in
		--ra-only) DO_CORES=0 ;;
		--package-only) DO_RA=0; DO_CORES=0 ;;
		--cores-only) DO_RA=0 ;;
		--no-package) DO_PACKAGE=0 ;;
		--cores) CORES="$2"; shift ;;
		--recipe) USE_RECIPE=1 ;;
		--ra-ref) RA_REF="$2"; shift ;;
		-h|--help) sed -n 2,30p "$0"; exit 0 ;;
		*) echo "unknown option: $1" >&2; exit 2 ;;
	esac
	shift
done

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die() { echo "ERROR: $*" >&2; exit 1; }

# ---------- toolchain: Linaro GCC 6.3.1 from the toolchain checkout (CLAUDE.md section 3) ----------
LINARO="$PANDORYDX_ROOT/existing_toolchain_gcc_6.3.1_linaro"
DEVLIBS="$PANDORYDX_ROOT/libraries_from_pandoradx"     # the device's real libraries: what we link against
DEVINC="$WORK/devinc"                                  # API headers the Linaro sysroot lacks (the kit has them in sdk/include)
[ -f "$PANDORYDX_ROOT/include/EGL/egl.h" ] && DEVINC="$PANDORYDX_ROOT/include"
LINKLIBS="$WORK/devlibs"                               # unversioned link names (libEGL.so -> libMali.so)
if [ "$HOST_TEST" = 1 ]; then
	export CC="${CC:-gcc}" CXX="${CXX:-g++}" STRIP="${STRIP:-strip}" AR="${AR:-ar}"
	TARGET_PLATFORM="unix"
else
	T="$LINARO/bin/arm-linux-gnueabihf"
	SYSROOT="${SYSROOT:-$LINARO/arm-linux-gnueabihf/libc}"
	CPUFLAGS="-mcpu=cortex-a7 -mtune=cortex-a7 -mfpu=neon-vfpv4 -mfloat-abi=hard"
	# One set of flags for RetroArch and every core: -O3, Cortex-A7 tuning, NEON-VFPv4, hard float.
	# No -ffast-math (changes emulation results unless PANDORY_FASTMATH=1) and no LTO (playbook 5.1).
	OPTFLAGS="-O3 -fomit-frame-pointer -fno-semantic-interposition -ffunction-sections -fdata-sections"
	export CC="$T-gcc --sysroot=$SYSROOT -isystem $DEVINC" CXX="$T-g++ --sysroot=$SYSROOT -isystem $DEVINC"
	export AR="$T-gcc-ar" STRIP="$T-strip" RANLIB="$T-gcc-ranlib" LD="$T-ld" OBJCOPY="$T-objcopy"
	# libretro-super turns this into the target "unix-armv7-hardfloat-neon", which the cores'
	# own Makefiles understand. (ARM_NEON / ARM_HARDFLOAT are NOT exported: they would append
	# "-neon" and "-hardfloat" to a name that already has both.)
	export platform=linux-armv7-neon
	TARGET_PLATFORM="unix-armv7-hardfloat-neon"
	export CFLAGS="$OPTFLAGS $CPUFLAGS"
	[ "$PANDORY_FASTMATH" = 1 ] && CFLAGS="$CFLAGS -ffast-math"
	export CXXFLAGS="$CFLAGS"
	export LDFLAGS="-Wl,--gc-sections -L$LINKLIBS -L$DEVLIBS -Wl,-rpath-link,$DEVLIBS -Wl,--allow-shlib-undefined"
fi

# Cores that need a different platform string than the default, and why:
#  picodrive: the generic ARM branch of its Makefile sets NO_ARM_ASM=1 unless the platform
#             name contains "armasm" (that switches off ARM asm, Cyclone, DrZ80, the SVP recompiler).
declare -A CORE_PLATFORM=()
[ "$HOST_TEST" != 1 ] && CORE_PLATFORM[picodrive]="unix-armv7-armasm-hardfloat-neon"
#  mame2000: its Makefile only knows "unix" (x86 assembler unless ARM=1, set in build_cores); a longer name falls into its Windows branch.
[ "$HOST_TEST" != 1 ] && CORE_PLATFORM[mame2000]="unix"
for c in "${!CORE_PLATFORM[@]}"; do export "libretro_${c}_build_platform=${CORE_PLATFORM[$c]}"; done

[ "$HOST_TEST" = 1 ] || [ -x "$LINARO/bin/arm-linux-gnueabihf-gcc" ] || die "Linaro compiler not found in $LINARO (set PANDORYDX_ROOT to the toolchain checkout)"
[ "$HOST_TEST" = 1 ] || [ -d "$DEVLIBS" ] || die "$DEVLIBS missing: libraries_from_pandoradx is part of the toolchain checkout"
need="git make bash sort"; [ "$DO_PACKAGE" = 1 ] && need="$need zip unzip"
for t in $need; do command -v $t >/dev/null || die "missing tool: $t"; done
[ -f "$HERE/Makefile.pandorydx" ] || die "Makefile.pandorydx must be next to this script"
[ "$DO_PACKAGE" = 1 ] && [ ! -f "$HERE/audit_pkg.sh" ] && die "audit_pkg.sh must be next to this script (or use --no-package)"

# API headers (EGL, GLES2, gbm, libdrm, alsa, libudev, zlib). The Linaro sysroot has none; they are only
# declarations, so the PC's copies serve (we still link the device's own libraries). zlib: the toolchain's
# own copy under ports/.cache/zlib-inc if there is one.
if [ "$HOST_TEST" != 1 ]; then
	mkdir -p "$LINKLIBS"
	if [ "$DEVINC" = "$WORK/devinc" ]; then mkdir -p "$DEVINC"
	for f in KHR EGL GLES2 GLES3 gbm.h libdrm xf86drm.h xf86drmMode.h alsa libudev.h; do
		[ -e "/usr/include/$f" ] && ln -sfn "/usr/include/$f" "$DEVINC/$f"
	done
	for f in zlib.h zconf.h; do
		for d in "$PANDORYDX_ROOT/ports/.cache/zlib-inc" /usr/include; do [ -e "$d/$f" ] && { ln -sfn "$d/$f" "$DEVINC/$f"; break; }; done
	done
	fi
	miss=""
	for h in EGL/egl.h GLES2/gl2.h gbm.h libdrm/drm.h xf86drm.h alsa/asoundlib.h libudev.h zlib.h; do
		[ -e "$DEVINC/$h" ] || miss="$miss $h"
	done
	[ -z "$miss" ] || die "missing API headers:$miss. On Manjaro: sudo pacman -S --needed mesa libdrm alsa-lib systemd-libs zlib"
	# the device ships libMali.so under the names libEGL/libGLESv2/libgbm: give the linker the unversioned names
	[ -e "$LINKLIBS/libEGL.so" ] || ln -sfn "$DEVLIBS/libMali.so" "$LINKLIBS/libEGL.so"
fi

mkdir -p "$WORK" "$OUT/cores" "$OUT/lock.d"
REPORT="$OUT/BUILD_REPORT.txt"; : > "$REPORT"
note() { echo "$*" | tee -a "$REPORT"; }

# ---------- RetroArch (latest stable tag) ----------
build_retroarch() {
	if [ -z "$RA_REF" ]; then
		RA_REF="$(git ls-remote --tags --refs https://github.com/libretro/RetroArch.git \
			| sed 's|.*refs/tags/||' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -1)"
		[ -n "$RA_REF" ] || die "could not find a RetroArch release tag (network?)"
	fi
	log "RetroArch: $RA_REF"
	local d="$WORK/retroarch"
	if [ -d "$d/.git" ] && [ "$(git -C "$d" describe --tags --exact-match 2>/dev/null)" = "$RA_REF" ]; then
		log "RetroArch $RA_REF already checked out"
	else
		rm -rf "$d"
		git clone --depth 1 --branch "$RA_REF" https://github.com/libretro/RetroArch.git "$d" || die "clone failed"
	fi
	# a reused checkout must be clean before the source patch goes on (it is applied every run)
	git -C "$d" reset -q 2>/dev/null; git -C "$d" checkout -q -- . 2>/dev/null; git -C "$d" clean -fdq 2>/dev/null
	cp "$HERE/Makefile.pandorydx" "$d/"
	if [ -f "$HERE/retroarch-pandorydx-source.patch" ]; then
		git -C "$d" apply "$HERE/retroarch-pandorydx-source.patch" || die "retroarch-pandorydx-source.patch does not apply to RetroArch $RA_REF (a newer RetroArch moved the code: the patch needs a look)"
		note "retroarch: applied retroarch-pandorydx-source.patch (keyboard-as-joystick driver pdxkbd, volume starts at -22 dB)"
	fi
	local extra=""
	if [ "$HOST_TEST" = 1 ]; then extra="HOST_CHECK=1 HAVE_NEON=0 HAVE_FLOATHARD=0"; fi
	[ "$HOST_TEST" != 1 ] && extra="$extra SYSROOT=$SYSROOT DEVINC=$DEVINC DEVLIBS=$DEVLIBS PANDORYDX_ROOT=$PANDORYDX_ROOT"
	( cd "$d" && make -f Makefile.pandorydx clean >/dev/null 2>&1
	  make -f Makefile.pandorydx -j"$JOBS" STRIP_BIN=0 $extra > "$WORK/retroarch-build.log" 2>&1 ) \
		|| { note "retroarch $RA_REF: BUILD FAILED (see $WORK/retroarch-build.log; last lines below)"; \
		     tail -15 "$WORK/retroarch-build.log" | tee -a "$REPORT"; return 1; }
	cp "$d/retroarch" "$OUT/retroarch.unstripped"      # kept outside the zip, for reading crash addresses
	cp "$d/retroarch" "$OUT/retroarch"
	"$STRIP" "$OUT/retroarch" 2>/dev/null
	echo "$RA_REF $(git -C "$d" rev-parse HEAD)" > "$OUT/lock.d/retroarch"
	# the patch of what we changed against the pristine release (rule 3): the added Makefile
	( cd "$d" && git add -N Makefile.pandorydx \
	  && for f in $(sed -n 's|^+++ b/||p' "$HERE/retroarch-pandorydx-source.patch" 2>/dev/null); do git add -N "$f" 2>/dev/null; done \
	  && git diff --no-color ) > "$OUT/retroarch-pandory.patch"
	note "retroarch $RA_REF: ok ($(stat -c %s "$OUT/retroarch") bytes stripped)"
}

# ---------- dynarec check (before building a core that has a recompiler) ----------
# Asks the core's own Makefile what it resolves to for this platform. Needs the target compiler.
dynarec_check() {   # $1 = core name; return 0 = ok or not applicable
	local c="$1" d="$SUP/libretro-$1" mk plat out
	case "$c" in pcsx_rearmed|picodrive|gpsp) ;; *) return 0 ;; esac
	[ "$HOST_TEST" = 1 ] && return 0
	[ -d "$d" ] || return 0
	mk=Makefile.libretro; [ -f "$d/$mk" ] || mk=Makefile
	plat="${CORE_PLATFORM[$c]:-$TARGET_PLATFORM}"
	out="$(cd "$d" && make -f "$mk" -pn platform="$plat" CC="$CC" CXX="$CXX" CFLAGS="$CFLAGS" 2>/dev/null)"
	local why=""
	case "$c" in
		pcsx_rearmed)   # ari64 = the ARM recompiler; neon GPU
			echo "$out" | grep -q '^DYNAREC = ari64' || why="DYNAREC is not ari64"
			echo "$out" | grep -q '^BUILTIN_GPU = neon' || why="$why; BUILTIN_GPU is not neon" ;;
		picodrive)      # no NO_ARM_ASM, Cyclone and the SVP recompiler on
			echo "$out" | grep -q '^NO_ARM_ASM = 1' && why="NO_ARM_ASM=1 (no ARM asm, Cyclone or SVP recompiler)"
			echo "$out" | grep -q '^use_cyclone = 1' || why="$why; use_cyclone is not 1"
			echo "$out" | grep -q '^use_svpdrc = 1' || why="$why; use_svpdrc is not 1" ;;
		gpsp)           # the ARM recompiler
			echo "$out" | grep -q '^HAVE_DYNAREC := 1' || why="HAVE_DYNAREC is not 1"
			echo "$out" | grep -q '^CPU_ARCH := arm$' || why="$why; CPU_ARCH is not arm" ;;
	esac
	if [ -n "$why" ]; then
		note "$c: SKIPPED, would build without its dynamic recompiler on platform '$plat': $why"
		return 1
	fi
	note "$c: dynarec check ok on platform '$plat'"
	return 0
}

# picodrive: its Cyclone 68k generator is a program that must RUN during the build, so it has to be
# built for this PC. picodrive asks for the host gcc, but libretro-super passes CC=<cross compiler>
# on the make command line, which overrides that, and the ARM generator then fails to run
# ("cyclone_gen: Syntax error"). So Cyclone.s is generated here with the host compiler first;
# the cross build then finds it up to date and uses it.
pre_picodrive() {
	[ "$HOST_TEST" = 1 ] && return 0
	local d="$SUP/libretro-picodrive" plat="${CORE_PLATFORM[picodrive]}" v6
	[ -d "$d/cpu/cyclone" ] || return 0
	command -v gcc >/dev/null && command -v g++ >/dev/null || { note "picodrive: SKIPPED, needs the host gcc and g++ (build-essential) to generate Cyclone.s"; return 1; }
	v6="$(cd "$d" && make -f Makefile.libretro -pn platform="$plat" CC="$CC" 2>/dev/null | sed -n 's/^HAVE_ARMv6 *:\?= *//p' | head -1)"
	( cd "$d" && rm -f cpu/cyclone/Cyclone.s \
	  && export CC=gcc CXX=g++ CFLAGS=-O2 CXXFLAGS=-O2 CPPFLAGS= LDFLAGS= && unset MAKEFLAGS MAKELEVEL \
	  && make -C cpu/cyclone clean >/dev/null 2>&1 \
	  && make -C cpu/cyclone CONFIG_FILE=../cyclone_config.h HAVE_ARMv6="$v6" ) > "$WORK/core-picodrive-cyclone.log" 2>&1 \
	  && [ -s "$d/cpu/cyclone/Cyclone.s" ] || { note "picodrive: SKIPPED, Cyclone.s generation failed (log: $WORK/core-picodrive-cyclone.log)"; return 1; }
	note "picodrive: Cyclone.s generated with the host compiler (HAVE_ARMv6='$v6')"
}

# ---------- cores that need more than libretro-super's own recipe ----------
# snes9x2010: its Makefile says "no libm needed", but bsx.c calls ceilf and rthreads.c uses pthreads.
declare -A CORE_EXTRA_LDFLAGS=( [snes9x2010]="-lm -lpthread" )
# mgba and hatari: upstream dropped the libretro Makefile, they are CMake projects now (cmake_core below).
CMAKE_CORES=" mgba hatari "

# CMake cores: configure with the same compiler and flags as the Makefile cores, build the one libretro target,
# and put the .so where the Makefile cores' output goes (libretro-super/dist/unix).
cmake_core() {   # $1 = core name; return 0 = built
	local c="$1" d="$SUP/libretro-$1" bd target args z
	command -v cmake >/dev/null || { echo "cmake is not installed"; return 1; }
	bd="$d/build-pdx"; rm -rf "$bd"
	local cf="--sysroot=$SYSROOT $CPUFLAGS -O3 -fomit-frame-pointer -ffunction-sections -fdata-sections"
	[ "$HOST_TEST" = 1 ] && cf="-O2"
	args=(-S "$d" -B "$bd" -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_FLAGS="$cf" -DCMAKE_CXX_FLAGS="$cf"
	      -DCMAKE_EXE_LINKER_FLAGS="$LDFLAGS" -DCMAKE_SHARED_LINKER_FLAGS="$LDFLAGS" -DCMAKE_MODULE_LINKER_FLAGS="$LDFLAGS")
	if [ "$HOST_TEST" != 1 ]; then
		args+=(-DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=arm
		       -DCMAKE_C_COMPILER="$T-gcc" -DCMAKE_CXX_COMPILER="$T-g++" -DCMAKE_AR="$T-gcc-ar" -DCMAKE_RANLIB="$T-gcc-ranlib"
		       -DCMAKE_FIND_ROOT_PATH="$SYSROOT" -DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER
		       -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY)
	fi
	case "$c" in
		mgba)   # core only: no Qt/SDL/GL front ends, no zip libraries (RetroArch unpacks zips itself)
			target=mgba_libretro
			args+=(-DBUILD_LIBRETRO=ON -DBUILD_QT=OFF -DBUILD_SDL=OFF -DBUILD_GL=OFF -DBUILD_GLES2=OFF -DBUILD_GLES3=OFF
			       -DBUILD_STATIC=OFF -DBUILD_SHARED=OFF -DUSE_EPOXY=OFF -DUSE_FFMPEG=OFF -DUSE_ZLIB=OFF -DUSE_PNG=OFF
			       -DUSE_LIBZIP=OFF -DUSE_MINIZIP=OFF -DUSE_SQLITE3=OFF -DUSE_LUA=OFF -DUSE_EDITLINE=OFF -DUSE_DISCORD_RPC=OFF
			       -DENABLE_SCRIPTING=OFF -DM_CORE_GBA=ON -DM_CORE_GB=ON -DSKIP_LIBRARY=ON
			       -DBUILD_TEST=OFF -DBUILD_SUITE=OFF -DBUILD_PERF=OFF -DBUILD_EXAMPLE=OFF) ;;
		hatari) # its own zlib (a static copy fetched by its CMake); no udev (the PC's headers would be found, the Linaro sysroot has none)
			target=hatari_libretro
			z="$bd/_deps"
			args+=(-DENABLE_LIBRETRO=ON -DENABLE_HATARI=OFF -DENABLE_TOOLS=OFF -DENABLE_STATIC_ZLIB=ON
			       -DCMAKE_DISABLE_FIND_PACKAGE_Udev=ON
			       -DCMAKE_C_FLAGS="$cf -isystem $z/zlib-src -isystem $z/zlib-build") ;;
		*) echo "no CMake recipe for $c"; return 1 ;;
	esac
	cmake "${args[@]}" || return 1
	cmake --build "$bd" --target "$target" -j "$JOBS" || return 1
	mkdir -p "$SUP/dist/unix"
	cp "$(find "$bd" -maxdepth 3 -name "${c}_libretro.so" | head -1)" "$SUP/dist/unix/${c}_libretro.so"
}

# submodules that hang or are empty in a shallow fetch: fill what the build really needs
fetch_extras() {
	case "$1" in
	vaporspec)	# only the libretro headers are used: take them from RetroArch's own libretro-common
		local d="$SUP/libretro-vaporspec/libretro-common"
		if [ -d "$SUP/libretro-vaporspec" ] && [ ! -f "$d/include/libretro.h" ]; then
			mkdir -p "$d"; cp -r "$WORK/retroarch/libretro-common/include" "$d/" 2>/dev/null
		fi ;;
	wasm4)	# only the wasm3 interpreter is used by the libretro build; a tarball works where a submodule clone stalls
		local d="$SUP/libretro-wasm4/runtimes/native/vendor/wasm3"
		if [ -d "$SUP/libretro-wasm4" ] && [ ! -f "$d/source/wasm3.h" ]; then
			mkdir -p "$d"
			curl -sL -m 120 https://github.com/wasm3/wasm3/archive/refs/heads/main.tar.gz | tar xz -C "$d" --strip-components=1 2>/dev/null
		fi ;;
	esac
}

# ---------- cores ----------
build_cores() {
	SUP="$WORK/libretro-super"
	if [ -d "$SUP/.git" ]; then git -C "$SUP" pull -q --ff-only || log "libretro-super: pull failed, using what is there"
	else git clone -q --depth 1 https://github.com/libretro/libretro-super.git "$SUP" || die "libretro-super clone failed"; fi
	echo "libretro-super $(git -C "$SUP" rev-parse HEAD)" > "$OUT/lock.d/libretro-super"

	if [ -n "$CORES" ]; then LIST="$CORES"
	elif [ "$USE_RECIPE" = 1 ]; then LIST="$(awk '{print $1}' "$SUP/recipes/linux/cores-linux-arm7neonhf")"
	else LIST="$DEFAULT_CORES"; fi
	LIST="$(echo $LIST | tr ' ' '\n' | grep -v '^$' | sort -u)"

	# keep only names libretro-super knows
	local known=""
	for c in $LIST; do
		if grep -q "libretro_${c}_\(git_url\|name\)" "$SUP"/rules.d/*.sh 2>/dev/null; then known="$known $c"
		else note "$c: SKIPPED, not a libretro-super core name"; fi
	done

	local ok=0 bad=0 n=0 total; total=$(echo $known | wc -w)
	for c in $known; do
		n=$((n+1)); log "[$n/$total] $c"
		local clog="$WORK/core-$c.log"
		# fetch first, so the dynarec check can read the core's Makefile
		# a stalled GitHub clone must not hang the whole run: 4 minutes, then once more
		( cd "$SUP" && export JOBS SHALLOW_CLONE=1 && { timeout 240 ./libretro-fetch.sh "$c" || { echo "fetch retry"; timeout 240 ./libretro-fetch.sh "$c"; }; } ) > "$clog" 2>&1
		fetch_extras "$c"
		if ! dynarec_check "$c"; then bad=$((bad+1)); continue; fi
		if [ "$c" = picodrive ] && ! pre_picodrive; then bad=$((bad+1)); continue; fi
		# prboom: old glibc keeps shm_open in librt, which the core's Makefile does not link
		# vecx: software renderer (HAS_GPU=0): no OpenGL needed, as on RetroFW
		# puae: its Makefile passes -Wstringop-overflow=0, which GCC 6 does not know (a throw-away checkout: drop the flag)
		if [ "$c" = puae ] && [ -f "$SUP/libretro-puae/Makefile" ]; then
			git -C "$SUP/libretro-puae" checkout -q -- Makefile 2>/dev/null
			sed -i 's/ *-Wstringop-overflow=0//' "$SUP/libretro-puae/Makefile"
		fi
		# mame2000: objects left from a build with another platform name are not -fPIC: start clean
		[ "$c" = mame2000 ] && find "$SUP/libretro-mame2000" -name '*.o' -delete 2>/dev/null
		# sameduck, simcp, openlara: their Makefiles only know the exact platform name "unix" and otherwise build a Windows .dll
		# without -fPIC: make "unix-armv7-..." count as unix (a throw-away checkout)
		for mk in "$SUP/libretro-sameduck/libretro/Makefile" "$SUP/libretro-simcp/Makefile" "$SUP/libretro-openlara/src/platform/libretro/Makefile"; do
			case "$mk" in */libretro-$c/*) ;; *) continue ;; esac
			[ -f "$mk" ] || continue
			git -C "$(dirname "$mk")" checkout -q -- "$(basename "$mk")" 2>/dev/null
			sed -i 's/^\(else \)\?ifeq (\$(platform), *unix)/\1ifneq (,$(findstring unix,$(platform)))/' "$mk"
		done
		case "$CMAKE_CORES" in
		*" $c "*)
			( cd "$SUP" && export JOBS && cmake_core "$c" ) >> "$clog" 2>&1 ;;
		*)
		( cd "$SUP" && export JOBS SHALLOW_CLONE=1 NOCLEAN=0 && { [ "$c" = vecx ] && export HAS_GPU=0
		  [ "$c" = prboom ] && [ "$HOST_TEST" != 1 ] && export LDFLAGS="$LDFLAGS -lrt"
		  [ -n "${CORE_EXTRA_LDFLAGS[$c]:-}" ] && export LDFLAGS="$LDFLAGS ${CORE_EXTRA_LDFLAGS[$c]}"
		  [ "$c" = openlara ] && export GLES=1   # OpenGL ES 2 (the Mali has no desktop GL)
		  [ "$c" = mame2000 ] && [ "$HOST_TEST" != 1 ] && export ARM=1; ./libretro-build.sh "$c"; } ) >> "$clog" 2>&1 ;;
		esac
		local so
		so="$(find "$SUP/dist" "$SUP/libretro-$c" -maxdepth 3 -name "${c}_libretro.so" -newer "$SUP/libretro-config.sh" 2>/dev/null | head -1)"
		[ -z "$so" ] && so="$(find "$SUP" -maxdepth 4 -name "${c}_libretro.so" 2>/dev/null | head -1)"
		# some Makefiles name the file otherwise (simcp: libretro-simcp.so): take the one .so the build made in the core's folder
		[ -z "$so" ] && so="$(find "$SUP/libretro-$c" -maxdepth 3 -name "*.so" -newer "$SUP/libretro-config.sh" 2>/dev/null | head -1)"
		if [ -n "$so" ] && [ -s "$so" ]; then
			cp "$so" "$OUT/cores/${c}_libretro.so"; "$STRIP" "$OUT/cores/${c}_libretro.so" 2>/dev/null
			[ -d "$SUP/libretro-$c/.git" ] && echo "$c $(git -C "$SUP/libretro-$c" rev-parse HEAD 2>/dev/null)" > "$OUT/lock.d/core-$c"
			ok=$((ok+1))
		else
			# the first real error of the log (not its last line, which is only the packaging step), and a copy of the log that
			# survives the clean-up
			why="$(grep -m1 -E 'CMake Error|fatal error|error:|undefined reference|No such file or directory|Could not find|\*\*\* ' "$clog" 2>/dev/null | cut -c1-200)"
			mkdir -p "$OUT/logs" && cp "$clog" "$OUT/logs/core-$c.log" 2>/dev/null
			note "$c: BUILD FAILED: ${why:-no error line found, see the log}  (log: logs/core-$c.log)"
			if grep -q 'liblcf\|Could not find a package configuration' "$clog" 2>/dev/null; then
				note "$c: needs another library (not in the kit's toolchain), so it cannot be built here"
			fi
			bad=$((bad+1))
		fi
	done
	note "cores: $ok built, $bad failed or skipped, of $total tried"

	# core info files (names, supported extensions), for the cores in cores/
	local info="$WORK/libretro-core-info"
	if [ -d "$info/.git" ]; then git -C "$info" pull -q --ff-only; else git clone -q --depth 1 https://github.com/libretro/libretro-core-info.git "$info"; fi
	for so in "$OUT"/cores/*_libretro.so; do
		[ -e "$so" ] || continue
		b="$(basename "$so" .so)"; [ -f "$info/$b.info" ] && cp "$info/$b.info" "$OUT/cores/"
	done
	echo "libretro-core-info $(git -C "$info" rev-parse HEAD 2>/dev/null)" > "$OUT/lock.d/core-info"
}

# ---------- packaging (playbook section 13) ----------
package() {
	[ -f "$OUT/retroarch" ] || { note "package: no $OUT/retroarch (build it first), not packaging"; return 1; }
	ls "$OUT"/cores/*_libretro.so >/dev/null 2>&1 || note "package: warning, no cores in $OUT/cores"
	local RA_SRC="$WORK/retroarch" S="$WORK/stage/$GAME" GD GDIR="$WORK/stage/$GAME/pandory/$GAME"
	rm -rf "$WORK/stage"
	mkdir -p "$GDIR/userdata/retroarch/cores" "$GDIR/userdata/retroarch/autoconfig/pdxkbd" "$GDIR/licenses" "$S/roms_pandory/scripts"
	cp "$OUT/retroarch" "$GDIR/retroarch"
	cp "$OUT"/cores/* "$GDIR/userdata/retroarch/cores/" 2>/dev/null
	# a build-machine path in a shipped binary is a packaging error: say so
	if strings "$GDIR/retroarch" 2>/dev/null | grep -q "$WORK"; then note "package: WARNING the shipped retroarch contains the path $WORK"; fi

	# licences: RetroArch's own, and each shipped core's (rule: add them every time)
	[ -f "$RA_SRC/COPYING" ] && cat "$RA_SRC/COPYING" > "$GDIR/LICENSE.txt"
	for so in "$GDIR"/userdata/retroarch/cores/*_libretro.so; do
		[ -e "$so" ] || continue
		c="$(basename "$so" _libretro.so)"; lf=""
		for f in LICENSE LICENSE.md LICENSE.txt COPYING COPYING.txt LICENCE; do
			[ -f "$SUP/libretro-$c/$f" ] && { lf="$SUP/libretro-$c/$f"; break; }
		done
		if [ -n "$lf" ]; then cat "$lf" > "$GDIR/licenses/$c-license.txt"; else echo "no licence file found in the $c source tree; see its .info file and upstream" > "$GDIR/licenses/$c-license.txt"; fi
	done

	# the default config (copied to retroarch.cfg on first start), the launcher, the README
	write_overrides > "$GDIR/retroarch.overrides.cfg"
	write_layout > "$GDIR/retroarch.layout.cfg"
	mkdir -p "$GDIR/userdata/retroarch/config/Snes9x"
	write_snes_core_cfg > "$GDIR/userdata/retroarch/config/Snes9x/Snes9x.cfg"
	mkdir -p "$GDIR/layouts"
	write_snes_core_cfg > "$GDIR/layouts/snes9x.cfg"
	write_core_map > "$GDIR/core_map.txt"
	grep -v '^[[:space:]]*#' "$HERE/cores.txt" | cut -d'|' -f1 | sed 's/[[:space:]]//g' | grep -v '^$' > "$GDIR/core_priority.txt"
	write_joypad_profile > "$GDIR/userdata/retroarch/autoconfig/pdxkbd/Pandory DX Keyboard.cfg"
	write_launcher > "$S/roms_pandory/scripts/$GAME.sh"
	[ -f "$HERE/redirect.sh" ] && cp "$HERE/redirect.sh" "$S/roms_pandory/scripts/redirect.sh"
	[ -f "$HERE/redirect.sh" ] && cp "$HERE/redirect.sh" "$S/roms_pandory/scripts/redirect_off.sh"
	local rav; rav="$(cut -d' ' -f1 "$OUT/lock.d/retroarch" 2>/dev/null)"
	write_readme "${rav:-unknown}" > "$GDIR/README.txt"
	cat "$OUT"/lock.d/* > "$OUT/versions.lock" 2>/dev/null
	cat "$OUT/versions.lock" > "$GDIR/versions.lock.txt"

	[ -f "$S/roms_pandory/scripts/redirect.sh" ] && chmod 755 "$S/roms_pandory/scripts/redirect.sh"
	[ -f "$S/roms_pandory/scripts/redirect_off.sh" ] && chmod 755 "$S/roms_pandory/scripts/redirect_off.sh"
	chmod 755 "$GDIR/retroarch" "$GDIR"/userdata/retroarch/cores/*.so "$S/roms_pandory/scripts/$GAME.sh"
	chmod 644 "$GDIR"/userdata/retroarch/cores/*.info 2>/dev/null
	rm -f "$OUT/$GAME.zip"
	( cd "$WORK/stage" && zip -q -r -X "$OUT/$GAME.zip" "$GAME" ) || { note "package: zip failed"; return 1; }
	note "package: $OUT/$GAME.zip ($(stat -c %s "$OUT/$GAME.zip") bytes)"
	if sh "$HERE/audit_pkg.sh" "$OUT/$GAME.zip" | tee -a "$REPORT" | tail -1 | grep -q 'AUDIT OK'; then :; else note "package: AUDIT FAILED, see lines above (do not deliver this zip without saying so)"; fi
}

write_overrides() {
cat <<'EOF'
# Applied on top of the box's own RetroArch settings on every start (--appendconfig). Only what was asked for;
# everything else (keys, video, sound device, folders) stays as the box has it. Edit retroarch.cfg for the rest.
# ~ is the game folder (the launcher sets HOME to it).
# Our cores and their .info files:
libretro_directory = "~/userdata/retroarch/cores"
libretro_info_path = "~/userdata/retroarch/cores"
# The CC resampler is the cheap one (NEON assembly); the default "sinc" costs a lot of CPU on a Cortex-A7.
audio_resampler = "CC"
# Rewind on, with exactly RetroArch's own RetroFW values: 1 MiB buffer (in bytes), one snapshot every 6 frames.
# The desktop default (20 MiB, every frame) made SNES slow here. Smaller granularity = smoother but slower.
rewind_enable = "true"
rewind_granularity = "6"
rewind_buffer_size = "1048576"
rewind_buffer_size_step = "1"
# RetroAchievements on. Needs the network (USB Ethernet) and a login (menu: Settings > Achievements).
# Hardcore mode is off, because it forbids rewind and save states.
cheevos_enable = "true"
cheevos_hardcore_mode_enable = "false"
# No key layout here on purpose: when the stock menu starts a game (redirect) its own per-system layout stays
# (SNES, Neo Geo, ... as in pandory.xml / keymaps/), and the keyboard-as-joystick follows it. The layout for starting
# RetroArch on its own is in retroarch.layout.cfg.
# Hotkeys: hold 1 and press A quicksave, B quickload, C rewind (hold), D toggle cheats, E previous slot, F next slot.
input_enable_hotkey = "num1"
input_save_state = "a"
input_load_state = "b"
input_rewind = "c"
input_cheat_toggle = "d"
input_state_slot_decrease = "e"
input_state_slot_increase = "f"
# Hold 1 and press 2 opens/closes the RetroArch menu. Hold 1 and press Down quits RetroArch.
# The quit is bound to the joystick button (RetroPad Down) and the hotkey modifier is Start on the joystick too, so
# that Down alone does nothing. It must NOT be a keyboard key: the menu reads the keyboard quit key without the
# modifier (a plain Down, Down quit the game). One press is enough (a deliberate chord).
input_menu_toggle = "num2"
# Hold Start (1) for 2 seconds also opens the menu: RetroArch's own gamepad combo (RetroFW uses one too; the cabinet has
# no Select, so not Start+Select). RetroArch allows the combo button to be the hotkey modifier as well.
# The stock menu's config has a combo for Down+Y+L+R and an odd menu button ("o"): both replaced here.
input_menu_toggle_gamepad_combo = "7"
input_menu_toggle_btn = "nul"
input_quit_gamepad_combo = "0"
input_exit_emulator = "nul"
input_enable_hotkey_btn = "3"
input_exit_emulator_btn = "5"
quit_press_twice = "false"
# No on-screen FPS or statistics (the stock menu's config switched them on).
fps_show = "false"
statistics_show = "false"
framecount_show = "false"
memory_show = "false"
# Keys that turn the displays on or switch fullscreen in the menu (read there even without the hotkey key): off.
input_fps_toggle = "nul"
input_toggle_fullscreen = "nul"
# The cabinet's keys are shown to RetroArch as two joysticks (driver "pdxkbd", built in; it reads the keys the
# configuration binds to the RetroPad buttons). The menu follows that joystick like the game does.
input_joypad_driver = "pdxkbd"
joypad_autoconfig_dir = "~/userdata/retroarch/autoconfig"
menu_unified_controls = "true"
# The joystick numbers of the keyboard-as-joystick driver are the RetroPad ids. The stock menu's per-game config (redirect)
# carries the joystick numbers of a real USB pad (A=3, X=2, Select=8, Start=9, ...), which win over the driver's own profile:
# button 4 (RetroPad A) then came out as Select (the coin) and Start as A. Both players are set here so every start agrees.
input_player1_b_btn = "0"
input_player1_y_btn = "1"
input_player1_select_btn = "2"
input_player1_start_btn = "3"
input_player1_up_btn = "4"
input_player1_down_btn = "5"
input_player1_left_btn = "6"
input_player1_right_btn = "7"
input_player1_a_btn = "8"
input_player1_x_btn = "9"
input_player1_l_btn = "10"
input_player1_r_btn = "11"
input_player1_l2_btn = "12"
input_player1_r2_btn = "13"
input_player1_l3_btn = "14"
input_player1_r3_btn = "15"
input_player2_b_btn = "0"
input_player2_y_btn = "1"
input_player2_select_btn = "2"
input_player2_start_btn = "3"
input_player2_up_btn = "4"
input_player2_down_btn = "5"
input_player2_left_btn = "6"
input_player2_right_btn = "7"
input_player2_a_btn = "8"
input_player2_x_btn = "9"
input_player2_l_btn = "10"
input_player2_r_btn = "11"
input_player2_l2_btn = "12"
input_player2_r2_btn = "13"
input_player2_l3_btn = "14"
input_player2_r3_btn = "15"
# RetroArch's own volume, as in the user's earlier build (the box's config has 0 dB, which was too loud). Raise or lower it in the menu.
audio_volume = "-22.000000"
# Sound as in the user's earlier RetroArch build, which had no static: ALSA with its own thread on the card hw:0,0.
# (The box's own config says tinyalsa, which this build does not contain.)
audio_driver = "alsathread"
audio_device = "hw:0,0"
EOF
}

write_joypad_profile() {
cat <<'EOF'
# Autoconfig profile for the built-in keyboard-as-joystick driver (pdxkbd). The button numbers are the RetroPad
# button ids, so "which key is which button" stays in the configuration (input_player1_*), not here.
input_driver = "pdxkbd"
input_device = "Pandory DX Keyboard"
input_b_btn = "0"
input_y_btn = "1"
input_select_btn = "2"
input_start_btn = "3"
input_up_btn = "4"
input_down_btn = "5"
input_left_btn = "6"
input_right_btn = "7"
input_a_btn = "8"
input_x_btn = "9"
input_l_btn = "10"
input_r_btn = "11"
input_l2_btn = "12"
input_r2_btn = "13"
input_l3_btn = "14"
input_r3_btn = "15"
EOF
}

write_layout() {
cat <<'EOF'
# Used only when RetroArch is started by its own launcher (retroarch.sh), where no stock menu has written a layout.
# The cabinet's button layout from the box's stock RetroArch config: RetroPad A=D B=A X=C Y=B L=E R=F, Start=1, Select=5.
# Per-core layouts (userdata/retroarch/config/<core>/) are looked up in the folder below.
rgui_config_directory = "~/userdata/retroarch/config"
input_player1_a = "d"
input_player1_b = "a"
input_player1_x = "c"
input_player1_y = "b"
input_player1_l = "e"
input_player1_r = "f"
input_player1_start = "num1"
input_player1_select = "num5"
input_player1_up = "up"
input_player1_down = "down"
input_player1_left = "left"
input_player1_right = "right"
input_player2_a = "n"
input_player2_b = "k"
input_player2_x = "m"
input_player2_y = "l"
input_player2_l = "o"
input_player2_r = "p"
input_player2_start = "num2"
input_player2_select = "num6"
input_player2_up = "pageup"
input_player2_down = "pagedown"
input_player2_left = "home"
input_player2_right = "end"
EOF
}

write_snes_core_cfg() {
cat <<'EOF'
# SNES layout of the cabinet (user's, from International Superstar Soccer Deluxe): key C = confirm (SNES A),
# key A = run (SNES Y), key B = pass (SNES B), key D = shoot (SNES X), E = L, F = R. Player 2 mirrors it with K to P.
# Used with the snes9x core when RetroArch is started by its own launcher.
input_player1_a = "c"
input_player1_b = "b"
input_player1_x = "d"
input_player1_y = "a"
input_player1_l = "e"
input_player1_r = "f"
input_player2_a = "m"
input_player2_b = "l"
input_player2_x = "n"
input_player2_y = "k"
input_player2_l = "o"
input_player2_r = "p"
EOF
}

write_core_map() {
cat <<'EOF'
# Used by redirect.sh (games started from the stock menu). Lines:  stock_core = our_core   (names without _libretro.so)
# Example (run our snes9x whenever the stock menu asks for snes9x2002):
#   snes9x2002 = snes9x
# A core of ours that the stock menu has never heard of is picked by itself from the game's file extension (the cores'
# .info files), in the order of core_priority.txt (first = preferred). Zip/7z games keep the core the menu asked for.
# Put  auto = off  on its own line to turn that off.
# Key layouts: layouts/<core>.cfg is applied when that core runs (layouts/snes9x.cfg = the ISSD layout).
EOF
}

write_launcher() {
cat <<'EOF'
#!/bin/sh
# RetroArch launcher for Pandory DX. Lives in <card>/roms_pandory/scripts/; RetroArch is in <card>/pandory/retroarch/.
# Starts the RetroArch menu; choose a core and a game there. Log: retroarch.log in the game folder
# (create an empty file named nolog there to turn it off, or one named debug for RetroArch's verbose log).
BIN_NAME="retroarch"
GAME_DIR=""
for DIR in \
    "/media/usb0/pandory/retroarch" \
    "/media/sdcard/pandory/retroarch" \
    "/mnt/sdcard/pandory/retroarch" \
    "/media/mmcblk1p1/pandory/retroarch"
do
    if [ -x "${DIR}/${BIN_NAME}" ]; then GAME_DIR="$DIR"; break; fi
done
if [ -z "$GAME_DIR" ]; then echo "ERROR: Could not find ${BIN_NAME}" >&2; exit 1; fi
cd "$GAME_DIR" || exit 1
for GOV in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
    echo performance > "$GOV" 2>/dev/null
done
if [ -e "${GAME_DIR}/nolog" ]; then LOG=/dev/null; else LOG="${GAME_DIR}/retroarch.log"; fi
echo "governor: $(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null)" > "$LOG"
echo "stack limit: $(ulimit -s), $(grep -E 'MemAvailable|MemFree' /proc/meminfo 2>/dev/null | head -1)" >> "$LOG"
# Sound (playbook 6.3 / 20.10): the stock sound setup first, then the stock card ("internal", as the stock RetroArch opens it).
[ -x /usr/bin/av_config_hp.sh ] && /usr/bin/av_config_hp.sh --set-playback internal >/dev/null 2>&1
amixer cset name='Playback Path' 'HP' >/dev/null 2>&1
AUDIODEV=internal; export AUDIODEV
HOLD=""; for P in $(fuser /dev/snd/pcmC*p 2>/dev/null); do case "$P" in *[!0-9]*) continue;; esac; HOLD="$HOLD $P($(cat /proc/$P/comm 2>/dev/null))"; done   # BusyBox fuser: no -v
echo "audio: /tmp/alsa_device.cfg = $(cat /tmp/alsa_device.cfg 2>/dev/null), AUDIODEV=$AUDIODEV, card held by:${HOLD:- nobody}" >> "$LOG"
echo "network: $(ls /sys/class/net 2>/dev/null | tr '\n' ' ')(RetroAchievements needs eth0 or similar: run load_usbeth.sh first)" >> "$LOG"
echo "volume: mixer at $(amixer cget name='Master Playback Volume' 2>/dev/null | sed -n 's/.*: values=//p')" >> "$LOG"
# folders RetroArch writes into (the paths in retroarch.cfg all start with ~ = this folder)
mkdir -p userdata/retroarch/autoconfig userdata/retroarch/overlay userdata/retroarch/playlists/builtin \
         userdata/retroarch/thumbnails userdata/retroarch/screenshots \
         data/retroarch/saves data/retroarch/states data/retroarch/logs data/retroarch/config tmp/remappings
# First start: take the box's own RetroArch settings as they are (cat, not cp: the stock PATH has its own cp),
# so all the user's defaults are kept. retroarch.overrides.cfg (shipped) is applied on top at every start.
if [ ! -f retroarch.cfg ]; then
    for STOCK in /data/retroarch/retroarch.cfg /usr/retroarch/retroarch.cfg /tmp/retroarch.cfg; do
        if [ -f "$STOCK" ]; then cat "$STOCK" > retroarch.cfg; echo "config: first start, copied $STOCK" >> "$LOG"; break; fi
    done
    [ -f retroarch.cfg ] || { : > retroarch.cfg; echo "config: no stock config found, RetroArch's own defaults" >> "$LOG"; }
fi
set -- ./"$BIN_NAME" --config "${GAME_DIR}/retroarch.cfg" --appendconfig "${GAME_DIR}/retroarch.overrides.cfg|${GAME_DIR}/retroarch.layout.cfg" --menu
if [ -e "${GAME_DIR}/debug" ]; then set -- "$@" --verbose; fi
HOME="$GAME_DIR" \
    "$@" >> "$LOG" 2>&1
EXIT_CODE=$?
echo "${BIN_NAME} exit code: $EXIT_CODE (128 + n: killed by signal n)" >> "$LOG"
unset BIN_NAME GAME_DIR DIR GOV LOG
exit "$EXIT_CODE"
EOF
}

write_readme() {   # $1 = RetroArch version
cat <<EOF
RetroArch $1 and libretro cores for the Pandory DX
==================================================

What it is: RetroArch ($1, https://github.com/libretro/RetroArch) built for the Pandory DX,
with libretro cores built from https://github.com/libretro/libretro-super.

Install: extract the zip onto the root of the card. This adds pandory/retroarch/ and
roms_pandory/scripts/retroarch.sh; start "retroarch" from the front end.

What you add yourself: your games and any BIOS files a core needs. Put BIOS files in
pandory/retroarch/system/ (create it) and choose the games from RetroArch's own file browser.

First start: the launcher copies the box's own RetroArch settings (/data/retroarch/retroarch.cfg, else
/usr/retroarch/retroarch.cfg) to retroarch.cfg here, so your usual settings and keys are kept, and makes the folders
RetroArch writes to (userdata/, data/, tmp/). Nothing is extracted. retroarch.overrides.cfg is applied on top at every
start (cores folder, CC resampler, rewind, achievements, the hotkeys below): edit that file to change them.

Controls
  Started from the stock menu with redirect on: each game keeps the stock menu's own layout for that system.
  Started with the "retroarch" launcher: the cabinet layout in retroarch.layout.cfg (RetroPad A=D B=A X=C Y=B L=E R=F,
  Start 1, Select 5; player 2 N K M L O P, Start 2, Select 6); the snes9x core uses the SNES layout in
  userdata/retroarch/config/Snes9x/Snes9x.cfg (C confirm, A run, B pass, D shoot, E L, F R).
  In both cases the keys are also shown to RetroArch as two joysticks, and the menu follows them.
  Hotkeys:
  Hold 1 and press 2: open/close the RetroArch menu. Hold 1 and press Down: quit RetroArch.
  Hold 1 and press: A = quicksave, B = quickload, C = rewind (keep holding it), D = cheats on/off,
  E = previous save slot, F = next save slot. (Rewind is on, with RetroFW's settings: one snapshot every 6 frames, 1 MiB buffer.)
  Hold 1 for 2 seconds (nothing else): open the RetroArch menu (RetroArch's "hold Start" combo).
  While 1 is held RetroArch keeps the game's buttons back after a moment (so the hotkeys do not also play), so a
  game that needs Start held down may not see it for long; a normal press of 1 reaches the game as Start.
  (Not tried on the device with this build.)

Sound: the box's sound settings are kept; only the resampler is changed to the cheap NEON one (audio_resampler = "CC").

RetroAchievements: switched on. It needs the network: run your load_usbeth.sh (USB Ethernet drivers in pandory/mods)
before starting RetroArch, and enter your RetroAchievements login under Settings > Achievements (or in retroarch.cfg).
Without a network the game just plays without achievements. Hardcore mode is off, so rewind and save states stay usable.

Redirect (optional, this session only): run "redirect" from the front end and every game the stock menu starts with
RetroArch runs with this RetroArch instead (your stock settings plus retroarch.overrides.cfg, our core of the same name).
Running "redirect" twice is harmless (it only switches on). Run "redirect_off" to switch it off; a power cycle also switches it off. It changes no file on the box: it only
bind-mounts a small wrapper over /usr/bin/retroarch in memory. If this RetroArch cannot start a game, the wrapper starts
the stock one instead. Log: redirect.log (and redirect-ra.log) in this folder.
Which core runs with the redirect on: (1) core_map.txt ("stock_core = our_core"), (2) our core with the same name as the one
the stock menu asked for, (3) a core of ours picked from the game's file extension (the cores' .info files, in the order of
core_priority.txt), so a core you add is used without editing anything; zip/7z games keep the menu's core, and "auto = off"
in core_map.txt turns step 3 off, (4) the stock core. layouts/<core>.cfg is applied when that core runs
(layouts/snes9x.cfg = the SNES layout C confirm/A, A Y, B B, D X, E L, F R).

Volume: RetroArch's volume is whatever the box's settings say (audio_volume in retroarch.cfg); the launcher logs the mixer level.

Files it creates: retroarch.cfg (your settings: delete it to reset), retroarch.log, userdata/, data/, tmp/.
Switches: an empty file named nolog in this folder turns the log off; one named debug adds RetroArch's verbose log.

The cores are in userdata/retroarch/cores/. Each is built from the default branch of its own repository at the
time of the build: versions.lock.txt lists every commit. Licences: LICENSE.txt (RetroArch, GPLv3) and licenses/
(one file per core; the cores' licences differ, some forbid commercial use).

Built with Linaro GCC 6.3.1 (-O3, Cortex-A7 NEON hard-float, glibc 2.26 symbols only), KMS/DRM + EGL + OpenGL ES 2, mbedTLS for https.
Not tested on the device: this package was made by a script; send retroarch.log if something fails.
EOF
}

[ "$DO_RA" = 1 ] && { build_retroarch || note "(RetroArch failed; continuing)"; }
SUP="$WORK/libretro-super"
[ "$DO_CORES" = 1 ] && build_cores
[ "$DO_PACKAGE" = 1 ] && package
cat "$OUT"/lock.d/* > "$OUT/versions.lock" 2>/dev/null
note "done. Output: $OUT   (not tested on the device)"
