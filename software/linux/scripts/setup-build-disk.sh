#!/bin/sh
# Bind-mount a build disk at DST. Buildroot rejects output paths that contain
# spaces, and it follows symlinks back to that path, so a bind mount is used.
# Usage: SRC=/path/to/disk DST=/mnt/zcorebuild ./scripts/setup-build-disk.sh
set -e
: "${SRC:?set SRC to the build disk}"
: "${DST:?set DST to the mount point}"

if [ ! -d "$SRC" ]; then
	echo "missing: $SRC" >&2
	exit 1
fi

sudo mkdir -p "$DST"
if ! findmnt "$DST" >/dev/null 2>&1; then
	sudo mount --bind "$SRC" "$DST"
fi

mkdir -p "$DST/build" "$DST/buildroot" "$DST/buildroot-poke" \
	"$DST/poke-images" "$DST/logs"

echo "mounted: $SRC -> $DST"
echo "Build with: BUILD_OUT=$DST make userspace"
