#!/bin/bash
# Test of find_cfg.sh's "copy every .cfg and .rmp" section on a fake box tree (never touches a real box).
H="$(cd "$(dirname "$0")/.." && pwd)"; W=$(mktemp -d /tmp/fc.XXXX); B=$W/box; O=$W/out; fail=0
ok(){ echo "PASS $1"; }; bad(){ echo "FAIL $1"; fail=1; }
mkdir -p "$B/etc/sub dir" $B/usr/retroarch $B/tmp/remappings/core $O
echo a > $B/etc/a.cfg; echo b > "$B/etc/sub dir/with space.cfg"; echo c > $B/usr/retroarch/retroarch.cfg
echo r > $B/tmp/remappings/core/game.rmp; echo t > $B/etc/notme.txt; head -c 2100000 /dev/zero > $B/etc/big.cfg
FIND_CFG_OUT=$O FIND_CFG_ROOTS="$B $B/etc" sh $H/find_cfg.sh > /dev/null 2>&1
[ "$(cat $O/all$B/etc/a.cfg)" = a ] && ok "cfg copied with its path" || bad "a.cfg"
[ "$(cat "$O/all$B/etc/sub dir/with space.cfg")" = b ] && ok "a name with a space" || bad "space"
[ "$(cat $O/all$B/tmp/remappings/core/game.rmp)" = r ] && ok "rmp copied" || bad "rmp"
[ -e $O/all$B/etc/notme.txt ] && bad "txt copied" || ok "other files ignored"
[ -e $O/all$B/etc/big.cfg ] && bad "big copied" || ok "over 2 MB skipped"
[ "$(grep -c 'SKIPPED' $O/all_index.txt)" = 1 ] && ok "a skipped file is listed once (two overlapping roots)" || bad "skip listed twice"
[ "$(grep -c "$B/etc/a.cfg" $O/all_index.txt)" = 1 ] && ok "a file reached through two roots is copied once" || bad "dedupe"
grep -q "copied 4 files (1 skipped" $O/find_cfg.log && ok "summary line" || { bad "summary"; grep "copied .* files" $O/find_cfg.log; }
rm -rf $W; [ $fail = 0 ] && echo ALL-PASS || echo SOME-FAILED
