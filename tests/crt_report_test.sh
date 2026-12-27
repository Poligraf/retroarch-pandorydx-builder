#!/bin/bash
# debug_run.sh and crt_report.sh. BB=/path/to/the/box's/rootfs runs them with the box's own BusyBox (qemu binfmt needed).
R="$(cd "$(dirname "$0")/.." && pwd)"; W=$(mktemp -d); cd "$W" || exit 1; export RA_TMP="$W"; fail=0; ok(){ echo "PASS $1"; }; bad(){ echo "FAIL $1"; fail=1; }
SH=sh; if [ -n "$BB" ]; then mkdir bb; for a in sh cat head tail wc tr grep sleep kill rm date sed cut cmp sync md5sum mkdir dmesg; do ln -s "$BB/bin/busybox" bb/$a; done; export QEMU_LD_PREFIX="$BB" PATH="$W/bb:$PATH"; SH="$W/bb/sh"; fi
D=$R/debug_run.sh; C=$R/crt_report.sh; [ -n "$MUT" ] && { cp $D $C .; D=$W/debug_run.sh; C=$W/crt_report.sh; eval "$MUT"; }
/bin/sh -c 'printf "#!/bin/sh\necho \"args:\$1|\$2\"; echo err >&2; exit 7\n"' > p1; printf '#!/bin/sh\necho "[INFO] [CRT] Pandory: game 512x448"; exec sleep 30\n' > p2; chmod 755 p1 p2
$SH $D "$W/a b.log" ./p1 "one two" three; [ $? = 7 ] && ok "exit code" || bad "exit code"
grep -q "args:one two|three" "a b.log" && grep -q "^err" "a b.log" && grep -q "=== end, exit code 7" "a b.log" && ok "arguments and both outputs logged" || bad "log content"
[ ! -e "a b.log.now" ] && [ -z "$(ls $W/ra-debug.* 2>/dev/null)" ] && ok "nothing left behind" || bad "leftovers"
# power cut: everything dies while the program runs; the next start keeps what was on the card
$SH $D "$W/c.log" ./p2 & P=$!; sleep 6; [ -s c.log.now ] && grep -q "game 512x448" c.log.now && ok "log on the card while running" || bad "no log on the card while running"
kill -9 $P; pkill -9 -P $P 2>/dev/null; pkill -9 -f "$W/none" ; T=$W/ra-debug.$P; sleep 5; ps -eo args | grep -v grep | grep -q "debug_run.sh $W/c.log" && bad "copier still alive after its parent died" || ok "copier ends with its parent"
rm -f $T; $SH $D "$W/c.log" ./p1 x y; grep -q "game 512x448" c.log && grep -q "switched off" c.log && [ ! -e c.log.now ] && ok "power cut: log kept at the next start" || bad "power cut: log lost"
pkill -9 -f "sleep 30" -P 1 2>/dev/null
# a program that floods the log
printf '#!/bin/sh\ni=0; while [ $i -lt 6000 ]; do echo "flood $i xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"; i=$((i+1)); done\n' > p3; chmod 755 p3
$SH $D "$W/f.log" ./p3; S=$(stat -c %s f.log); [ $S -lt 90000 ] && grep -q "flood 0 " f.log && grep -q "flood 5999" f.log && ok "flood is cut to its start and end ($S bytes)" || bad "flood: $S bytes"
# the report
K=$W/card; mkdir -p $K/pandory/retroarch s/sys/class/drm/card0-LVDS-1 s/sys/class/drm/card0-HDMI-A-1 s/sys/kernel/debug/dri/0; G=$K/pandory/retroarch
printf '\177ELF\000x\000[CRT] Pandory CRT patch: %%s.\000' > $G/retroarch; chmod 755 $G/retroarch; : > $G/debug
echo 640x480p60 > s/sys/class/drm/card0-LVDS-1/modes; echo connected > s/sys/class/drm/card0-LVDS-1/status; echo disconnected > s/sys/class/drm/card0-HDMI-A-1/status; echo "win1: 512x288" > s/sys/kernel/debug/dri/0/summary
printf 'aspect_ratio_index = "22"\ncheevos_username = "SECRETNAME"\ncheevos_password = "SECRETPASS"\ncheevos_token = "SECRETTOKEN"\ncrt_switch_center_adjust = "5"\nvideo_driver = "gl"\nnetplay_password = "SECRETPASS"\n' > $G/retroarch.cfg
cp c.log $G/redirect-ra.log; echo '[INFO] cheevos_token = "SECRETTOKEN"' >> $G/redirect-ra.log; echo "wrapper: game /tmp/roms/popeye.zip" > $G/redirect.log
CRT_CARD=$K CRT_SYS=$W/s $SH $C | grep -q "^written" && ok "report written" || bad "report not written"
O=$K/crt-report.txt
for X in "RetroArch: CRT version" "LVDS-1 setting: 640x480p60" "HDMI-A-1 status: disconnected" "detailed log: on" "win1: 512x288" "game 512x448" "switched off" 'crt_switch_center_adjust = "5"' "popeye.zip" "end of the report"; do grep -qF "$X" $O && ok "report has: $X" || bad "report lacks: $X"; done
grep -q SECRET $O && bad "a login or password is in the report" || ok "no login or password in the report"
mkdir -p none; CRT_CARD=$W/none $SH $C >/dev/null 2>&1 && bad "says ok without a card" || ok "error without a card"
cd /; rm -r "$W"; echo "$([ $fail = 0 ] && echo ALL-PASS || echo SOME-FAILED)"
