#!/bin/bash
# Run by windows.ps1 inside WSL: the kit is copied into the Linux side (building on the Windows drive is many times slower),
# built there, output/ copied back beside the kit, and the copy in WSL removed again.
#   windows-run.sh WINDOWS_KIT_FOLDER    (as a WSL path, /mnt/c/...)
set -u
WINKIT="$1"
KIT="$HOME/retroarch-builder"
finish() {
    # (also after an error or Ctrl+C: what was built goes to Windows, and nothing of the build stays in WSL)
    if [ -d "$KIT/output" ]; then
        echo; echo "Copying the result back to Windows ($WINKIT/output) ..."
        mkdir -p "$WINKIT/output"; cp -r "$KIT/output/." "$WINKIT/output/"
    fi
    echo "Removing the build files ..."
    rm -rf "$KIT"
}
trap finish EXIT
echo "Copying the builder into WSL ($KIT) ..."
rm -rf "$KIT"; mkdir -p "$KIT"
for item in builder sdk "Build RetroArch (Linux).sh" README.txt; do [ -e "$WINKIT/$item" ] && cp -r "$WINKIT/$item" "$KIT/"; done
chmod +x "$KIT/Build RetroArch (Linux).sh" "$KIT/builder/"*.sh
find "$KIT/sdk" -type f \( -path '*/bin/*' -o -path '*/libexec/*' \) -exec chmod +x {} + 2>/dev/null
echo
"$KIT/Build RetroArch (Linux).sh"
