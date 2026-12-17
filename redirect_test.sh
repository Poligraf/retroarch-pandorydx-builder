#!/bin/bash
R="$(cd "$(dirname "$0")" && pwd)/redirect.sh"
W=$(mktemp -d /tmp/rt.XXXX); cd $W
mkdir -p game/userdata/retroarch/cores tmp bin; GD=$W/game
printf '#!/bin/sh\necho "NEW $*" > %s/new.args\nexit ${NEW_RC:-0}\n' $W > $GD/retroarch; chmod 755 $GD/retroarch
echo "x" > $GD/retroarch.overrides.cfg; : > $GD/userdata/retroarch/cores/snes9x_libretro.so
printf '#!/bin/sh\necho "STOCK $*" > %s/stock.args\n' $W > stockbin; chmod 755 stockbin
# fake mount/umount: record only
printf '#!/bin/sh\necho "mount $*" >> %s/mnt.log; for a; do :; done; echo "x $a x" >> %s/mounts\n' $W $W > bin/mount
printf '#!/bin/sh\necho "umount $*" >> %s/mnt.log; : > %s/mounts\n' $W $W > bin/umount; chmod 755 bin/*
: > mounts
export PATH=$W/bin:$PATH RA_GAME_DIR=$GD RA_TARGET=$W/target RA_STOCKCOPY=$W/stockcopy RA_WRAPPER=$W/wrapper.sh RA_STATE=$W/state RA_MOUNTS=$W/mounts RA_TMP=$W/tmp
fail=0; ok(){ echo "PASS $1"; }; bad(){ echo "FAIL $1"; fail=1; }
cp stockbin stockcopy; cp stockbin target
echo "x $W/target x" > mounts   # what the fake mount would leave
sh $R on >/dev/null; [ -f state ] && ok "on says ON (already-on path)" || true
rm -f state mounts; : > mounts
sh $R status | grep -q OFF && ok status-off || bad status-off
sh $R on | grep -q 'redirect ON' && ok on || bad on
[ "$(grep -c "^mount" mnt.log)" -ge 2 ] && ok "two bind mounts" || bad "two bind mounts"
cp stockbin stockcopy; sh $R wrapper $W/w.sh; sh -n w.sh && ok wrapper-syntax || bad wrapper-syntax
grep -q "$GD" w.sh && ok gamedir-substituted || bad gamedir
# record: 284 bytes of padding, then the path, NUL padded to 256
touch tmp/game.zip; python3 - <<PEOF
open('$W/tmp/retro_tmp','wb').write(b'\0'*284+b'$W/tmp/game.zip'+b'\0'*100+b'\0'*40)
PEOF
HH=$(printf 'h%.0s' $(seq 1 256))
run(){ rm -f new.args stock.args; sh $W/wrapper.sh --fullscreen -c /tmp/retroarch.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH; echo "rc=$?"; }
run | grep -q rc=0 && grep -q "NEW --fullscreen -c /tmp/retroarch.cfg --appendconfig $GD/retroarch.overrides.cfg -L $GD/userdata/retroarch/cores/snes9x_libretro.so $W/tmp/game.zip" new.args && ok "new RA, our core, game from record, stock cfg + overrides" || { bad "new RA args"; cat new.args; }
[ ! -f stock.args ] && ok "stock not started" || bad "stock started"
# core we do not have: the stock core path is used (make it exist)
touch tmp/othercore.so; rm -f $GD/userdata/retroarch/cores/snes9x_libretro.so
rm -f new.args; sh $W/wrapper.sh -c /tmp/c.cfg -L $W/tmp/othercore.so $HH; grep -q "\-L $W/tmp/othercore.so" new.args && ok "menu's core used when ours is missing" || bad "other core"
# no such core anywhere -> stock
rm -f new.args stock.args; sh $W/wrapper.sh -L /nonexist/x_libretro.so $HH; [ -f stock.args ] && [ ! -f new.args ] && ok "no core -> stock, original args" || bad "no core fallback"
grep -q -- "-L /nonexist/x_libretro.so $HH" stock.args && ok "stock got the original args" || bad "orig args"
# no record -> stock
mv tmp/retro_tmp tmp/rt.bak; rm -f new.args stock.args; sh $W/wrapper.sh -L $W/tmp/othercore.so $HH; [ -f stock.args ] && ok "no game -> stock" || bad "no game fallback"; mv tmp/rt.bak tmp/retro_tmp
# pandory_rom route
mv tmp/retro_tmp tmp/rt.bak; echo "/udisk/roms/game.zip" > tmp/pandory_rom; rm -f new.args; sh $W/wrapper.sh -L $W/tmp/othercore.so $HH; grep -q "$W/tmp/game.zip" new.args && ok "pandory_rom route" || bad "pandory_rom route"; mv tmp/rt.bak tmp/retro_tmp
# new RA fails fast -> stock
rm -f new.args stock.args; NEW_RC=3 sh $W/wrapper.sh -L $W/tmp/othercore.so $HH; [ -f stock.args ] && ok "fast failure -> stock" || bad "fast failure fallback"
# new RA exits non-zero... mutant check: missing new binary -> stock
chmod 644 $GD/retroarch; rm -f stock.args; sh $W/wrapper.sh -L $W/tmp/othercore.so $HH; [ -f stock.args ] && ok "missing new RA -> stock" || bad "missing new RA"; chmod 755 $GD/retroarch
# off
echo "x $W/target x" > mounts
sh $R off | grep -q 'redirect OFF' && ok off || bad off
[ ! -e state ] && [ ! -e wrapper.sh ] && ok "temp files removed" || bad "temp files left"
# the front end ran the script twice (real log: ON, OFF 5 s later): a second plain run must leave it ON
rm -f state; : > mounts; sh $R >/dev/null; echo "x $W/target x" > mounts
sh $R >/dev/null; [ -f state ] && ok "double run stays ON" || bad "double run turned it OFF"
# redirect_off is the same file under another name
cp $R redirect_off.sh; sh redirect_off.sh >/dev/null; [ ! -e state ] && ok "redirect_off switches off" || bad "redirect_off"
sh $R on >/dev/null; cp stockbin stockcopy
# real device case 1: leftover bytes of an older, longer path after the NUL ('...game.zip' NUL '6.sfc')
rm -f tmp/pandory_rom
mkdir -p tmp/roms; : > tmp/roms/real.sfc
cp tmp/retro_tmp tmp/rt.bak
python3 -c "open('$W/tmp/retro_tmp','wb').write(b'\0'*284+b'$W/tmp/game.zip'+b'\0'+b'6.sfc'+b'\0'*60)"
rm -f new.args stock.args; sh $W/wrapper.sh -L $W/tmp/othercore.so $HH; grep -q "$W/tmp/game.zip" new.args && ok "leftover bytes after the NUL ignored" || bad "leftover bytes after NUL"
# real device case 2: record unusable, pandory_rom holds the absolute /tmp/roms path
mv tmp/rt.bak tmp/retro_tmp; mv tmp/retro_tmp tmp/rt.bak; echo "$W/tmp/roms/real.sfc" > tmp/pandory_rom; rm -f new.args stock.args
sh $W/wrapper.sh -L $W/tmp/othercore.so $HH; grep -q "$W/tmp/roms/real.sfc" new.args && ok "pandory_rom absolute /tmp/roms path" || bad "pandory_rom absolute path"
rm -f tmp/pandory_rom; mv tmp/rt.bak tmp/retro_tmp
# the entry named relative to the folder RetroArch is started in
rm -f tmp/pandory_rom; mkdir -p tmp/cwd; : > tmp/cwd/rel.sfc
python3 -c "open('$W/tmp/retro_tmp','wb').write(b'\0'*284+b'rel.sfc'+b'\0'*100)"
rm -f new.args stock.args; (cd tmp/cwd && sh $W/wrapper.sh -L $W/tmp/othercore.so $HH); grep -q "rel.sfc" new.args && ok "relative to the current folder" || bad "relative to cwd"
# the record names /tmp/roms/x (absolute, but only the bare name exists under TMP/roms): found by name
python3 -c "open('$W/tmp/retro_tmp','wb').write(b'\0'*284+b'/elsewhere/real.sfc'+b'\0'*100)"
rm -f new.args stock.args; sh $W/wrapper.sh -L $W/tmp/othercore.so $HH; grep -q "tmp/roms/real.sfc" new.args && ok "found by name under /tmp/roms" || bad "by name under /tmp/roms"
# mutant: a wrapper that ignores the record must fail the game test
rm -f tmp/pandory_rom; sh $R on >/dev/null; cp stockbin stockcopy; sed 's/skip=284/skip=0/' wrapper.sh > wm.sh; rm -f new.args stock.args; sh wm.sh -L $W/tmp/othercore.so $HH; grep -q "$W/tmp/game.zip" new.args && bad "MUTANT SURVIVED" || ok "mutant (wrong offset) caught"
[ $fail = 0 ] && echo ALL-PASS || echo SOME-FAILED
