RetroArch builder for the Pandory DX
====================================

Builds the newest stable RetroArch and the libretro cores you pick, for the Pandory DX (Cortex-A7, Mali-400), on your own PC.
It downloads the sources from GitHub when it runs, so the PC must be online. No ROMs are needed.

Start it (one file for your system):
  Linux    Build RetroArch (Linux).sh      (double-click, or run it in a terminal)
  Windows  Build RetroArch (Windows).bat   (uses WSL, Windows' own Linux: it offers to set it up)
  Mac      Build RetroArch (Mac).command   (needs Docker Desktop, OrbStack or Colima; slow on Apple-silicon Macs)

It asks, and Enter picks the usual choice:
  1. What to build: RetroArch only, cores only, or both.
  2. Which RetroArch: the newest stable release (the default), or an earlier version you type.
     The Pandory changes (the cabinet keys as two joysticks, the starting volume, the rewind settings) were written for v1.22.2;
     a much newer or older version may refuse to build: it says so, and "cores only" still works.
  3. Which cores: a short numbered list (builder/cores.txt). Type numbers, Enter for the starred ones, "a" for all of them.
     To offer another core, add a line to builder/cores.txt (libretro-super's name | system | y or n).

The result is in the folder "output":
  pandory/ and roms_pandory/    copy both to the root of the Pandory's USB stick or SD card (they merge with what is there)
  retroarch.zip                 the same, zipped (RetroArch builds only)
  retroarch-pandory.patch       what differs from RetroArch's own source
  logs/build.log                send this if something failed
"Cores only" gives just pandory/retroarch/userdata/retroarch/cores/, which adds the cores to an RetroArch already on the card.

Time: RetroArch alone is a few minutes; each core from under a minute to some minutes. Everything the build makes is removed
when it ends (also after a failure or Ctrl+C); only "output" stays.

What is on your PC afterwards: nothing but this folder. Tools it may install (with your permission): git, make, gcc, zip, unzip,
python3, perl (Linux); WSL's Ubuntu (Windows); a Docker image called retroarch-pandorydx-builder (Mac; remove with
"docker rmi retroarch-pandorydx-builder").

Not tested on the device unless the release says so. Source of this builder: https://github.com/Poligraf/retroarch-pandorydx-builder
Licences: RetroArch is GPLv3; each core has its own licence (copied into pandory/retroarch/licenses/). The compiler is Linaro GCC 6.3.1.
