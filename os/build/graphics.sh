#!/bin/bash
# Build what the desktop stands on: Mesa, device and input libraries, keyboard layouts and fonts.
# graphics.sh llvm    the compiler library Mesa draws with when there is no graphics card
# graphics.sh rest    everything else, into out/graphics
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
llvm=$root/out/llvm
sys=$root/out/graphics-sdk
log() { "$@" > "$root/out/step.log" 2>&1 || { tail -60 "$root/out/step.log"; echo "failed: $*" >&2; exit 1; }; }

if [ "$1" = llvm ]; then
    build/fetch.sh llvm
    log cmake -G Ninja -S out/src/llvm/llvm -B out/llvm-build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$llvm" \
        -DLLVM_TARGETS_TO_BUILD=X86 -DLLVM_ENABLE_RTTI=ON -DLLVM_BUILD_TOOLS=OFF -DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF \
        -DLLVM_INCLUDE_EXAMPLES=OFF -DLLVM_INCLUDE_DOCS=OFF -DLLVM_ENABLE_TERMINFO=OFF -DLLVM_ENABLE_LIBXML2=OFF -DLLVM_ENABLE_ZLIB=OFF \
        -DLLVM_ENABLE_ZSTD=OFF -DLLVM_ENABLE_LIBEDIT=OFF -DLLVM_ENABLE_BINDINGS=OFF
    log ninja -C out/llvm-build install llvm-config
    install -D out/llvm-build/bin/llvm-config "$llvm/bin/llvm-config"
    exit 0
fi

rm -rf "$sys" out/graphics
mkdir -p "$sys" out/src
export PKG_CONFIG_LIBDIR=$sys/usr/lib/pkgconfig:$sys/usr/share/pkgconfig PKG_CONFIG_SYSROOT_DIR=$sys
export CFLAGS="-O2 -I$sys/usr/include" CXXFLAGS="-O2 -I$sys/usr/include" LDFLAGS="-L$sys/usr/lib -Wl,-rpath-link,$sys/usr/lib" DESTDIR=$sys
export PATH=$sys/usr/bin:$llvm/bin:$PATH LD_LIBRARY_PATH=$sys/usr/lib

cd out/src
for s in zlib zstd expat libffi libdrm wayland wayland-protocols mesa eudev mtdev libevdev libinput seatd libxkbcommon xkeyboard-config inter jetbrains-mono; do ../../build/fetch.sh $s & done
for _ in $(jobs -p); do wait -n; done

auto() { # auto <name> <configure options>
    echo "$1"; pushd "$1" > /dev/null
    log ./configure --prefix=/usr --libdir=/usr/lib --disable-static "${@:2}"
    log make -j"$(nproc)"
    log make install
    popd > /dev/null
}
mes() { # mes <name> <meson options>
    echo "$1"
    log meson setup "$1/b" "$1" --prefix=/usr --libdir=lib --sysconfdir=/etc --localstatedir=/var --buildtype=release --wrap-mode=nodownload "${@:2}"
    log ninja -C "$1/b" install
}

pushd zlib > /dev/null; log ./configure --prefix=/usr --libdir=/usr/lib; log make -j"$(nproc)"; log make install; popd > /dev/null
log make -C zstd/lib -j"$(nproc)" install PREFIX=/usr LIBDIR=/usr/lib
auto expat --without-docbook --without-examples --without-tests
auto libffi --disable-docs --disable-multi-os-directory
mes libdrm -Dintel=disabled -Dradeon=disabled -Damdgpu=disabled -Dnouveau=disabled -Dvmwgfx=enabled -Dcairo-tests=disabled -Dman-pages=disabled -Dvalgrind=disabled -Dtests=false
mes wayland -Dtests=false -Ddocumentation=false -Ddtd_validation=false
# Its pkg-config file names the scanner by its final path; the build needs the one just made.
sed -i "s|^wayland_scanner=.*|wayland_scanner=$sys/usr/bin/wayland-scanner|" "$sys/usr/lib/pkgconfig/wayland-scanner.pc"
mes wayland-protocols -Dtests=false
auto eudev --sbindir=/usr/bin --sysconfdir=/etc --with-rootprefix=/usr --with-rootlibdir=/usr/lib --with-rootlibexecdir=/usr/lib/udev --disable-manpages --disable-kmod --disable-blkid --disable-selinux --disable-mtd_probe --disable-tpm2
auto mtdev
mes libevdev -Dtests=disabled -Ddocumentation=disabled
mes libinput -Dlibwacom=false -Ddebug-gui=false -Dtests=false -Dlua-plugins=disabled
mes seatd -Dlibseat-logind=disabled -Dman-pages=disabled -Dwerror=false
mes xkeyboard-config -Dnls=false
mes libxkbcommon -Denable-tools=false -Denable-x11=false -Denable-wayland=false -Denable-xkbregistry=false -Denable-bash-completion=false \
    -Dxkb-config-root=/usr/share/X11/xkb -Dx-locale-root=/usr/share/X11/locale
mes mesa -Dplatforms=wayland -Dgallium-drivers=llvmpipe,svga,virgl -Dvulkan-drivers= -Dglx=disabled -Dgbm=enabled -Degl=enabled -Dgles1=disabled \
    -Dgles2=enabled -Dopengl=true -Dglvnd=disabled -Dllvm=enabled -Dshared-llvm=disabled -Dvalgrind=disabled -Dlibunwind=disabled -Dlmsensors=disabled \
    -Dgallium-va=disabled -Dvideo-codecs= -Dzstd=enabled -Db_ndebug=true
cd "$root"

# What ships: programs, libraries and data, without the parts only needed for building.
out=out/graphics/usr
mkdir -p "$out"/{bin,lib,share/{X11,fonts,licenses,libinput}}
cp -a "$sys"/usr/lib/*.so* "$sys"/usr/lib/{udev,gbm} "$out/lib/"
[ -d "$sys/usr/lib/dri" ] && cp -a "$sys/usr/lib/dri" "$out/lib/"
rm -f "$out"/lib/libwayland-cursor* "$out"/lib/libudev.la
cp "$sys"/usr/bin/{udevd,udevadm,seatd} "$out/bin/" 2> /dev/null || cp "$(find "$sys" -name udevd -type f)" "$(find "$sys" -name udevadm -type f)" "$sys/usr/bin/seatd" "$out/bin/"
# X11/xkb is a link with the final path in it, so take the folder it stands for.
cp -aL "$sys"/usr/share/xkeyboard-config-2 "$out/share/X11/xkb"
cp -a "$sys"/usr/share/libinput/. "$out/share/libinput/"
[ -d "$sys/usr/share/drirc.d" ] && cp -a "$sys/usr/share/drirc.d" "$out/share/"
cp out/src/inter/extras/ttf/Inter-{Light,Regular,Medium,SemiBold,Bold}.ttf out/src/jetbrains-mono/fonts/ttf/JetBrainsMono-{Regular,Bold}.ttf "$out/share/fonts/"
cp out/src/inter/LICENSE.txt "$out/share/licenses/Inter.txt"
cp out/src/jetbrains-mono/OFL.txt "$out/share/licenses/JetBrains-Mono.txt"
# The C++ runtime comes from the build machine's GCC, like libgcc_s.
cp -L "$(g++ -print-file-name=libstdc++.so.6)" "$out/lib/libstdc++.so.6"
if [ -d "$sys/etc/udev/hwdb.d" ] || [ -d "$out/lib/udev/hwdb.d" ]; then
    "$out/bin/udevadm" hwdb --update --usr --root="$root/out/graphics" 2> /dev/null || "$out/bin/udevadm" hwdb --update --root="$root/out/graphics" || true
    rm -rf "$out/lib/udev/hwdb.d"
fi
find "$out" -type f \( -name '*.so*' -o -path '*/bin/*' -o -path '*/lib/udev/*' \) -exec sh -c 'file -b "$1" | grep -q ELF && strip --strip-unneeded "$1"' _ {} \;
# Nothing may lean on a library the image will not have.
bad=0
for need in $(find "$out" -type f -exec sh -c 'file -b "$1" | grep -q ELF && readelf -d "$1"' _ {} \; | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' | sort -u); do
    case $need in libc.so.6 | libm.so.6 | libdl.so.2 | libpthread.so.0 | librt.so.1 | libresolv.so.2 | ld-linux-x86-64.so.2 | libgcc_s.so.1) continue ;; esac
    [ -e "$out/lib/$need" ] || { echo "missing: $need"; bad=1; }
done
du -sh "$out"/* | sort -h
[ $bad = 0 ]
