#!/bin/bash
# Builds RetroArch and/or libretro cores for the Pandory DX on this PC (Linux). Press Enter at the questions for the usual choice.
#   ./"Build RetroArch (Linux).sh"                         asks what to build
#   ./"Build RetroArch (Linux).sh" --what ra|cores|both --ra-version v1.22.2 --cores "snes9x fceumm"|all --yes
# The result is in output/: copy the folders pandory and roms_pandory to the root of the Pandory's USB stick or SD card.
set -u
KIT="$(cd "$(dirname "$0")" && pwd)"
cd "$KIT" || exit 1
YES=0; WHAT=""; CORES=""; RAVER=""; EXTRA=""
while [ $# -gt 0 ]; do
    case "$1" in
        --yes) YES=1 ;;
        --what) WHAT="$2"; shift ;;
        --cores) CORES="$2"; shift ;;
        --ra-version) RAVER="$2"; shift ;;
        *) echo "unknown option: $1"; exit 2 ;;
    esac
    shift
done

echo "== RetroArch builder for the Pandory DX =="
echo

# 1. this computer: a 64-bit PC with Linux (the compiler in sdk/ is a 64-bit Linux program)
if [ "$(uname -m)" != "x86_64" ]; then echo "This builder runs on a 64-bit PC (x86_64); this is $(uname -m)."; exit 1; fi

# 2. the tools it uses from the system (installed with your permission)
missing=()
for c in git make gcc g++ cmake zip unzip python3 perl; do command -v "$c" > /dev/null 2>&1 || missing+=("$c"); done
if [ ${#missing[@]} -gt 0 ]; then
    if command -v apt-get > /dev/null 2>&1; then INSTALL="sudo apt-get update && sudo apt-get install -y build-essential git cmake zip unzip python3 perl"
    elif command -v pacman > /dev/null 2>&1; then INSTALL="sudo pacman -S --needed --noconfirm base-devel git cmake zip unzip python perl"
    elif command -v dnf > /dev/null 2>&1; then INSTALL="sudo dnf install -y gcc gcc-c++ make git cmake zip unzip python3 perl"
    elif command -v zypper > /dev/null 2>&1; then INSTALL="sudo zypper install -y gcc gcc-c++ make git cmake zip unzip python3 perl"
    else INSTALL=""; fi
    echo "Some tools the builder needs are not installed: ${missing[*]}"
    if [ -z "$INSTALL" ]; then echo "Please install them (git, make, gcc, g++, cmake, zip, unzip, python3, perl) and run this again."; exit 1; fi
    echo "They can be installed with:"
    echo "  $INSTALL"
    if [ "$YES" = 1 ]; then answer=y; else read -r -p "Install them now? (your password may be asked) [Y/n] " answer; fi
    case "${answer:-y}" in [Nn]*) echo "Nothing built."; exit 1 ;; *) bash -c "$INSTALL" || { echo "The install did not work; nothing built."; exit 1; } ;; esac
    echo
fi
ping -c1 -W3 github.com > /dev/null 2>&1 || echo "(Could not reach github.com: the builder downloads the newest RetroArch and cores, so it needs the internet.)"

# 3. what to build
CORELIST="$KIT/builder/cores.txt"
if [ -z "$WHAT" ]; then
    echo "What do you want to build?"
    echo "  1) RetroArch only"
    echo "  2) Cores only (the emulators RetroArch loads)"
    echo "  3) RetroArch and cores   [usual choice]"
    read -r -p "Choose 1, 2 or 3 [3]: " c
    case "${c:-3}" in 1) WHAT=ra ;; 2) WHAT=cores ;; *) WHAT=both ;; esac
    echo
fi

# 3a. the RetroArch version: the newest stable release unless you name another
RAREF=""
if [ "$WHAT" != cores ]; then
    TAGS="$(git ls-remote --tags --refs https://github.com/libretro/RetroArch.git 'v*' 2>/dev/null | sed 's|.*refs/tags/||' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -6)"
    LATEST="$(echo "$TAGS" | tail -1)"
    if [ -z "$LATEST" ]; then
        echo "(Could not read RetroArch's versions: is this PC online? The builder downloads the sources.)"
    elif [ -z "$RAVER" ]; then
        echo "Which RetroArch?"
        echo "  1) The newest stable release: $LATEST   [usual choice]"
        echo "  2) An earlier one: $(echo "$TAGS" | head -n -1 | tr '\n' ' ')"
        echo "     (the Pandory changes were made for v1.22.2: a much newer or older version may not build)"
        read -r -p "Choose 1 or 2 [1]: " c
        if [ "${c:-1}" = 2 ]; then read -r -p "Version (for example v1.22.0): " RAVER; else RAVER="$LATEST"; fi
    fi
    [ -n "$RAVER" ] && RAREF="$RAVER"
fi

# 3b. the cores: a list (builder/cores.txt) where typing a number switches that core on or off; Enter starts the build
if [ "$WHAT" != ra ] && [ -z "$CORES" ] && [ "$YES" = 1 ]; then
    CORES="$(grep "|y\$" "$CORELIST" | cut -d"|" -f1 | tr -d " " | tr "\n" " ")"
fi
if [ "$WHAT" != ra ] && [ -z "$CORES" ]; then
    NAMES=(); SYS=(); SEL=(); HEAD=()
    n=0; pending=""
    while IFS='|' read -r name system dflt; do
        case "$name" in '') continue ;; '## '*) pending="${name#\#\# }"; continue ;; '#'*) continue ;; esac
        n=$((n+1)); NAMES[$n]="$name"; SYS[$n]="$system"; HEAD[$n]="$pending"; pending=""
        if [ "$dflt" = y ]; then SEL[$n]=1; else SEL[$n]=0; fi
    done < "$CORELIST"
    show_cores() {
        local k mark
        echo
        for k in $(seq 1 "$n"); do
            [ -n "${HEAD[$k]}" ] && printf '\n  -- %s --\n' "${HEAD[$k]}"
            mark=" "; [ "${SEL[$k]}" = 1 ] && mark="*"
            printf '  %s %2d) %-20s %s\n' "$mark" "$k" "${NAMES[$k]}" "${SYS[$k]}"
        done
        echo
        c=0; for k in $(seq 1 "$n"); do [ "${SEL[$k]}" = 1 ] && c=$((c+1)); done
        echo "  ($c core(s) marked with *)"
    }
    echo "Which cores? (the list is in builder/cores.txt; add a line there to offer another core)"
    while true; do
        show_cores
        echo "Type a number and press Enter: that core gets a *  (type it again to take the * off)."
        echo "  Also: several numbers (3 7 12), a libretro core name to add one that is not listed,"
        echo "  a = all, n = none, d = the usual ones again,  F = finish and start building,  Q = quit."
        read -r -p "> " c || { echo; echo "No more input: nothing built."; exit 1; }
        case "$c" in [Qq]) echo "Nothing built."; exit 0 ;; '') continue ;; esac
        FIN=0
        for w in $c; do
            case "$w" in [Ff]) FIN=1; continue ;; esac
            if [[ "$w" =~ ^[0-9]+$ ]] && [ "$w" -ge 1 ] && [ "$w" -le "$n" ]; then
                if [ "${SEL[$w]}" = 1 ]; then SEL[$w]=0; else SEL[$w]=1; fi
            elif [ "$w" = a ]; then for k in $(seq 1 "$n"); do SEL[$k]=1; done
            elif [ "$w" = n ]; then for k in $(seq 1 "$n"); do SEL[$k]=0; done
            elif [ "$w" = d ]; then
                for k in $(seq 1 "$n"); do SEL[$k]=0; grep -q "^${NAMES[$k]}|.*|y\$" "$CORELIST" && SEL[$k]=1; done
            else
                found=0
                for k in $(seq 1 "$n"); do [ "${NAMES[$k]}" = "$w" ] && { if [ "${SEL[$k]}" = 1 ]; then SEL[$k]=0; else SEL[$k]=1; fi; found=1; }; done
                if [ "$found" = 0 ]; then
                    case " $EXTRA " in *" $w "*) EXTRA="$(echo " $EXTRA " | sed "s/ $w / /")" ;; *) EXTRA="$EXTRA $w" ;; esac
                fi
            fi
        done
        [ "$FIN" = 1 ] && break
    done
    CORES=""; for k in $(seq 1 "$n"); do [ "${SEL[$k]}" = 1 ] && CORES="$CORES ${NAMES[$k]}"; done
    CORES="$CORES$EXTRA"
    if [ -z "${CORES// /}" ]; then
        if [ "$WHAT" = cores ]; then echo "No core selected: nothing to build."; exit 1; fi
        WHAT=ra; echo "No core selected: building RetroArch only."
    fi
    echo
fi
[ "$CORES" = all ] && [ "$WHAT" != ra ] && CORES="$(grep -v '^#' "$CORELIST" | cut -d'|' -f1 | tr -d ' ' | grep -v '^$' | tr '\n' ' ')"
echo "Plan: $WHAT${RAREF:+, RetroArch $RAREF}${CORES:+, cores:$CORES}"
echo

# 4. build; everything it makes is removed again when it ends (also after an error or Ctrl+C), except output/ and the logs of failures
export WORK="$KIT/work" OUT="$KIT/work-out" JOBS="${JOBS:-$(nproc 2>/dev/null || echo 2)}"
mkdir -p "$KIT/output/logs"
cleanup() { rm -rf "$KIT/work" "$KIT/work-out" "$KIT/builder/__pycache__"; }
trap 'cleanup' EXIT
trap 'echo; echo "Stopped."; exit 130' INT TERM HUP
ARGS=()
case "$WHAT" in
    ra) ARGS+=(--ra-only) ;;
    cores) ARGS+=(--cores-only) ;;
esac
[ "$WHAT" != ra ] && ARGS+=(--cores "$CORES")
[ -n "$RAREF" ] && ARGS+=(--ra-ref "$RAREF")
echo "Building ($WHAT)... the first start downloads the sources; RetroArch alone takes some minutes."
if [ "$WHAT" = cores ]; then ARGS+=(--no-package); fi
bash "$KIT/builder/pandorydx-build.sh" "${ARGS[@]}" 2>&1 | tee "$KIT/output/logs/build.log"
STATUS=${PIPESTATUS[0]}
[ -d "$OUT/logs" ] && cp "$OUT"/logs/*.log "$KIT/output/logs/" 2>/dev/null

# 5. the result
if [ "$WHAT" = cores ]; then
    D="$KIT/output/pandory/retroarch/userdata/retroarch/cores"
    rm -rf "$KIT/output/pandory"; mkdir -p "$D"
    cp "$OUT"/cores/* "$D/" 2>/dev/null
    N=$(ls "$D"/*_libretro.so 2>/dev/null | wc -l)
    [ "$N" -gt 0 ] || { echo "No core was built: see output/logs/build.log"; exit 1; }
    echo; echo "$N core(s) built. Copy the folder 'pandory' in output/ to the root of the Pandory's card: it adds them to pandory/retroarch/userdata/retroarch/cores/."
else
    [ -f "$OUT/retroarch.zip" ] || { echo "RetroArch was not built: see output/logs/build.log"; exit 1; }
    rm -rf "$KIT/output/pandory" "$KIT/output/roms_pandory" "$KIT/output/retroarch"
    unzip -q -o "$OUT/retroarch.zip" -d "$KIT/output/_x" && cp -r "$KIT/output/_x/retroarch/pandory" "$KIT/output/_x/retroarch/roms_pandory" "$KIT/output/" && rm -rf "$KIT/output/_x"
    cp "$OUT/retroarch.zip" "$OUT/retroarch-pandory.patch" "$OUT/BUILD_REPORT.txt" "$OUT/versions.lock" "$KIT/output/" 2>/dev/null
    echo; echo "Done. In output/: the folders 'pandory' and 'roms_pandory' (copy them to the root of the Pandory's USB stick or SD card), and retroarch.zip (the same, zipped)."
    grep -h 'AUDIT' "$OUT/BUILD_REPORT.txt" 2>/dev/null
fi
echo "Logs of this run: output/logs/build.log (send it if something failed)."
exit "$STATUS"
