#!/bin/bash
# fetch.sh <name>: download a pinned source, check its hash, unpack to out/src/<name>.
set -euo pipefail
cd "$(dirname "$0")/.."
read -r _ hash url < <(grep "^$1 " build/sources.txt)
[ -f "out/src/$1/.unpacked" ] && exit 0
mkdir -p out/dl "out/src/$1"
file=out/dl/$1-$(basename "$url")
[ -f "$file" ] || curl -fsSL --retry 4 -o "$file" "$url"
echo "$hash  $file" | sha256sum -c --quiet
only=()
# Only x86 is built; the rest of the kernel tree is a few hundred megabytes nobody reads.
[ "$1" = linux ] && only=(--exclude='linux-*/Documentation/*/*' --exclude='linux-*/tools/testing/selftests/*/*')
[ "$1" = llvm ] && only=(--wildcards 'llvm-project-*/llvm/*' 'llvm-project-*/cmake/*' 'llvm-project-*/third-party/*' --exclude='llvm-project-*/llvm/test/*')
case $file in
*.ttf) cp "$file" "out/src/$1/" ;;
*.zip) python3 -m zipfile -e "$file" "out/src/$1" ;;
*) tar -xf "$file" -C "out/src/$1" --strip-components=1 "${only[@]}" ;;
esac
touch "out/src/$1/.unpacked"
