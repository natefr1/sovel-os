#!/bin/bash
# fetch.sh <name>: download a pinned source, check its hash, unpack to out/src/<name>.
set -euo pipefail
cd "$(dirname "$0")/.."
read -r _ hash url < <(grep "^$1 " build/sources.txt)
[ -f "out/src/$1/.unpacked" ] && exit 0
mkdir -p out/dl "out/src/$1"
file=out/dl/$(basename "$url")
[ -f "$file" ] || curl -fsSL --retry 4 -o "$file" "$url"
echo "$hash  $file" | sha256sum -c --quiet
skip=()
# Only x86 is built; the rest of the kernel tree is a few hundred megabytes nobody reads.
[ "$1" = linux ] && skip=(--exclude='linux-*/Documentation/*/*' --exclude='linux-*/tools/testing/selftests/*/*')
tar -xf "$file" -C "out/src/$1" --strip-components=1 "${skip[@]}"
touch "out/src/$1/.unpacked"
