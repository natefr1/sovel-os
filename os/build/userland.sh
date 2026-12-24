#!/bin/bash
# Build glibc and BusyBox from source into out/base.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
base=$root/out/base
rm -rf "$base"
mkdir -p "$base"/usr/{bin,lib} "$base/lib64"

build/fetch.sh linux
make -s -C out/src/linux headers_install INSTALL_HDR_PATH="$root/out/headers"

build/fetch.sh glibc
mkdir -p out/glibc-build
cd out/glibc-build
echo 'rootsbindir=/usr/bin' > configparms
../src/glibc/configure --quiet --prefix=/usr --libdir=/usr/lib --with-headers="$root/out/headers/include" \
    --enable-kernel=6.1 --enable-stack-protector=strong --enable-bind-now --disable-werror --disable-nscd --without-selinux \
    libc_cv_slibdir=/usr/lib > configure.log
make -s -j"$(nproc)" > make.log 2>&1 || { tail -40 make.log; exit 1; }
make -s install DESTDIR="$root/out/glibc" > install.log 2>&1 || { tail -40 install.log; exit 1; }
cd "$root"
for lib in ld-linux-x86-64.so.2 libc.so.6 libm.so.6 libresolv.so.2 libnss_dns.so.2 libnss_files.so.2 libpthread.so.0 libdl.so.2 librt.so.1; do
    cp "out/glibc/usr/lib/$lib" "$base/usr/lib/"
done
# Rust programs and glibc's thread cancellation need the compiler's runtime.
# It comes from the build machine's GCC until Sovel builds its own compiler.
cp -L "$(gcc -print-file-name=libgcc_s.so.1)" "$base/usr/lib/"
ln -sf ../usr/lib/ld-linux-x86-64.so.2 "$base/lib64/ld-linux-x86-64.so.2"
mkdir -p "$base/usr/lib/locale"
out/glibc-build/elf/ld.so --library-path out/glibc-build out/glibc-build/locale/localedef -i C -f UTF-8 --no-archive "$base/usr/lib/locale/C.utf8" 2> /dev/null || true
strip --strip-unneeded "$base"/usr/lib/*.so*

build/fetch.sh busybox
cd out/src/busybox
make -s defconfig > /dev/null
set_opt() { sed -i -E "s|^(# )?$1[ =].*||" .config; echo "$1=$2" >> .config; }
set_opt CONFIG_STATIC y
set_opt CONFIG_TC n
set_opt CONFIG_FEATURE_DEFAULT_PASSWD_ALGO '"sha512"'
set_opt CONFIG_FEATURE_SUID y
set_opt CONFIG_USE_BB_CRYPT_SHA y
set_opt CONFIG_FEATURE_SHADOWPASSWDS y
# These would fight Sovel's own init and commands.
for x in INIT LINUXRC HALT POWEROFF REBOOT; do set_opt "CONFIG_$x" n; done
yes '' | make -s oldconfig > /dev/null 2>&1 || true
make -s -j"$(nproc)" busybox > make.log 2>&1 || { tail -40 make.log; exit 1; }
cp busybox "$base/usr/bin/busybox"
"$base/usr/bin/busybox" --list > "$root/out/applets"
