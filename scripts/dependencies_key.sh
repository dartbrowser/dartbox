#!/bin/sh
#
# Print the key of the dependency sources (QEMU and the libraries DartBox links).
#
# Prebuilt dependencies are published as the GitHub release "deps-<key>", so a build
# finds the ones that match its own copy of build_dependencies.sh, fixup.sh and the
# patches. The key depends only on the content of those files, not on git, so it is
# the same in a clone, in a downloaded source archive and in CI.
#
# Part of DartBox, licensed under the Apache License, Version 2.0.

set -e

cd "$(dirname "$0")/.."
find scripts/build_dependencies.sh scripts/fixup.sh patches -type f -print | LC_ALL=C sort | while read -r file; do
    printf '%s  %s\n' "$(shasum -a 256 "$file" | cut -d ' ' -f 1)" "$file"
done | shasum -a 256 | cut -c 1-12
