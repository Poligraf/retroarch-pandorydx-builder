#!/bin/sh
# redirect.sh: point every RetroArch game start at the new RetroArch (pandory/retroarch/), for THIS SESSION ONLY.
# Lives in <card>/roms_pandory/scripts/.  Run it from the front end: it switches the redirect on, run it again to switch it off.
# From a shell:  sh redirect.sh on | off | status
#
# How (nothing on the device is changed or written to disk except new files in /tmp and the card's game folder):
#   * /tmp/ra_redirect_stock  <- bind mount of the stock /usr/bin/retroarch (so it can still be started)
#   * /usr/bin/retroarch      <- bind mount of a small wrapper (/tmp/ra_redirect_wrapper.sh)
# The stock menu, dxnative and every launcher that starts /usr/bin/retroarch now start the wrapper, which finds the
# game the stock menu picked (the record /tmp/retro_tmp, else /tmp/pandory_rom), copies the stock config the menu
# wrote (-c) once to retroarch.cfg in our folder and uses that copy, adds retroarch.overrides.cfg, and runs the new RetroArch with our core of the same name (else the core the
# menu asked for). If the new RetroArch cannot start (no game found, no core, or it dies within 5 s with an error),
# the wrapper starts the STOCK RetroArch with the original arguments, so the game still starts.
# Mounts are not kept over a reboot: after a power cycle everything is stock again.  Log: redirect.log in the game folder.

TARGET="${RA_TARGET:-/usr/bin/retroarch}"
STOCKCOPY="${RA_STOCKCOPY:-/tmp/ra_redirect_stock}"
WRAPPER="${RA_WRAPPER:-/tmp/ra_redirect_wrapper.sh}"
STATE="${RA_STATE:-/tmp/ra_redirect.on}"
MOUNTS="${RA_MOUNTS:-/proc/mounts}"

GAME_DIR="${RA_GAME_DIR:-}"
if [ -z "$GAME_DIR" ]; then
    for DIR in /media/usb0/pandory/retroarch /media/sdcard/pandory/retroarch /mnt/sdcard/pandory/retroarch /media/mmcblk1p1/pandory/retroarch; do
        if [ -x "$DIR/retroarch" ]; then GAME_DIR="$DIR"; break; fi
    done
fi
LOG="${GAME_DIR:-/tmp}/redirect.log"
say() { echo "[$(date +%H:%M:%S)] $*" >> "$LOG"; echo "$*"; }

write_wrapper() {   # $1 = file to write; GAME_DIR is put in
cat > "$1" <<'WRAP_EOF'
#!/bin/sh
# Session-only stand-in for /usr/bin/retroarch (written by redirect.sh). Remove with: redirect.sh off
GAME_DIR="__GAMEDIR__"
TMPD="${RA_TMP:-/tmp}"
STOCK="${RA_STOCKCOPY:-/tmp/ra_redirect_stock}"
NEW="$GAME_DIR/retroarch"
LOG="$GAME_DIR/redirect.log"
say() { echo "[$(date +%H:%M:%S)] wrapper: $*" >> "$LOG" 2>/dev/null; }
# first line of life, and the shell's own errors (a parse or command error would otherwise vanish): stderr goes to the log until
# a program is started (fd 3 keeps the original stderr for the stock RetroArch)
exec 3>&2
if { : >> "$LOG"; } 2>/dev/null; then exec 2>>"$LOG"; fi
say "started by $(basename "$0") in $PWD with $# arguments"
unlog() { exec 2>&3; }

CORE=""; CFG=""; FS=""; VERB=""; PREV=""
for A in "$@"; do
    case "$PREV" in -L|--libretro) CORE="$A";; -c|--config) CFG="$A";; esac
    case "$A" in --fullscreen) FS=1;; --verbose) VERB=1;; esac
    PREV="$A"
done

# The CRT version of our RetroArch only sends TV resolutions, but the stock one uses whatever the box is set to with the button on its back. So
# behind the CRT version the stock one starts only when the box is on its own TV setting (384x224): a CRT TV must never be sent 640x480.
stock_ok() {
    [ -f "$NEW" ] && tr '\000' '\n' < "$NEW" 2>/dev/null | grep -q "Pandory CRT patch" || return 0      # tr: a plain grep can miss text in a program file
    read -r BOXMODE < "${RA_BOXMODES:-/sys/class/drm/card0-LVDS-1/modes}" || BOXMODE=""
    case "$BOXMODE" in 384x224*) return 0;; esac
    say "CRT version, and the box is set to '${BOXMODE:-unknown}', not 384x224: the stock retroarch is NOT started, a CRT TV cannot show that"; return 1
}
stock() { stock_ok || exit 1; say "starting the STOCK retroarch: $1"; unlog; exec "$STOCK" "$@"; }
fallback() { R="$1"; shift; say "$R"; stock_ok || exit 1; if [ -x "$STOCK" ]; then say "falling back to the stock retroarch"; unlog; exec "$STOCK" "$@"; fi; say "no stock copy to fall back to"; exit 1; }

# the game. The stock menu serves it as an ENTRY under /tmp (/tmp/roms/<name> or /tmp/<id>.zip) and bind-mounts the real
# file over that entry just before it starts RetroArch; the path it names can be absolute or relative to the folder
# RetroArch is started in. So: take the entry's name from the record (first NUL only) or from pandory_rom, and look for it
# as given, relative to the current folder, and under /tmp/roms and /tmp.
RESOLVED=""
try_entry() {   # $1 = a path or name; sets RESOLVED when a file is there
    [ -n "$1" ] || return 1
    NAME="$(basename "$1")"
    for C in "$1" "$PWD/$1" "$TMPD/roms/$NAME" "$TMPD/$NAME" "$TMPD/$1"; do
        if [ -f "$C" ]; then RESOLVED="$C"; return 0; fi
    done
    return 1
}
GAME=""
if [ -f "$TMPD/retro_tmp" ]; then
    # only up to the FIRST NUL: the field can hold leftover bytes of an earlier, longer path after it
    REC="$(dd if="$TMPD/retro_tmp" bs=1 skip=284 count=256 2>/dev/null | tr '\000' '\n' | head -n 1)"
    try_entry "$REC" && GAME="$RESOLVED"
fi
if [ -z "$GAME" ] && [ -f "$TMPD/pandory_rom" ]; then
    L="$(head -n 1 "$TMPD/pandory_rom" 2>/dev/null)"
    try_entry "$L" && GAME="$RESOLVED"
fi
if [ -z "$GAME" ]; then
    # diagnostics only (names and sizes, never contents): what the stock menu left in /tmp
    say "record path read: '$REC'"
    say "cwd: $PWD"
    say "pandory_rom: $(head -n 1 "$TMPD/pandory_rom" 2>/dev/null)"
    say "files in $TMPD/roms: $(ls -l "$TMPD/roms" 2>/dev/null | awk '{print $5":"$NF}' | tr '\n' ' ' | cut -c1-500)"
    say "mounts under $TMPD: $(grep " $TMPD/" /proc/mounts 2>/dev/null | awk '{print $2}' | tr '\n' ' ' | cut -c1-500)"
    say "arguments: $(echo "$*" | cut -c1-200)"
    fallback "no game found (retro_tmp / pandory_rom)" "$@"
fi
[ -x "$NEW" ] || fallback "new retroarch missing: $NEW" "$@"

# the core. Order: (1) core_map.txt in our folder ("stock_core = our_core", names without _libretro.so, # comments),
# (2) our core with the same file name as the one the menu asked for, (3) the core the menu asked for.
USE_CORE=""; USE_BASE=""
B="$(basename "$CORE")"; BASE="${B%_libretro.so}"
CORES="$GAME_DIR/userdata/retroarch/cores"
if [ -n "$BASE" ] && [ -f "$GAME_DIR/core_map.txt" ]; then
    MAPPED="$(sed -e 's/#.*//' "$GAME_DIR/core_map.txt" | awk -F= -v k="$BASE" '
        { a=$1; b=$2; gsub(/[ \t\r]/,"",a); gsub(/[ \t\r]/,"",b); sub(/_libretro\.so$/,"",a); sub(/_libretro\.so$/,"",b)
          if (a==k && b!="") { print b; exit } }')"
    if [ "$MAPPED" = "stock" ]; then
        # "fbalpha2012 = stock": keep the core the menu asked for (the box's own build), run by our RetroArch
        if [ -n "$CORE" ] && [ -f "$CORE" ]; then USE_CORE="$CORE"; USE_BASE="$BASE"; say "core_map.txt: $BASE -> stock (the menu's own core $CORE, our RetroArch)"
        else say "core_map.txt: $BASE -> stock, but the menu's core file is missing; ignoring the map entry"; fi
    elif [ -n "$MAPPED" ]; then
        if [ -f "$CORES/${MAPPED}_libretro.so" ]; then USE_CORE="$CORES/${MAPPED}_libretro.so"; USE_BASE="$MAPPED"; say "core_map.txt: $BASE -> $MAPPED"
        else say "core_map.txt: $BASE -> $MAPPED, but $CORES/${MAPPED}_libretro.so is missing; ignoring the map entry"; fi
    fi
fi
if [ -z "$USE_CORE" ] && [ -n "$B" ] && [ -f "$CORES/$B" ]; then USE_CORE="$CORES/$B"; USE_BASE="$BASE"; fi
# (3) a core we added that the stock menu has never heard of: pick one of ours by the game's file extension, from the cores'
# .info files (supported_extensions), in the order of core_priority.txt (then alphabetical). Archives (zip, 7z) say nothing
# about the system, so they keep the menu's core. "auto = off" in core_map.txt turns this off.
if [ -z "$USE_CORE" ] && ! grep -qiE '^[[:space:]]*auto[[:space:]]*=[[:space:]]*off' "$GAME_DIR/core_map.txt" 2>/dev/null; then
    EXT="$(basename "$GAME" | sed -n 's/.*\.\([^.]*\)$/\1/p' | tr 'A-Z' 'a-z')"
    case "$EXT" in ""|zip|7z|rar) ;; *)
        ORDER="$( { sed -e 's/#.*//' -e 's/[[:space:]]//g' "$GAME_DIR/core_priority.txt" 2>/dev/null; ls "$CORES" 2>/dev/null | sed -n 's/_libretro\.so$//p'; } | awk 'NF && !seen[$0]++')"
        for C in $ORDER; do
            [ -f "$CORES/${C}_libretro.so" ] && [ -f "$CORES/${C}_libretro.info" ] || continue
            if sed -n 's/^supported_extensions[[:space:]]*=[[:space:]]*"\(.*\)"/\1/p' "$CORES/${C}_libretro.info" | tr 'A-Z' 'a-z' | tr '|' '\n' | grep -qx "$EXT"; then
                USE_CORE="$CORES/${C}_libretro.so"; USE_BASE="$C"; say "auto core: .$EXT -> $C (the menu asked for $BASE)"; break
            fi
        done ;;
    esac
fi
if [ -z "$USE_CORE" ] && [ -n "$CORE" ] && [ -f "$CORE" ]; then USE_CORE="$CORE"; USE_BASE="$BASE"; fi
[ -n "$USE_CORE" ] || fallback "no core for '$CORE'" "$@"

# The config: copy THIS box's own settings (the file the stock menu handed to RetroArch with -c) to retroarch.cfg in our folder the
# first time, then use that copy. The boxes differ, so nothing is shipped: keys, video and sound come from the box itself.
OURCFG="$GAME_DIR/retroarch.cfg"
# the folders RetroArch writes into (the launcher makes them too; a freshly extracted folder has none of them)
( cd "$GAME_DIR" && mkdir -p userdata/retroarch/autoconfig userdata/retroarch/overlay userdata/retroarch/playlists/builtin \
    userdata/retroarch/thumbnails userdata/retroarch/screenshots data/retroarch/saves data/retroarch/states \
    data/retroarch/logs data/retroarch/config tmp/remappings ) || say "could not make the folders in $GAME_DIR"
if [ -f "$OURCFG" ] && grep -q '^input_joypad_driver = "pdxkbd"' "$OURCFG"; then
    mv "$OURCFG" "$OURCFG.old-pdxkbd"; say "config: the old retroarch.cfg forced the pdxkbd driver, kept as retroarch.cfg.old-pdxkbd"
fi
if [ -f "$OURCFG" ] && grep -q '^input_player1_start = "enter"' "$OURCFG"; then
    mv "$OURCFG" "$OURCFG.old-defaults"; say "config: the old retroarch.cfg had RetroArch's default keys, kept as retroarch.cfg.old-defaults"
fi
# the file the menu names with -c may be gone by now (it was /tmp/retroarch_debug.cfg in a device dump): then the menu's /tmp/retroarch.cfg, then the stock one
if [ ! -f "$OURCFG" ] && { [ -z "$CFG" ] || [ ! -f "$CFG" ]; }; then
    for SCFG in /tmp/retroarch.cfg /usr/retroarch/retroarch.cfg; do [ -f "$SCFG" ] && { CFG="$SCFG"; break; }; done
fi
if [ ! -f "$OURCFG" ] && [ -n "$CFG" ] && [ -f "$CFG" ]; then
    cat "$CFG" > "$OURCFG" && say "config: first start, copied this box's $CFG to $OURCFG"
    # what this RetroArch needs that the stock one does not say (see retroarch.sh)
    sed -i -e 's/^audio_device = .*/audio_device = "internal"/' -e 's/^input_joypad_driver = .*/input_joypad_driver = "nul"/' \
           -e 's/^video_driver = "drm"/video_driver = "gl"/' -e 's/^menu_driver = "xmb"/menu_driver = "rgui"/' "$OURCFG"
    say "config: audio_device internal, joypad nul, video gl, menu rgui"
    # the stock RetroArch has a sound driver ours does not contain (tinyalsa)
    if grep -q '^audio_driver = "tinyalsa"' "$OURCFG"; then sed -i 's/^audio_driver = "tinyalsa"/audio_driver = "alsathread"/' "$OURCFG"; say "config: audio_driver tinyalsa -> alsathread"; fi
fi
if [ -s "$OURCFG" ]; then CFG="$OURCFG"; fi
# The box's factory settings show a fixed picture of 1280x720 (aspect 23, "custom"); the box's own menu changes that for every game it starts.
# Copied as they are, RetroArch's menu and the games are mostly off the screen (seen on a DX 5000). 0 = 4:3, what the box's menu sets.
if [ -s "$OURCFG" ] && grep -q '^aspect_ratio_index = "23"' "$OURCFG" && grep -q '^custom_viewport_width = "1280"' "$OURCFG" && grep -q '^custom_viewport_height = "720"' "$OURCFG"; then
    sed -i 's/^aspect_ratio_index = "23"/aspect_ratio_index = "0"/' "$OURCFG"; say "config: fixed 1280x720 picture -> 4:3"
fi
# The box switches RetroArch's play history off. "History" and "Favorites" then stay in the main menu as two lines without a name that do nothing: hidden.
if [ -s "$OURCFG" ] && grep -q '^history_list_enable = "false"' "$OURCFG" && grep -qE '^content_show_(history|favorites) = "true"' "$OURCFG"; then
    sed -i -E 's/^content_show_(history|favorites) = "true"/content_show_\1 = "false"/' "$OURCFG"; say "config: history is off, its menu lines are hidden"
fi
# every start, not only the first: an empty sound card in our copy (it came from the stock config, or an older build) is static; "internal" (the stock device) plays
if [ -s "$OURCFG" ] && grep -q '^audio_device = ""' "$OURCFG"; then
    sed -i 's/^audio_device = ""/audio_device = "internal"/' "$OURCFG"; say "config: audio_device was empty (static), set to internal"
fi
# The core options of ALL the box's cores (its defaults, in the stock's own format: one file, $TMPD/pandory-options.cfg) are copied to
# pandory-options.cfg in our folder the first time and used from then on, so every core starts with the box's settings (a 1:1 start).
# What the player changes in RetroArch's menu is saved in that copy.
if [ -s "$OURCFG" ]; then
    if [ ! -f "$GAME_DIR/pandory-options.cfg" ] && [ -s $TMPD/pandory-options.cfg ]; then
        cat $TMPD/pandory-options.cfg > "$GAME_DIR/pandory-options.cfg" && say "config: first start, copied the box's core options $TMPD/pandory-options.cfg ($(wc -l < "$GAME_DIR/pandory-options.cfg") lines)"
    fi
    if [ -s "$GAME_DIR/pandory-options.cfg" ] && ! grep -q "^core_options_path = \"$GAME_DIR/pandory-options.cfg\"" "$OURCFG"; then
        sed -i -e '/^core_options_path = /d' "$OURCFG"; echo "core_options_path = \"$GAME_DIR/pandory-options.cfg\"" >> "$OURCFG"
        say "config: core_options_path -> $GAME_DIR/pandory-options.cfg"
    fi
fi
# Evidence for a game that shows "THIS ROM CARTRIDGE IS FOR USE WITH ORIGINAL SNK BOARDS ONLY" (Neo Geo): an overclocked CPU makes the
# BIOS show it (reproduced on a PC with the shipped core at 200%). Log what the core is given, and what saved data exists for this game.
# The box's own options file starts with the FBA "CPU overclock" at 200% (the stock menu's default). On a Neo Geo game the BIOS then shows
# "THIS ROM CARTRIDGE IS FOR USE WITH ORIGINAL SNK BOARDS ONLY" and the game never starts (reproduced on a PC with the box's own core and
# with ours: 200% = warning, 100% = the game). So every start sets all three spellings of it to 100. An empty file named "overclock" in
# this folder leaves the value alone.
if [ -s "$GAME_DIR/pandory-options.cfg" ]; then
    if [ ! -e "$GAME_DIR/overclock" ] && grep -qE '^(fbalpha2012_cpu_speed_adjust|fbneo-cpu-speed-adjust|fba-cpu-speed-adjust) = "(1[1-9][0-9]|200)"' "$GAME_DIR/pandory-options.cfg"; then
        sed -i -E 's/^(fbalpha2012_cpu_speed_adjust|fbneo-cpu-speed-adjust|fba-cpu-speed-adjust) = ".*"/\1 = "100"/' "$GAME_DIR/pandory-options.cfg"
        say "config: FBA CPU overclock set to 100 (it was above 100: Neo Geo games show the SNK boards warning); a file named overclock keeps your value"
    fi
    say "options: $(grep -E 'cpu[-_]speed[-_]adjust' "$GAME_DIR/pandory-options.cfg" | tr '\n' ' ')"
fi
_G="${GAME##*/}"; _G="${_G%.*}"
say "saved data for $_G: $(ls -l /data/retroarch/saves/"$_G".* /data/retroarch/states/"$_G".* "$GAME_DIR/data/retroarch/saves/$_G".* "$(dirname "$GAME")/$_G".fs "$(dirname "$GAME")/$_G".nv 2>/dev/null | tr -s ' ' | cut -d' ' -f5,9 | tr '\n' ';')"
# Button remaps (RetroArch menu > Quick Menu > Controls > Save Remap File) go to remaps/ in our folder: the stock menu empties /tmp/remappings
# at every start, so a remap saved there would be lost. A remap file in remaps/ is loaded by itself (see README.txt).
if [ -s "$OURCFG" ] && ! grep -q "^input_remapping_directory = \"$GAME_DIR/remaps\"" "$OURCFG"; then
    mkdir -p "$GAME_DIR/remaps"; sed -i -e '/^input_remapping_directory = /d' "$OURCFG"; echo "input_remapping_directory = \"$GAME_DIR/remaps\"" >> "$OURCFG"
    say "config: input_remapping_directory -> $GAME_DIR/remaps"
fi

# The roms folder is only READ. Saves (.srm), the FBA core's .nv / .fs files, save states and everything else RetroArch or a core writes
# go in OUR folder ($GAME_DIR/data/retroarch/saves and states), never next to the roms and never in the box's /data. Set at every start.
# global_core_options: without it RetroArch keeps its own per-core options file (userdata/retroarch/config/<core>/<core>.opt), made from
# pandory-options.cfg once and never read from it again, so the overclock reset and the free play lines below would only work for the first game.
if [ -s "$OURCFG" ]; then
    mkdir -p "$GAME_DIR/data/retroarch/saves" "$GAME_DIR/data/retroarch/states"
    for KV in "savefile_directory|$GAME_DIR/data/retroarch/saves" "savestate_directory|$GAME_DIR/data/retroarch/states" \
              "savefiles_in_content_dir|false" "savestates_in_content_dir|false" "global_core_options|true"; do
        K="${KV%%|*}"; V="${KV#*|}"
        grep -qx "$K = \"$V\"" "$OURCFG" || { sed -i -e "/^$K = /d" "$OURCFG"; echo "$K = \"$V\"" >> "$OURCFG"; say "config: $K -> $V"; }
    done
fi

# a per-core key layout (layouts/<core>.cfg, named after the core that RUNS) is applied after the overrides
APPEND="$GAME_DIR/retroarch.overrides.cfg"
if [ -f "$GAME_DIR/layouts/$USE_BASE.cfg" ]; then APPEND="$APPEND|$GAME_DIR/layouts/$USE_BASE.cfg"; say "layout: layouts/$USE_BASE.cfg"; fi

# Pre-fill the button remaps from the stock front end's own files: pandory.xml says which keymap a game (<rom name="mk.zip" keymap="mamemk">)
# or an emulator (<emulator core="stella2014" keymap="atari2600">) uses, and pandory/keymaps/<keymap>.rmp is the layout. The layout is copied
# to remaps/<core name>/<game>.rmp (a game remap; an emulator's keymap becomes the core remap <core name>.rmp) unless that file exists, so
# what the player saved in the menu is never overwritten. Nothing is copied when pandory.xml or the keymap is missing.
PXML="$GAME_DIR/../pandory.xml"; PKM="$GAME_DIR/../keymaps"
if [ -n "$GAME" ] && [ -f "$PXML" ] && [ -d "$PKM" ]; then
    CNAME=$(sed -n 's/^corename = "\(.*\)"/\1/p' "$GAME_DIR/userdata/retroarch/cores/${USE_BASE}_libretro.info" 2>/dev/null | head -1)
    [ -n "$CNAME" ] || CNAME="$USE_BASE"
    GB="$(basename "$GAME")"; GN="${GB%.*}"
    KMAP=$(grep -F "<rom " "$PXML" | grep -F "name=\"$GB\"" | sed -n 's/.*keymap="\([^"]*\)".*/\1/p' | head -1)
    KDEST="$GAME_DIR/remaps/$CNAME/$GN.rmp"
    if [ -z "$KMAP" ]; then
        KMAP=$(grep -F "<emulator " "$PXML" | grep -F "core=\"$USE_BASE\"" | sed -n 's/.*keymap="\([^"]*\)".*/\1/p' | head -1)
        KDEST="$GAME_DIR/remaps/$CNAME/$CNAME.rmp"
    fi
    if [ -n "$KMAP" ] && [ -f "$PKM/$KMAP.rmp" ]; then
        if [ -e "$KDEST" ]; then say "remap: $KDEST exists, kept (keymap $KMAP not copied)"
        else mkdir -p "$(dirname "$KDEST")" && cat "$PKM/$KMAP.rmp" > "$KDEST" && say "remap: keymap $KMAP -> $KDEST"; fi
    elif [ -n "$KMAP" ]; then say "remap: pandory.xml names keymap $KMAP but $PKM/$KMAP.rmp is missing"
    fi
fi

# Free play: the cabinet runs on free play in the stock menu, but a core's own "Free play" option (the Neo Geo games have it, default off)
# is off in the copied options, so those games wait for a coin that only a Select button could give. The first time a game with that
# option is started, it is switched on in pandory-options.cfg; the game is then noted in freeplay.done, so a later change in the menu stays.
if [ -n "$GAME" ] && [ -s "$GAME_DIR/pandory-options.cfg" ]; then
    FPN="$(basename "$GAME")"; FPN="${FPN%.*}"; FPK="${USE_BASE}_dipswitch_${FPN}_Free_play"
    if ! grep -qx "$FPK" "$GAME_DIR/freeplay.done" 2>/dev/null; then
        if grep -q "^$FPK = " "$GAME_DIR/pandory-options.cfg"; then
            sed -i "s|^$FPK = .*|$FPK = \"On\"|" "$GAME_DIR/pandory-options.cfg" && echo "$FPK" >> "$GAME_DIR/freeplay.done" && say "free play: $FPK set to On (first start of this game)"
        elif [ "$USE_BASE" = fbalpha2012 ]; then
            # a game the options file does not list yet: the core reads the line when the game starts (a game without the option ignores it)
            echo "$FPK = \"On\"" >> "$GAME_DIR/pandory-options.cfg" && echo "$FPK" >> "$GAME_DIR/freeplay.done" && say "free play: $FPK = On added (first start of this game)"
        fi
    fi
fi

say "game=$GAME core=$USE_CORE (asked for: $CORE) config=$CFG"
set -- "$@"   # the original arguments stay in "$@" for the fallback
T0=$(date +%s)
[ -e "$GAME_DIR/debug" ] && VERB=1   # an empty file named debug in the RetroArch folder: verbose log in redirect-ra.log
# Start also inserts the coin, as the stock RetroArch does for arcade games (its strings: "slot_%d coin++", "start coin"; the cabinet has no
# Select/coin button and runs on freeplay). On for the arcade cores, off for the others (Select means something there). Files in this folder
# override it: "autocredit" = always on, "nocredit" = always off. RetroArch logs its choice ("[pandorydx] auto credit: ...").
unset PANDORY_AUTOCREDIT PANDORY_AUTOCREDIT_RECORD
if [ -e "$GAME_DIR/nocredit" ]; then PANDORY_AUTOCREDIT=0; say "auto credit: off (the nocredit file)"
elif [ -e "$GAME_DIR/autocredit" ]; then PANDORY_AUTOCREDIT=1; say "auto credit: on (the autocredit file)"
else
    case "$USE_BASE" in
        fba*|fbneo*|mame*) PANDORY_AUTOCREDIT=1; say "auto credit: on (arcade core $USE_BASE)" ;;
        *) PANDORY_AUTOCREDIT=0; say "auto credit: off (core $USE_BASE is not an arcade core)" ;;
    esac
fi
export PANDORY_AUTOCREDIT
# The box's "internal" sound device (the one that follows the volume knob) plays static with 32-bit float samples, which RetroArch
# picks by default; the stock RetroArch used 16-bit. This makes ours ask for 16-bit samples (device test 2026-12-19).
PANDORY_ALSA_S16=1; export PANDORY_ALSA_S16
# detailed log on (the file debug): logged in memory and copied to the card from the side (debug_run.sh), a slow card must not slow the game
DBG=""; [ -e "$GAME_DIR/debug" ] && [ -f "$GAME_DIR/debug_run.sh" ] && DBG=1
HOME="$GAME_DIR" ${DBG:+sh "$GAME_DIR/debug_run.sh" "$GAME_DIR/redirect-ra.log"} "$NEW" ${FS:+--fullscreen} ${VERB:+--verbose} \
    ${CFG:+-c "$CFG"} --appendconfig "$APPEND" \
    -L "$USE_CORE" "$GAME" >> "$GAME_DIR/redirect-ra.log" 2>&1
RC=$?
T1=$(date +%s)
say "new retroarch exit code $RC after $((T1 - T0)) s"
if [ "$RC" -ne 0 ] && [ $((T1 - T0)) -lt 5 ] && [ -x "$STOCK" ] && stock_ok; then
    say "it failed at start: falling back to the stock retroarch"
    unlog; exec "$STOCK" "$@"
fi
exit "$RC"
WRAP_EOF
sed "s|__GAMEDIR__|$GAME_DIR|" "$1" > "$1.tmp" && cat "$1.tmp" > "$1" && rm -f "$1.tmp"
chmod 755 "$1"
}

is_on() { [ -f "$STATE" ] && grep -q " $TARGET " "$MOUNTS" 2>/dev/null; }

do_on() {
    if is_on; then say "redirect is already ON"; return 0; fi
    [ -n "$GAME_DIR" ] && [ -x "$GAME_DIR/retroarch" ] || { say "ERROR: new retroarch not found in pandory/retroarch/ on the card"; return 1; }
    [ -f "$GAME_DIR/retroarch.overrides.cfg" ] || { say "ERROR: retroarch.overrides.cfg missing in $GAME_DIR"; return 1; }
    [ -x "$TARGET" ] || { say "ERROR: $TARGET not found"; return 1; }
    : > "$STOCKCOPY" || { say "ERROR: cannot create $STOCKCOPY"; return 1; }
    mount --bind "$TARGET" "$STOCKCOPY" || { say "ERROR: mount --bind of the stock retroarch failed"; rm -f "$STOCKCOPY"; return 1; }
    write_wrapper "$WRAPPER"
    if ! mount --bind "$WRAPPER" "$TARGET"; then
        say "ERROR: mount --bind of the wrapper over $TARGET failed; undoing"
        umount "$STOCKCOPY"; rm -f "$STOCKCOPY" "$WRAPPER"; return 1
    fi
    echo on > "$STATE"
    say "redirect ON: games started through $TARGET now run $GAME_DIR/retroarch (stock kept at $STOCKCOPY). Reboot or 'zzzredirect_off.sh' undoes it."
}

do_off() {
    if [ ! -f "$STATE" ] && ! grep -q " $TARGET " "$MOUNTS" 2>/dev/null; then say "redirect is already OFF"; return 0; fi
    if ! umount "$TARGET"; then say "ERROR: cannot unmount $TARGET (a game running? try again after it ends)"; return 1; fi
    umount "$STOCKCOPY" 2>/dev/null
    rm -f "$STATE" "$WRAPPER" "$STOCKCOPY"
    say "redirect OFF: $TARGET is the stock retroarch again"
}

# The front end can start a script twice (the log showed ON then OFF 5 s apart), so a plain run only ever switches ON
# (running it again changes nothing). Switching off is a different script name: zzzredirect_off.sh (a copy of this file; the zzz makes both sort last in the menu).
case "$(basename "$0")" in redirect_off*|zzzredirect_off*) DEFAULT=off ;; *) DEFAULT=on ;; esac
MODE="${1:-$DEFAULT}"
case "$MODE" in
    on) do_on ;;
    off) do_off ;;
    status) if is_on; then say "redirect is ON"; else say "redirect is OFF"; fi ;;
    wrapper) write_wrapper "${2:?file}" ;;   # test hook: write the wrapper and stop
    *) echo "usage: sh zzzredirect.sh [on|off|status]" >&2; exit 2 ;;
esac
