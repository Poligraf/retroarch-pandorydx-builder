#!/bin/sh
# redirect_probe.sh: read-only look at what the stock menu starts, written to pandory/retroarch/redirect-probe.log.
# Run it from the front end (1) after "redirect", and (2) again right after you tried to start a RetroArch game.
# It changes nothing: it only reads /proc, /tmp, /usr/bin and lists files.
GAME_DIR=""
for DIR in /media/usb0/pandory/retroarch /media/sdcard/pandory/retroarch /mnt/sdcard/pandory/retroarch /media/mmcblk1p1/pandory/retroarch; do
    if [ -d "$DIR" ]; then GAME_DIR="$DIR"; break; fi
done
[ -n "$GAME_DIR" ] || { echo "no pandory/retroarch folder found"; exit 1; }
L="$GAME_DIR/redirect-probe.log"
{
echo "==== probe $(date +%H:%M:%S) (device clock)"
echo "-- mounts of the redirect:"; grep -E 'usr/bin/retroarch|ra_redirect' /proc/mounts
echo "-- /usr/bin/retroarch:"; ls -l /usr/bin/retroarch; head -c 300 /usr/bin/retroarch | head -n 6
echo "-- /tmp files about retroarch/redirect:"; ls -l /tmp | grep -i -E 'retro|redirect|pandory|\.cfg|roms$'
echo "-- /tmp/retroarch (the script the stock menu starts):"; ls -l /tmp/retroarch 2>&1; head -n 20 /tmp/retroarch 2>&1
echo "-- /usr/bin/start_game.sh:"; cat /usr/bin/start_game.sh 2>&1
echo "-- running processes with retro/pandory/game in the name:"; ps | grep -i -E 'retro|pandory|game|redirect' | grep -v grep
echo "-- /tmp/ra_redirect_wrapper.sh (first lines):"; head -n 12 /tmp/ra_redirect_wrapper.sh 2>&1
echo "-- redirect.log (last lines):"; tail -n 12 "$GAME_DIR/redirect.log" 2>&1
echo "-- /tmp/retroarch.cfg (first lines; it is the config the menu hands over):"; head -n 5 /tmp/retroarch.cfg 2>&1
echo "-- /tmp/pandory_rom (what the menu last asked to run):"; cat /tmp/pandory_rom 2>&1; echo
echo "-- /tmp/pandory_root:"; cat /tmp/pandory_root 2>&1; echo
echo "-- /tmp/pandory.txt (the front end's own log, last 150 lines):"; tail -n 150 /tmp/pandory.txt 2>&1
echo "-- /tmp/roms:"; ls -l /tmp/roms 2>&1 | head -n 8
echo "-- /tmp/pandory-options.cfg and /tmp/core-options.cfg exist?:"; ls -l /tmp/pandory-options.cfg /tmp/core-options.cfg 2>&1
echo "-- free space on the card:"; df -k "$GAME_DIR" 2>&1 | tail -n 1
} >> "$L" 2>&1
echo "written to $L"
