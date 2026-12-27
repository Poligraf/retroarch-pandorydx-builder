#!/bin/bash
R="$(cd "$(dirname "$0")" && pwd)/redirect.sh"
W=$(mktemp -d /tmp/rt.XXXX); cd $W
mkdir -p game/userdata/retroarch/cores tmp bin; GD=$W/game
printf '#!/bin/sh\necho "NEW $*" > %s/new.args\necho "rec=$PANDORY_AUTOCREDIT_RECORD force=$PANDORY_AUTOCREDIT" > %s/credit.env\necho "s16=$PANDORY_ALSA_S16" >> %s/credit.env\nexit ${NEW_RC:-0}\n' $W $W $W $W > $GD/retroarch; chmod 755 $GD/retroarch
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
sh $R on >/dev/null; cp $R zzzredirect_off.sh; sh zzzredirect_off.sh >/dev/null; [ ! -e state ] && ok "zzzredirect_off switches off" || bad "zzzredirect_off"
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
# ---- core map and per-core layouts
python3 -c "open('$W/tmp/retro_tmp','wb').write(b'\0'*284+b'$W/tmp/game.zip'+b'\0'*100)"; rm -f tmp/pandory_rom
CD=$GD/userdata/retroarch/cores; : > $CD/snes9x_libretro.so
printf '# comment\nsnes9x2002 = snes9x   # trailing\nfceumm=nestopia_libretro.so\n' > $GD/core_map.txt
rm -f new.args; sh $W/wrapper.sh -L /usr/lib/libretro/snes9x2002_libretro.so $HH; grep -q -- "-L $CD/snes9x_libretro.so " new.args && ok "core_map: snes9x2002 -> our snes9x" || bad "core_map mapping"
# the map wins over a same-name core of ours
: > $CD/snes9x2002_libretro.so; rm -f new.args; sh $W/wrapper.sh -L /usr/lib/libretro/snes9x2002_libretro.so $HH; grep -q -- "-L $CD/snes9x_libretro.so " new.args && ok "core_map beats same-name core" || bad "map vs same name"
rm -f $CD/snes9x2002_libretro.so
# mapped core missing (nestopia not built): ignored, falls back to the menu's core path (made to exist)
: > tmp/fceumm_libretro.so; rm -f new.args; sh $W/wrapper.sh -L $W/tmp/fceumm_libretro.so $HH; grep -q -- "-L $W/tmp/fceumm_libretro.so " new.args && ok "missing mapped core ignored" || bad "missing mapped core"
# unmapped core: unchanged behaviour
rm -f new.args; sh $W/wrapper.sh -L /usr/lib/libretro/snes9x_libretro.so $HH; grep -q -- "-L $CD/snes9x_libretro.so " new.args && ok "unmapped core unchanged" || bad "unmapped"
# layouts
mkdir -p $GD/layouts; echo 'input_player1_a = "c"' > $GD/layouts/snes9x.cfg
rm -f new.args; sh $W/wrapper.sh -c /tmp/c.cfg -L /usr/lib/libretro/snes9x2002_libretro.so $HH; grep -q -- "--appendconfig $GD/retroarch.overrides.cfg|$GD/layouts/snes9x.cfg -L" new.args && ok "layout of the RUNNING core appended" || { bad "layout"; cat new.args; }
rm -f new.args; sh $W/wrapper.sh -L $W/tmp/fceumm_libretro.so $HH; grep -q "layouts" new.args && bad "layout leaked to another core" || ok "no layout for other cores"
# mutants: map ignored; layout ignored
sed 's/core_map.txt/core_map.none/' wrapper.sh > wm1.sh; rm -f new.args; sh wm1.sh -L /usr/lib/libretro/snes9x2002_libretro.so $HH 2>/dev/null; [ -f new.args ] && grep -q -- "-L $CD/snes9x_libretro.so " new.args && bad "MUTANT map survived" || ok "mutant (map ignored) caught"
sed 's|/layouts/|/layoutz/|' wrapper.sh > wm2.sh; rm -f new.args; sh wm2.sh -L /usr/lib/libretro/snes9x2002_libretro.so $HH; grep -q "layouts" new.args && bad "MUTANT layout survived" || ok "mutant (layout ignored) caught"
# ---- auto core by extension (a core the stock menu never asks for)
rm -f $GD/core_map.txt $CD/*.so; : > $CD/nestopia_libretro.so; : > $CD/fceumm_libretro.so; : > tmp/stockcore_libretro.so
printf 'supported_extensions = "nes|fds|UNF"\n' > $CD/nestopia_libretro.info; cp $CD/nestopia_libretro.info $CD/fceumm_libretro.info
: > tmp/roms/game.nes; python3 -c "open('$W/tmp/retro_tmp','wb').write(b'\0'*284+b'$W/tmp/roms/game.nes'+b'\0'*100)"
rm -f new.args; sh $W/wrapper.sh -L $W/tmp/stockcore_libretro.so $HH; grep -q -- "-L $CD/fceumm_libretro.so " new.args && ok "auto core by extension (alphabetical)" || { bad "auto core"; cat new.args; }
printf 'nestopia\nfceumm\n' > $GD/core_priority.txt; rm -f new.args; sh $W/wrapper.sh -L $W/tmp/stockcore_libretro.so $HH; grep -q -- "-L $CD/nestopia_libretro.so " new.args && ok "core_priority.txt order wins" || bad "priority"
printf 'auto = off\n' > $GD/core_map.txt; rm -f new.args; sh $W/wrapper.sh -L $W/tmp/stockcore_libretro.so $HH; grep -q -- "-L $W/tmp/stockcore_libretro.so " new.args && ok "auto = off keeps the menu's core" || bad "auto off"
rm -f $GD/core_map.txt; : > tmp/roms/game.zip; python3 -c "open('$W/tmp/retro_tmp','wb').write(b'\0'*284+b'$W/tmp/roms/game.zip'+b'\0'*100)"
rm -f new.args; sh $W/wrapper.sh -L $W/tmp/stockcore_libretro.so $HH; grep -q -- "-L $W/tmp/stockcore_libretro.so " new.args && ok "zip keeps the menu's core" || bad "zip auto"
python3 -c "open('$W/tmp/retro_tmp','wb').write(b'\0'*284+b'$W/tmp/roms/game.nes'+b'\0'*100)"
sed 's/supported_extensions/supported_extensionz/' wrapper.sh > wm3.sh; rm -f new.args; sh wm3.sh -L $W/tmp/stockcore_libretro.so $HH; grep -q "nestopia\|fceumm" new.args && bad "MUTANT auto survived" || ok "mutant (auto broken) caught"
[ $fail = 0 ] && echo ALL-PASS || echo SOME-FAILED
# ---- the config: this box's own, copied once, then used (boxes differ: nothing is shipped)
rm -f $GD/core_map.txt $GD/retroarch.cfg $GD/retroarch.cfg.old-pdxkbd; rm -f $CD/snes9x2002_libretro.so
printf 'input_player1_a = "d"\naudio_driver = "tinyalsa"\ninput_joypad_driver = "nul"\n' > tmp/box1.cfg
rm -f new.args; sh $W/wrapper.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
cmp -s <(grep -v '^audio_driver\|^input_remapping_directory\|^core_options_path\|^savefile\|^savestate\|^global_core_options' tmp/box1.cfg) <(grep -v '^audio_driver\|^input_remapping_directory\|^core_options_path\|^savefile\|^savestate\|^global_core_options' $GD/retroarch.cfg) && ok "first start: the box's config copied" || bad "config not copied"
grep -q 'audio_driver = "alsathread"' $GD/retroarch.cfg && ok "tinyalsa -> alsathread in our copy" || bad "tinyalsa fix"
printf 'fbalpha2012_dipswitch_punkshot_Coinage = "x"\nsnes9x_foo = "box"\n' > $W/tmp/pandory-options.cfg; rm -f $GD/pandory-options.cfg $GD/retroarch.cfg; rm -f new.args; sh $W/wrapper.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
cmp -s $W/tmp/pandory-options.cfg $GD/pandory-options.cfg && ok "first start: the box's core options copied" || bad "core options not copied"
grep -qx "core_options_path = \"$GD/pandory-options.cfg\"" $GD/retroarch.cfg && [ "$(grep -c '^core_options_path' $GD/retroarch.cfg)" = 1 ] && ok "core_options_path points at our copy (once)" || bad "core_options_path"
echo 'snes9x_foo = "changed"' >> $GD/pandory-options.cfg; echo 'x' > $W/tmp/pandory-options.cfg; sh $W/wrapper.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
grep -q 'changed' $GD/pandory-options.cfg && [ "$(grep -c '^core_options_path' $GD/retroarch.cfg)" = 1 ] && ok "second start: our options kept, path not duplicated" || bad "options overwritten"
for K in savefile_directory:saves savestate_directory:states; do grep -qx "${K%%:*} = \"$GD/data/retroarch/${K#*:}\"" $GD/retroarch.cfg && [ "$(grep -c "^${K%%:*} =" $GD/retroarch.cfg)" = 1 ] && [ -d $GD/data/retroarch/${K#*:} ] && ok "${K%%:*} is in our folder (once)" || bad "${K%%:*} not in our folder"; done
grep -qx 'savefiles_in_content_dir = "false"' $GD/retroarch.cfg && ok "no saves next to the roms" || bad "savefiles_in_content_dir"
# without global_core_options RetroArch uses its own per-core options file and ignores pandory-options.cfg after the first game
grep -qx 'global_core_options = "true"' $GD/retroarch.cfg && [ "$(grep -c '^global_core_options' $GD/retroarch.cfg)" = 1 ] && ok "global_core_options true (once): RetroArch reads pandory-options.cfg every start" || bad "global_core_options"
sed -i 's/^global_core_options = .*/global_core_options = "false"/' $GD/retroarch.cfg; sh $W/wrapper.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
grep -qx 'global_core_options = "true"' $GD/retroarch.cfg && [ "$(grep -c '^global_core_options' $GD/retroarch.cfg)" = 1 ] && ok "a global_core_options false in our copy is put back to true" || bad "global_core_options false stayed"
sed 's/"global_core_options|true"//' wrapper.sh > wm7.sh; sed -i '/^global_core_options/d' $GD/retroarch.cfg; sh wm7.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH; grep -q '^global_core_options = "true"' $GD/retroarch.cfg && bad "MUTANT global_core_options survived" || ok "mutant (global_core_options not set) caught"
sh $W/wrapper.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
# mutant: a wrapper that does not set the save folder must fail the check above
sed 's/savefile_directory|/savefile_directorz|/' wrapper.sh > wm5.sh; sed -i 's/^savefile_directory = .*//' $GD/retroarch.cfg; sh wm5.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH; grep -qx "savefile_directory = \"$GD/data/retroarch/saves\"" $GD/retroarch.cfg && bad "MUTANT save folder survived" || ok "mutant (save folder not set) caught"
sh $W/wrapper.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
grep -qx "input_remapping_directory = \"$GD/remaps\"" $GD/retroarch.cfg && [ "$(grep -c '^input_remapping_directory' $GD/retroarch.cfg)" = 1 ] && [ -d $GD/remaps ] && ok "remaps saved in our folder (once)" || bad "remap directory"
# remaps pre-filled from pandory.xml + keymaps (they sit beside the RetroArch folder: $W/pandory.xml, $W/keymaps)
touch $W/tmp/game.zip; python3 -I -c "open('$W/tmp/retro_tmp','wb').write(b'\0'*284+b'$W/tmp/game.zip'+b'\0'*100+b'\0'*40)"
: > $GD/userdata/retroarch/cores/snes9x_libretro.so
mkdir -p $W/keymaps; echo 'input_player1_btn_b = "9"' > $W/keymaps/kk.rmp; echo 'input_player1_btn_b = "1"' > $W/keymaps/emu.rmp
printf '<emulators>\n<emulator suffix="X" folder="x" core="snes9x" keymap="emu" />\n</emulators>\n<roms>\n<rom name="other.zip" keymap="zz" />\n</roms>\n' > $W/pandory.xml
rm -rf $GD/remaps; sh $W/wrapper.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
[ "$(cat $GD/remaps/snes9x/snes9x.rmp 2>/dev/null)" = 'input_player1_btn_b = "1"' ] && ok "remap: the emulator's keymap becomes the core remap" || bad "emulator keymap"
printf '<roms>\n<rom name="game.zip" keymap="kk" core="x"/>\n</roms>\n<emulators>\n<emulator core="snes9x" keymap="emu" />\n</emulators>\n' > $W/pandory.xml
rm -rf $GD/remaps; sh $W/wrapper.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
[ "$(cat $GD/remaps/snes9x/game.rmp 2>/dev/null)" = 'input_player1_btn_b = "9"' ] && [ ! -e $GD/remaps/snes9x/snes9x.rmp ] && ok "remap: the game's own keymap wins and becomes a game remap" || bad "rom keymap"
echo 'edited by the player' > $GD/remaps/snes9x/game.rmp; sh $W/wrapper.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
[ "$(cat $GD/remaps/snes9x/game.rmp)" = 'edited by the player' ] && ok "remap: a file the player edited is never overwritten" || bad "remap overwritten"
rm -rf $GD/remaps $W/pandory.xml; sh $W/wrapper.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH; [ -z "$(ls $GD/remaps/snes9x 2>/dev/null)" ] && ok "remap: no pandory.xml, nothing copied" || bad "no xml"
# free play: switched on once per game that has the option, then left alone
printf 'snes9x_dipswitch_game_Free_play = "(Default) Off"\nsnes9x_dipswitch_other_Free_play = "(Default) Off"\n' >> $GD/pandory-options.cfg; rm -f $GD/freeplay.done
sh $W/wrapper.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
grep -qx 'snes9x_dipswitch_game_Free_play = "On"' $GD/pandory-options.cfg && grep -qx 'snes9x_dipswitch_other_Free_play = "(Default) Off"' $GD/pandory-options.cfg && ok "free play: on for the started game only" || bad "free play on"
sed -i 's|^snes9x_dipswitch_game_Free_play = .*|snes9x_dipswitch_game_Free_play = "Off"|' $GD/pandory-options.cfg; sh $W/wrapper.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
grep -qx 'snes9x_dipswitch_game_Free_play = "Off"' $GD/pandory-options.cfg && ok "free play: the player's later choice is kept" || bad "free play overwritten"

# CPU overclock above 100 is set back to 100 (SNK boards warning); the "overclock" file keeps it
printf 'fbalpha2012_cpu_speed_adjust = "200"\nfba-cpu-speed-adjust = "200"\nfbneo-cpu-speed-adjust = "150"\n' >> $GD/pandory-options.cfg
sh $W/wrapper.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
[ "$(grep -c '^[a-z0-9_-]*cpu[-_]speed[-_]adjust = "100"' $GD/pandory-options.cfg)" = 3 ] && ok "overclock: all three FBA spellings set to 100" || bad "overclock not reset"
sed -i 's/^fbalpha2012_cpu_speed_adjust = .*/fbalpha2012_cpu_speed_adjust = "200"/' $GD/pandory-options.cfg; touch $GD/overclock; sh $W/wrapper.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
grep -qx 'fbalpha2012_cpu_speed_adjust = "200"' $GD/pandory-options.cfg && ok "overclock: the overclock file keeps the player's value" || bad "overclock file ignored"; rm -f $GD/overclock
sed 's/fbalpha2012_cpu_speed_adjust|fbneo/fbalpha2012_cpu_speed_adjusz|fbneo/' wrapper.sh > wm6.sh; sed -i 's/^fbalpha2012_cpu_speed_adjust = .*/fbalpha2012_cpu_speed_adjust = "200"/' $GD/pandory-options.cfg; sh wm6.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH; grep -qx 'fbalpha2012_cpu_speed_adjust = "200"' $GD/pandory-options.cfg && ok "mutant (overclock key missed) caught" || bad "MUTANT overclock survived"
sh $W/wrapper.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
# FBA core, a game the options file does not list yet: the line is added once
: > $GD/userdata/retroarch/cores/fbalpha2012_libretro.so; touch $W/tmp/game.zip; rm -f $GD/freeplay.done; sed -i '/Free_play/d' $GD/pandory-options.cfg
sh $W/wrapper.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/fbalpha2012_libretro.so $HH
[ "$(grep -c '^fbalpha2012_dipswitch_game_Free_play = "On"' $GD/pandory-options.cfg)" = 1 ] && ok "free play: line added for an unlisted FBA game" || bad "free play add"
sh $W/wrapper.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/fbalpha2012_libretro.so $HH
[ "$(grep -c 'Free_play' $GD/pandory-options.cfg)" = 1 ] && ok "free play: added only once" || bad "free play twice"
rm -f $GD/userdata/retroarch/cores/fbalpha2012_libretro.so
grep -q -- "-c $GD/retroarch.cfg " new.args && ok "RetroArch is given OUR copy (-c)" || bad "-c not ours"
# a second start with another box's/game's file: our copy stays, not overwritten
printf 'input_player1_a = "z"\n' > tmp/box2.cfg; rm -f new.args; sh $W/wrapper.sh -c $W/tmp/box2.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
grep -q 'input_player1_a = "d"' $GD/retroarch.cfg && grep -q -- "-c $GD/retroarch.cfg " new.args && ok "second start: the copy is kept and used" || bad "copy overwritten"
# a copy saved by the old build that forced pdxkbd is put aside and replaced by the box's own
printf 'input_joypad_driver = "pdxkbd"\n' > $GD/retroarch.cfg; rm -f new.args; sh $W/wrapper.sh -c $W/tmp/box2.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
[ -f $GD/retroarch.cfg.old-pdxkbd ] && grep -q 'input_player1_a = "z"' $GD/retroarch.cfg && ok "old pdxkbd config replaced from the box" || bad "pdxkbd config kept"
# the amendments to the box's copy: sound card, no joypad driver, the video driver and menu this build has
printf 'audio_device = ""\ninput_joypad_driver = "udev"\nvideo_driver = "drm"\nmenu_driver = "xmb"\ninput_player1_a = "d"\n' > tmp/box3.cfg
rm -f $GD/retroarch.cfg; sh $W/wrapper.sh -c $W/tmp/box3.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
grep -q '^audio_device = "internal"' $GD/retroarch.cfg && grep -q '^input_joypad_driver = "nul"' $GD/retroarch.cfg && grep -q '^video_driver = "gl"' $GD/retroarch.cfg && grep -q '^menu_driver = "rgui"' $GD/retroarch.cfg && grep -q 'input_player1_a = "d"' $GD/retroarch.cfg && ok "copy amended (audio internal, joypad nul, gl, rgui), the box's keys untouched" || bad "amend"
# a copy made from RetroArch's own saved defaults (start = enter) is put aside and copied again from the box's config
printf 'input_player1_start = "enter"\ninput_player1_a = "x"\n' > $GD/retroarch.cfg; rm -f $GD/retroarch.cfg.old-defaults
sh $W/wrapper.sh -c $W/tmp/box3.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
[ -f $GD/retroarch.cfg.old-defaults ] && grep -q 'input_player1_a = "d"' $GD/retroarch.cfg && ok "RetroArch-defaults copy replaced from the box's config" || bad "defaults copy kept"
# an existing copy with an empty sound card (static) is corrected at the next start
printf 'audio_device = ""\ninput_player1_a = "d"\n' > $GD/retroarch.cfg
sh $W/wrapper.sh -c $W/tmp/box3.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
grep -q '^audio_device = "internal"' $GD/retroarch.cfg && grep -q 'input_player1_a = "d"' $GD/retroarch.cfg && ok "existing copy: empty audio_device -> internal at every start" || bad "audio not healed"
# auto credit: on for the arcade cores, off for the others; files in the folder force it either way
touch tmp/game.zip; rm -f tmp/pandory_rom; python3 - <<PEOF
open('$W/tmp/retro_tmp','wb').write(b'\0'*284+b'$W/tmp/game.zip'+b'\0'*100+b'\0'*40)
PEOF
t_credit(){ rm -f credit.env; sh $W/wrapper.sh -c $W/tmp/box3.cfg -L $1 $HH; sed -n 's/.*force=//p' credit.env; }
touch $W/tmp/fbalpha2012_libretro.so $W/tmp/mame2003_libretro.so $W/tmp/fceumm_libretro.so; rm -f $GD/autocredit $GD/nocredit
t_credit $W/tmp/fbalpha2012_libretro.so >/dev/null; grep -q 's16=1' credit.env && ok "16-bit sound switch is exported to RetroArch" || bad "s16 switch"
[ "$(t_credit $W/tmp/fbalpha2012_libretro.so)" = 1 ] && ok "auto credit: on for fbalpha2012" || bad "credit fba on"
[ "$(t_credit $W/tmp/mame2003_libretro.so)" = 1 ] && ok "auto credit: on for mame2003" || bad "credit mame on"
[ "$(t_credit $W/tmp/fceumm_libretro.so)" = 0 ] && ok "auto credit: off for a console core" || bad "credit console off"
touch $GD/nocredit; [ "$(t_credit $W/tmp/fbalpha2012_libretro.so)" = 0 ] && ok "auto credit: nocredit wins on an arcade core" || bad "credit nocredit"
rm -f $GD/nocredit; touch $GD/autocredit; [ "$(t_credit $W/tmp/fceumm_libretro.so)" = 1 ] && ok "auto credit: autocredit forces it on a console core" || bad "credit autocredit"
rm -f $GD/autocredit
# "name = stock" in core_map.txt keeps the menu's own core even though we have one of the same name
touch $W/tmp/stockname_libretro.so; : > $GD/userdata/retroarch/cores/stockname_libretro.so; echo "stockname = stock" > $GD/core_map.txt
rm -f new.args; sh $W/wrapper.sh -c $W/tmp/box3.cfg -L $W/tmp/stockname_libretro.so $HH
grep -q -- "-L $W/tmp/stockname_libretro.so" new.args && ok "core_map: 'name = stock' keeps the menu's own core" || { bad "stock core map"; cat new.args; }
echo "stockname = nonexistent" > $GD/core_map.txt; rm -f new.args; sh $W/wrapper.sh -c $W/tmp/box3.cfg -L $W/tmp/stockname_libretro.so $HH
grep -q -- "-L $GD/userdata/retroarch/cores/stockname_libretro.so" new.args && ok "core_map: a missing target still falls back to our core of that name" || bad "map fallback"
rm -f $GD/core_map.txt $GD/userdata/retroarch/cores/stockname_libretro.so
echo "$([ $fail = 0 ] && echo ALL-PASS || echo SOME-FAILED)"
# the wrapper's first line is always logged, and a shell error inside it lands in the log (not nowhere)
rm -f $GD/redirect.log; sh $W/wrapper.sh -c $W/tmp/box1.cfg -L /usr/lib/libretro/snes9x_libretro.so $HH
grep -q "wrapper: started by" $GD/redirect.log && ok "first line logged" || bad "first line not logged"
# the CRT version: never hand a game to the stock RetroArch unless the box is on its TV setting. Three ways into the stock one: fast failure, no game, no core.
cp stockbin stockcopy; chmod 755 stockcopy; cp $GD/retroarch ra.normal; { cat ra.normal; printf '#\000\001x\000[CRT] Pandory CRT patch: %%s.\000y\n'; } > ra.crt; export RA_BOXMODES=$W/boxmodes
crtcase() {  # crtcase WRAPPER -> prints how many of the three ways started the stock one
    n=0
    rm -f stock.args; NEW_RC=3 sh $1 -L $W/tmp/othercore.so $HH; [ -f stock.args ] && n=$((n+1))
    mv tmp/retro_tmp tmp/rt.bak; mv tmp/pandory_rom tmp/pr.bak 2>/dev/null; rm -f stock.args; sh $1 -L $W/tmp/othercore.so $HH; [ -f stock.args ] && n=$((n+1)); mv tmp/rt.bak tmp/retro_tmp; mv tmp/pr.bak tmp/pandory_rom 2>/dev/null
    rm -f stock.args; sh $1 -L /nonexist/x_libretro.so $HH; [ -f stock.args ] && n=$((n+1)); echo $n; }
cat ra.crt > $GD/retroarch
for BM in 640x480p60 1024x768p60 1280x720p60 ""; do echo "$BM" > boxmodes; [ "$(crtcase wrapper.sh)" = 0 ] && ok "CRT version, box '$BM': stock never started" || bad "CRT version, box '$BM': stock started"; done
rm -f boxmodes; [ "$(crtcase wrapper.sh 2>/dev/null)" = 0 ] && ok "CRT version, box setting unreadable: stock never started" || bad "CRT version, unreadable setting"
echo 384x224p65 > boxmodes; [ "$(crtcase wrapper.sh)" = 3 ] && ok "CRT version, box on 384x224: stock fallback works" || bad "CRT version, 384x224: no fallback"
echo 640x480p60 > boxmodes; sed 's/^stock_ok() {/stock_ok() { return 0/' wrapper.sh > wm9.sh; [ "$(crtcase wm9.sh)" = 3 ] && ok "mutant (no check) is caught" || bad "MUTANT without the check survived"
cat ra.normal > $GD/retroarch; [ "$(crtcase wrapper.sh)" = 3 ] && ok "normal version, box on 640x480: stock fallback as before" || bad "normal version lost its fallback"
# detailed log (the file debug): same program, same arguments, same exit code, and the output ends up in redirect-ra.log
cp stockbin stockcopy; chmod 755 stockcopy; echo 384x224p65 > boxmodes; sed 's/^exit /echo "ralog line"; exit /' ra.normal > $GD/retroarch; cp "$(dirname $R)/debug_run.sh" $GD/; : > $GD/redirect-ra.log
rm -f new.args; sh wrapper.sh -L $W/tmp/othercore.so $HH; grep -v -- --verbose new.args | sed 's/  */ /g' > a.plain; : > $GD/debug; rm -f new.args; sh wrapper.sh -L $W/tmp/othercore.so $HH; RC1=$?
[ -s a.plain ] && [ "$(sed 's/ --verbose//; s/  */ /g' new.args)" = "$(cat a.plain)" ] && grep -q -- --verbose new.args && ok "debug: same arguments plus --verbose" || bad "debug: arguments differ"
[ $RC1 = 0 ] && grep -q "=== end, exit code 0" $GD/redirect-ra.log && [ "$(grep -c "ralog line" $GD/redirect-ra.log)" = 2 ] && ok "debug: output in redirect-ra.log" || bad "debug: log"
rm -f stock.args; NEW_RC=3 sh wrapper.sh -L $W/tmp/othercore.so $HH; [ -f stock.args ] && ok "debug: fast failure -> stock" || bad "debug: fallback lost"
rm $GD/debug_run.sh; rm -f new.args; sh wrapper.sh -L $W/tmp/othercore.so $HH; [ -f new.args ] && ok "debug without debug_run.sh still starts the game" || bad "debug without helper"; rm $GD/debug
echo "$([ $fail = 0 ] && echo ALL-PASS-2 || echo SOME-FAILED-2)"
