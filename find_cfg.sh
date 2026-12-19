#!/bin/sh
# find_cfg.sh: read-only look at the stock RetroArch's configuration on the Pandory DX. Run it from the front end AFTER you have
# started a game with the stock RetroArch once (the stock menu leaves /tmp/retroarch.cfg and friends behind), and best right
# after quitting that game. It copies every retroarch*.cfg it finds and writes find_cfg.log, into <card>/cfg_dump/.
# It changes nothing outside cfg_dump: it only reads files and copies them (with cat; the box's cp is BusyBox and fussy).
OUT=""
if [ -n "$FIND_CFG_OUT" ]; then OUT="$FIND_CFG_OUT"; else
    for DIR in /media/usb0 /media/sdcard /mnt/sdcard /media/mmcblk1p1; do
        if [ -d "$DIR/pandory" ] && [ -w "$DIR" ]; then OUT="$DIR/cfg_dump"; break; fi
    done
fi
[ -n "$OUT" ] || { echo "no card found"; exit 1; }
mkdir -p "$OUT" || exit 1
L="$OUT/find_cfg.log"
say() { echo "$@" >> "$L"; }
sec() { say ""; say "---- $*"; }
: > "$L"
say "find_cfg $(date) (device clock); output folder $OUT"

sec "retroarch processes right now (full command lines, the -c file is the config the stock menu hands over)"
for P in /proc/[0-9]*; do
    N=$(cat "$P/comm" 2>/dev/null)
    case "$N" in *retro*|*gamemenu*|*emulotar*|*pandory*)
        say "pid ${P#/proc/} $N: $(tr '\0' ' ' < "$P/cmdline" 2>/dev/null)" ;;
    esac
done
sec "what the stock menu left in /tmp"
ls -l /tmp 2>&1 | grep -i -E 'retro|cfg|pandory|roms|core|config' >> "$L"
sec "start scripts"
for F in /tmp/retroarch /usr/bin/start_game.sh /usr/bin/retroarch; do
    say "== $F"; ls -l "$F" >> "$L" 2>&1
    if [ -f "$F" ] && [ "$(head -c 4 "$F" 2>/dev/null)" != "$(printf '\177ELF')" ]; then head -n 60 "$F" >> "$L" 2>&1; else say "(binary or missing: not shown)"; fi
done
sec "retroarch binaries and their versions"
for F in /usr/bin/retroarch /usr/bin/retroarch.bin /usr/local/bin/retroarch; do
    [ -f "$F" ] && { ls -l "$F" >> "$L" 2>&1; strings "$F" 2>/dev/null | grep -i -E 'RetroArch [0-9]|v1\.[0-9]+\.[0-9]+' | head -n 3 >> "$L"; }
done

sec "every retroarch*.cfg (not on the card), copied to $OUT"
FOUND=""
for D in /data /usr /userdata /etc /tmp /oem /root /home /opt /media/usb0/pandory /media/usb1/pandory; do
    [ -d "$D" ] || continue
    for F in $(find "$D" -name 'retroarch*.cfg' -o -name 'retroarch*.cfg.*' 2>/dev/null | grep -v "^$OUT"); do
        [ -f "$F" ] || continue
        case " $FOUND " in *" $F "*) continue;; esac
        FOUND="$FOUND $F"
        DEST="$OUT/$(echo "$F" | sed 's|^/||; s|/|_|g')"
        cat "$F" > "$DEST" 2>>"$L" && say "copied $F ($(wc -c < "$F") bytes, md5 $(md5sum "$F" | cut -d' ' -f1)) -> $DEST"
    done
done
# a /tmp/retroarch.cfg that is a link, or the file named after -c, are covered above; say what /data and /userdata are
sec "links"
ls -ld /data /userdata /usr/retroarch /usr/retroarch/retroarch.cfg /tmp/retroarch.cfg >> "$L" 2>&1
sec "retroarch_custom.cfg on the card (the stock menu may read it)"
ls -l /media/usb0/pandory/retroarch_custom.cfg /media/usb0/pandory/retroarch/retroarch_custom.cfg >> "$L" 2>&1

sec "audio, video and input lines of the stock config the menu handed over (the first of: -c file above, /tmp/retroarch.cfg, /data, /usr)"
CFGUSED=""
for P in /proc/[0-9]*; do
    case "$(cat "$P/comm" 2>/dev/null)" in *retroarch*|pandory) C=$(tr '\0' '\n' < "$P/cmdline" 2>/dev/null | sed -n '/^-c$/{n;p;q}'); [ -f "$C" ] && { CFGUSED="$C"; break; };; esac
done
for F in $CFGUSED /tmp/retroarch.cfg /data/retroarch/retroarch.cfg /userdata/retroarch/retroarch.cfg /usr/retroarch/retroarch.cfg; do
    [ -f "$F" ] && { CFGUSED="$F"; break; }
done
say "using: ${CFGUSED:-none found}"
[ -f "$CFGUSED" ] && grep -E '^(audio_|video_|input_|menu_unified|menu_swap|config_save|auto_remap|joypad_)' "$CFGUSED" | grep -v -E '_(axis|mbtn)( |=)' >> "$L" 2>&1
sec "the menu's other files (copied to $OUT): the record, core options, remaps, custom flag, the front end's log"
for F in /tmp/retro_tmp /tmp/pandory-options.cfg /tmp/core-options.cfg /tmp/pandory_custom /tmp/pandory_rom /tmp/pandory_root; do
    [ -f "$F" ] && { cat "$F" > "$OUT/$(echo "$F" | sed 's|^/||; s|/|_|g')" 2>>"$L"; say "copied $F ($(wc -c < "$F") bytes, md5 $(md5sum "$F" | cut -d' ' -f1))"; } || say "missing: $F"
done
tail -n 120 /tmp/pandory.txt > "$OUT/tmp_pandory.txt.tail" 2>/dev/null && say "copied the last 120 lines of /tmp/pandory.txt"
say "-- /tmp/remappings:"; ls -lR /tmp/remappings >> "$L" 2>&1
for F in $(find /tmp/remappings -type f 2>/dev/null); do cat "$F" > "$OUT/remap_$(echo "$F" | sed 's|^/tmp/remappings/||; s|/|_|g')" 2>>"$L"; say "copied $F"; done
say "-- /tmp/config:"; ls -lR /tmp/config >> "$L" 2>&1 | head -n 60
sec "the stock cores and the stock front end (which core, which build; where the word credit/coin appears)"
ls -l /usr/lib/libretro/fbalpha2012_libretro.so /usr/lib/libretro/mame2003_libretro.so /usr/lib/libretro/mame2010_libretro.so >> "$L" 2>&1
md5sum /usr/lib/libretro/fbalpha2012_libretro.so >> "$L" 2>&1
for B in /tmp/pandory /usr/bin/retroarch /usr/bin/gamemenu /usr/bin/emulotar; do
    [ -f "$B" ] && { say "-- strings with credit/coin/freeplay in $B:"; strings "$B" 2>/dev/null | grep -i -E 'credit|coin|free ?play' | head -n 25 >> "$L"; }
done
sec "ALL *.cfg and *.rmp on the box, copied with their folder paths to $OUT/all/ (this can take a while; index: $OUT/all_index.txt)"
ALL="$OUT/all"; IDX="$OUT/all_index.txt"; LIST="$OUT/.all_list"; mkdir -p "$ALL"; : > "$IDX"; : > "$LIST"
# every file system the box has, one at a time (-xdev stays inside each): the root, /tmp (tmpfs), /userdata, /oem, /run, /var.
# Not the card, the games or the system trees that hold no settings (/proc /sys /dev, /media /mnt /udisk).
ROOTS="${FIND_CFG_ROOTS:-/ /tmp /userdata /oem /run /var /data}"
for R in $ROOTS; do
    [ -d "$R" ] || continue
    find "$R" -xdev \( -path /proc -o -path /sys -o -path /dev -o -path /media -o -path /mnt -o -path /udisk -o -path "$OUT" \) -prune -o \
         -type f \( -name '*.cfg' -o -name '*.rmp' -o -name '*.CFG' -o -name '*.RMP' \) -print 2>/dev/null >> "$LIST"
done
N=0; SKIP=0
while IFS= read -r F; do
    [ -f "$F" ] || continue
    DEST="$ALL$F"
    [ -e "$DEST" ] && continue                       # the same file reached through two roots
    SZ=$(wc -c < "$F" 2>/dev/null); SZ=${SZ:-0}
    if [ "$SZ" -gt 2000000 ]; then
        grep -qxF "SKIPPED (over 2 MB) $F $SZ" "$IDX" 2>/dev/null && continue
        SKIP=$((SKIP+1)); echo "SKIPPED (over 2 MB) $F $SZ" >> "$IDX"; continue
    fi
    mkdir -p "$(dirname "$DEST")" 2>/dev/null && cat "$F" > "$DEST" 2>/dev/null \
        && { echo "$SZ $(md5sum "$F" 2>/dev/null | cut -d' ' -f1) $F" >> "$IDX"; N=$((N+1)); }
done < "$LIST"
rm -f "$LIST"
say "copied $N files ($SKIP skipped as too big); the list with sizes and md5 is all_index.txt"
sec "input devices"
cat /proc/bus/input/devices >> "$L" 2>&1
sec "done"
echo "written to $L (and the config copies beside it)"
