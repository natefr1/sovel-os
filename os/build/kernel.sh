#!/bin/bash
# Build Sovel Core: upstream Linux, x86_64 defaults plus kernel/sovel.config.
set -euo pipefail
cd "$(dirname "$0")/.."
build/fetch.sh linux
export KBUILD_BUILD_USER=sovel KBUILD_BUILD_HOST=sovel KBUILD_BUILD_TIMESTAMP='2026-12-23'
cd out/src/linux
for p in ../../../kernel/patches/*.patch; do [ -e "$p" ] && patch -p1 < "$p"; done
make -s x86_64_defconfig
scripts/kconfig/merge_config.sh -m .config ../../../kernel/sovel.config > /dev/null
make -s olddefconfig
# Kconfig silently drops options whose needs are not met. Do not let that pass.
missing=0
while read -r want; do
    case $want in
        CONFIG_*=n) grep -q "^${want%=n}=" .config && { echo "still on: ${want%=n}"; missing=1; } ;;
        CONFIG_*) grep -qxF "$want" .config || { echo "not set: $want"; missing=1; } ;;
    esac
done < ../../../kernel/sovel.config
[ $missing = 0 ]
make -s -j"$(nproc)" bzImage
mkdir -p ../../kernel
cp arch/x86/boot/bzImage ../../kernel/vmlinuz
cp .config ../../kernel/config
make -s kernelrelease | tee ../../kernel/release
