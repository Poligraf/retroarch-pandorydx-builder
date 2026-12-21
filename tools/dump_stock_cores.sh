#!/bin/sh
# dump_stock_cores.sh - copy the box's OWN RetroArch, its libretro cores, their .info files and its config to the card,
# so they can be inspected and tested on a PC (which games the stock FBA knows, what differs from our build).
# Put it in <card>/roms_pandory/scripts/ and start it from the menu. Takes about a minute.
# Output: <card>/pandory/stock_dump/   (override: OUT=...). Log: stock_dump/dump.log. Reads the box, writes only to OUT.
# BusyBox ash safe: every copy is cat + cmp.
OUT=${OUT:-}
if [ -z "$OUT" ]; then
    for D in /media/usb0 /media/sdcard /mnt/sdcard /media/mmcblk1p1; do [ -d "$D/pandory" ] && { OUT="$D/pandory/stock_dump"; break; }; done
fi
[ -n "$OUT" ] || { echo "no card with a pandory folder found" >&2; exit 1; }
mkdir -p "$OUT/cores" "$OUT/bin" "$OUT/cfg" "$OUT/info" || exit 1
exec >"$OUT/dump.log" 2>&1
OK=0; BAD=0
grab() {   # grab SRC DSTDIR
    [ -f "$1" ] || { echo "[skip] $1"; return; }
    dst=$2/$(basename "$1")
    cat "$1" >"$dst" 2>/dev/null
    if cmp -s "$1" "$dst"; then
        s=""; command -v md5sum >/dev/null 2>&1 && s=$(md5sum <"$dst" | cut -d' ' -f1)
        echo "[ ok ] $1 ($(wc -c <"$dst") bytes) $s"; OK=$((OK + 1))
    else echo "[FAIL] $1"; BAD=$((BAD + 1)); fi
}
echo "== stock RetroArch (the real file, not the redirect wrapper) =="
# if zzzredirect is ON, /usr/bin/retroarch is our wrapper; the stock one is bind-mounted at /tmp/ra_redirect_stock
if [ -f /tmp/ra_redirect_stock ]; then grab /tmp/ra_redirect_stock "$OUT/bin"; mv "$OUT/bin/ra_redirect_stock" "$OUT/bin/retroarch" 2>/dev/null
else grab /usr/bin/retroarch "$OUT/bin"; fi
echo "== cores =="
for F in /usr/lib/libretro/*.so /usr/lib/libretro/*/*.so; do [ -f "$F" ] && grab "$F" "$OUT/cores"; done
for F in /usr/lib/libretro/*.info /usr/share/libretro/info/*.info /usr/retroarch/info/*.info; do [ -f "$F" ] && grab "$F" "$OUT/info"; done
echo "== config, options, front end data =="
for F in /tmp/retroarch.cfg /usr/retroarch/retroarch.cfg /tmp/pandory-options.cfg /usr/retroarch/*.cfg /usr/share/pandory.xml /usr/bin/pandory.xml; do [ -f "$F" ] && grab "$F" "$OUT/cfg"; done
ls -la /usr/lib/libretro /usr/retroarch /usr/share/libretro 2>&1 > "$OUT/ls_stock.txt"
echo "== done: $OK copied, $BAD failed. Send the folder (or just cores/fbalpha2012_libretro.so and cores/fba-external_libretro.so) =="
sync
