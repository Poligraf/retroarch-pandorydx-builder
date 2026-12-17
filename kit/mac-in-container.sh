#!/bin/bash
# Run inside the builder's Linux by "Build RetroArch (Mac).command": the kit (at /kit, the Mac's folder) is copied to the
# container's own disk (building in the Mac's folder is much slower), built there, and output/ copied back to /kit/output.
# The container and everything built in it is removed when it ends (docker run --rm).
set -u
finish() {
    if [ -d /work/kit/output ]; then
        echo; echo "Copying the result back to the Mac (output/) ..."
        mkdir -p /kit/output; cp -r /work/kit/output/. /kit/output/
    fi
}
trap finish EXIT
mkdir -p /work/kit
for item in builder sdk "Build RetroArch (Linux).sh"; do [ -e "/kit/$item" ] && cp -r "/kit/$item" /work/kit/; done
chmod +x "/work/kit/Build RetroArch (Linux).sh" /work/kit/builder/*.sh
"/work/kit/Build RetroArch (Linux).sh" --yes "$@"
