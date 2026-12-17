# The Linux the Mac builder works in: Ubuntu 24.04 for PC (amd64) processors, because the kit's compiler is an x86-64 program.
FROM --platform=linux/amd64 ubuntu:24.04
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      build-essential git cmake zip unzip python3 perl ca-certificates \
 && rm -rf /var/lib/apt/lists/*
