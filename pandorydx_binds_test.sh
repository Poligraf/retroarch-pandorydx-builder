#!/bin/sh
# Cabinet keys through the pdxkbd driver with the config RetroArch really ends up with when the stock menu starts a game:
# the stock /tmp/retroarch.cfg binds (pandorydx_stock_binds.cfg) with retroarch.overrides.cfg appended (last value wins,
# as --appendconfig). Usage: sh pandorydx_binds_test.sh [RetroArch source tree]   (default ../work/retroarch)
# MUTANT=1: leave the *_btn lines out of the overrides (the reported bug); the test must then fail.
set -e
HERE=$(cd "$(dirname "$0")" && pwd); RA=${1:-$HERE/../work/retroarch}; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
eval "$(sed -n '/^write_overrides() {/,/^}/p' "$HERE/pandorydx-build.sh")"
write_overrides > "$T/ovr.cfg"
[ "${MUTANT:-0}" = 1 ] && sed -i '/^input_player[12]_[a-z0-9]*_btn = /d' "$T/ovr.cfg"
awk -F' = ' '/^[a-z]/{gsub(/"/,"",$2); v[$1]=$2} END{for(k in v) print k" "v[k]}' "$HERE/pandorydx_stock_binds.cfg" "$T/ovr.cfg" > "$T/merged"
get() { awk -v k="$1" '$1==k{print $2}' "$T/merged"; }
[ "$(get input_menu_toggle_gamepad_combo)" = 7 ] || { echo "FAIL menu combo is $(get input_menu_toggle_gamepad_combo), want 7 (hold Start)"; exit 1; }
[ "$(get input_menu_toggle_btn)" = nul ] || { echo "FAIL input_menu_toggle_btn"; exit 1; }
# RetroPad ids: B Y SELECT START UP DOWN LEFT RIGHT A X L R L2 R2 L3 R3
N="b y select start up down left right a x l r l2 r2 l3 r3"
for P in 1 2; do i=0; for n in $N; do
    echo "$((P-1)) $i $(get input_player${P}_$n || true) $(get input_player${P}_${n}_btn || true)" | awk 'NF==4' ; i=$((i+1))
done; done > "$T/binds"
cc -O1 -I"$RA" -I"$RA/libretro-common/include" -DPANDORYDX -o "$T/t" "$HERE/pandorydx_binds_test.c" "$RA/input/drivers_joypad/pandorydx_joypad.c"
"$T/t" "$(get input_enable_hotkey_btn)" "$(get input_exit_emulator_btn)" < "$T/binds"
