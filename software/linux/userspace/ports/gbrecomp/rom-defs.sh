#!/bin/sh
# SPDX-License-Identifier: MIT
# Print the compiler definitions that bind a build to its ROM file:
#   rom-defs.sh ROM INSTALLED_PATH
set -eu
ROM=$1; INSTALLED=$2
SIZE=$(wc -c < "$ROM")
SUM=$(od -An -tx1 -j 334 -N 2 "$ROM" | tr -d ' \n')
printf '%s\n' "-DGB_ROM_FILE=\"$INSTALLED\" -DGB_ROM_SIZE=${SIZE}u -DGB_ROM_CHECKSUM=0x$SUM"
