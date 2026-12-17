#!/bin/bash
# Builds RetroArch and/or cores for the Pandory DX: double-click this in the Finder. The building is done in Docker's Linux
# (Docker Desktop, OrbStack or Colima). The compiler in the kit is a 64-bit PC (x86) program, so on an Apple-silicon Mac Docker runs
# it through emulation: it works but is slower.
KIT="$(cd "$(dirname "$0")" && pwd)"
IMAGE=retroarch-pandorydx-builder
echo "== RetroArch builder for the Pandory DX (Mac) =="
echo
for d in /usr/local/bin /opt/homebrew/bin "$HOME/.orbstack/bin" /Applications/Docker.app/Contents/Resources/bin; do
    [ -x "$d/docker" ] && case ":$PATH:" in *":$d:"*) ;; *) PATH="$PATH:$d" ;; esac
done
if ! command -v docker > /dev/null 2>&1; then
    echo "This needs Docker, which runs the Linux the builder works in. Any one of these, free for personal use:"
    echo "  Docker Desktop  https://www.docker.com/products/docker-desktop/"
    echo "  OrbStack        https://orbstack.dev"
    echo "Install one, open it once, then double-click this again."
    read -r -p "Open the Docker Desktop page now? [Y/n] " a
    case "${a:-y}" in [Nn]*) ;; *) open "https://www.docker.com/products/docker-desktop/" ;; esac
    exit 1
fi
if ! docker info > /dev/null 2>&1; then
    echo "Starting Docker ..."
    open -a OrbStack 2> /dev/null || open -a Docker 2> /dev/null || { command -v colima > /dev/null && colima start; }
    for _ in $(seq 1 90); do docker info > /dev/null 2>&1 && break; sleep 2; done
    docker info > /dev/null 2>&1 || { echo "Docker did not start: open Docker Desktop (or OrbStack) yourself, then run this again."; exit 1; }
fi
echo "Getting the builder's Linux ready (the first time takes a few minutes; to remove it later: docker rmi $IMAGE) ..."
docker build --platform linux/amd64 -q -t "$IMAGE" "$KIT/builder/mac" > /dev/null && docker image prune -f > /dev/null 2>&1 || { echo "Could not make the builder's Linux (is the Mac online?)."; exit 1; }
TTY=""; [ -t 0 ] && TTY="-it"
docker run --rm --platform linux/amd64 $TTY -v "$KIT":/kit "$IMAGE" bash /kit/builder/mac-in-container.sh "$@"
status=$?
if [ -d "$KIT/output/pandory" ]; then
    echo; echo "Your files are in $KIT/output : copy the folders 'pandory' and 'roms_pandory' to the root of the Pandory's USB stick or SD card."
    open "$KIT/output"
fi
exit $status
