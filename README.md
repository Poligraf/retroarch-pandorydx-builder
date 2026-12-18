# RetroArch builder for the Pandory DX

Fetches the latest standalone RetroArch (and libretro cores through libretro-super), builds them with the Pandory
toolchain (Linaro GCC 6.3.1 against the device's own libraries) and packs `retroarch.zip` for the card.

Not tested on the device unless a release says so. No ROMs, no binaries and no copies of the box's files are in this repo.

## The user kit (build it on your own PC, no toolchain checkout needed)

`kit/make-kit.sh --toolchain /opt/pandorydx --out DIR` makes `retroarch-builder-linux.tar.gz`, `-windows.zip` and `-mac.zip`
(about 170-215 MB each: the Linaro compiler, the device libraries the build links, the API headers, the builder). The user
starts one file (`Build RetroArch (Linux).sh`, `(Windows).bat` through WSL, `(Mac).command` through Docker) and chooses what to
build (RetroArch, cores, both), which RetroArch (newest stable by default) and which cores (`cores.txt`, a short list). The result
is `output/pandory` + `output/roms_pandory`. Tested: the Linux kit from a fresh extract (RetroArch v1.22.2 and two cores).
Not tested: the Windows and Mac starters.

## Build (with the toolchain checkout)

Needs `/opt/pandorydx` (the Pandory toolchain checkout), git, make, python3, zip, ccache optional.

    bash pandorydx-build.sh                 # RetroArch + the default core list, then the zip (long)
    bash pandorydx-build.sh --ra-only       # RetroArch only
    bash pandorydx-build.sh --cores "snes9x picodrive"   # chosen cores
    bash pandorydx-build.sh --package-only  # only re-make the zip (text changes)

Output goes to `out/`: `retroarch.zip`, `retroarch-pandory.patch`, `BUILD_REPORT.txt`, `versions.lock`.
Extract the zip onto the root of the card (`pandory/retroarch/` and `roms_pandory/scripts/`).

## What is in it

- `Makefile.pandorydx`: RetroArch build for the device (Linaro, `-O3`, cortex-a7 NEON, mbedTLS for achievements).
- `retroarch-pandorydx-source.patch`: small RetroArch source patch: `pdxkbd`, a keyboard-as-joystick driver with two pads
  (as the OpenDingux ports do), volume that starts at -22 dB, RetroFW's rewind defaults.
- `pandorydx-build.sh`: fetch, build, config files (`retroarch.overrides.cfg`, `retroarch.layout.cfg`, the SNES core layout),
  launcher, README and the zip, then `audit_pkg.sh`.
- `redirect.sh` (also shipped as `redirect_off.sh`): session-only bind mount that makes games started by the stock menu run
  this RetroArch. It changes no file on the box; a power cycle undoes it.
  Core choice: `core_map.txt`, same-name core, then automatic by file extension from the cores' `.info` (order: `core_priority.txt`), then the stock core. `layouts/<core>.cfg` is appended for the core that runs.

## Tests (on a PC)

    bash redirect_test.sh                   # the redirect wrapper with fake mounts; includes a mutant check by hand
    gcc ... pandorydx_joypad_test.c         # the two-pad joystick driver (see the header of the file)
    sh pandorydx_binds_test.sh              # stock menu binds + overrides through the driver; MUTANT=1 sh ... must fail

## Hotkeys

Hold 1 and press: A quicksave, B quickload, C rewind, D cheats, E/F previous/next slot, 2 menu, Down quit.
Hold 1 for 2 seconds (nothing else): menu (RetroArch's "hold Start" gamepad combo; the cabinet has no Select).
These live in `retroarch.overrides.cfg`, not in the stock `keymaps/*.rmp` (those are only RetroPad button swaps).
