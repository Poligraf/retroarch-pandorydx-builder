#!/bin/sh
# crt_report: writes crt-report.txt on the card (next to the folders pandory and roms_pandory): what a CRT TV tester sends back.
# Only reads settings and logs; no logins, no passwords, no game files.
CARD="${CRT_CARD:-}"; SYS="${CRT_SYS:-}"
if [ -z "$CARD" ]; then
    for D in /media/usb0 /media/sdcard /mnt/sdcard /media/mmcblk1p1; do [ -x "$D/pandory/retroarch/retroarch" ] && { CARD="$D"; break; }; done
fi
[ -n "$CARD" ] && [ -f "$CARD/pandory/retroarch/retroarch" ] || { echo "ERROR: pandory/retroarch not found on the card" >&2; exit 1; }
RA="$CARD/pandory/retroarch"; OUT="$CARD/crt-report.txt"; T="/tmp/crt-report.$$"
show() { [ -r "$1" ] && echo "$2: $(head -n 8 "$1" 2>/dev/null | tr '\n' ' ')" || echo "$2: (not there)"; }
clean() { tr -d '\000' | grep -v -i "password\|passwd\|username\|token\|secret\|api_key" ; }
{
    echo "CRT REPORT - please send this file and a photo of the TV"
    echo "Please also write: your TV, the game, and what was wrong."
    echo
    echo "--- version"
    echo "date on the box: $(date '+%Y-%m-%d %H:%M')"
    if tr '\000' '\n' < "$RA/retroarch" | grep -q "Pandory CRT patch"; then echo "RetroArch: CRT version"; else echo "RetroArch: NORMAL version (not for CRT TVs)"; fi
    echo "program: $(md5sum < "$RA/retroarch" | cut -c1-12)"
    [ -e "$RA/debug" ] && echo "detailed log: on" || echo "detailed log: OFF"
    echo
    echo "--- box and TV"
    for C in LVDS-1 HDMI-A-1; do
        show "$SYS/sys/class/drm/card0-$C/status" "$C status"; show "$SYS/sys/class/drm/card0-$C/modes" "$C setting"
    done
    show "$SYS/sys/kernel/debug/clk/gpll/clk_rate" "gpll"; show "$SYS/sys/kernel/debug/clk/cpll/clk_rate" "cpll"
    echo "on the screen now:"; head -n 30 "$SYS/sys/kernel/debug/dri/0/summary" 2>/dev/null
    echo
    echo "--- last games, short"
    cat "$RA/retroarch.log" "$RA/retroarch.log.now" "$RA/redirect-ra.log" "$RA/redirect-ra.log.now" 2>/dev/null |
        grep "^=== \|\[CRT\]\|Now showing\|Loading content file\|\[ERROR\]\|switched off" | clean | tail -n 80
    echo
    echo "--- picture settings"
    cat "$RA/retroarch.cfg" "$RA/retroarch.overrides.cfg" 2>/dev/null |
        grep "^crt_\|^aspect_ratio_index\|^video_\(driver\|threaded\|vsync\|smooth\|scale_integer\|rotation\|allow_rotate\|monitor_index\|refresh_rate\|fullscreen\|swap_interval\|frame_delay\)\|^menu_driver" | clean
    echo
    echo "--- zzzredirect"
    tail -n 40 "$RA/redirect.log" 2>/dev/null | clean
    for L in retroarch.log retroarch.log.now redirect-ra.log redirect-ra.log.now; do
        [ -s "$RA/$L" ] || continue
        echo; echo "--- $L, the end"; tail -n 260 "$RA/$L" | clean
    done
    echo
    echo "--- the box's own messages about the screen"
    dmesg 2>/dev/null | grep -i "update mode\|vop\|lvds\|hdmi\|drm\|out of memory\|segfault" | tail -n 60
    echo; echo "--- end of the report"
} > "$T" 2>&1
if cat "$T" > "$OUT" && cmp -s "$T" "$OUT"; then sync; echo "written: $OUT ($(wc -c < "$OUT") bytes)"; RC=0; else echo "ERROR: could not write $OUT (card full?)" >&2; RC=1; fi
rm -f "$T"; exit $RC
