#!/bin/bash
# Build what apps stand on, each group on its own.
# extras.sh media    ffmpeg, with its encoders
# extras.sh sound    ALSA, PipeWire, WirePlumber and D-Bus
# extras.sh x11      Xwayland and the X libraries, for older Linux apps
# extras.sh python   Python with SSL and Tk, for SVL; needs x11 first
# extras.sh fonts    Letters that fit documents made with Arial, Times and Courier
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
group=$1
sys=$root/out/$group-sdk
log() { "$@" > "$root/out/step.log" 2>&1 || { tail -60 "$root/out/step.log"; echo "failed: $*" >&2; exit 1; }; }
get() { for s in "$@"; do build/fetch.sh "$s" & done; for _ in $(jobs -p); do wait -n; done; }

[ -e "out/$group" ] && { echo "out/$group is already there; move it away first" >&2; exit 1; }
[ "$group" = python ] && sys=$root/out/x11-sdk
out=$root/out/$group/usr
mkdir -p out/src "$sys" "$out"/{bin,lib,share/licenses}
export PKG_CONFIG_LIBDIR=$sys/usr/lib/pkgconfig:$sys/usr/share/pkgconfig PKG_CONFIG_SYSROOT_DIR=$sys
export CFLAGS="-O2 -fPIC -I$sys/usr/include" CXXFLAGS="-O2 -fPIC -I$sys/usr/include" LDFLAGS="-L$sys/usr/lib -Wl,-rpath-link,$sys/usr/lib" DESTDIR=$sys
export PATH=$sys/usr/bin:$PATH ACLOCAL_PATH=$sys/usr/share/aclocal

auto() { # auto <name> <configure options>
    echo "$1"; pushd "out/src/$1" > /dev/null
    log ./configure --prefix=/usr --libdir=/usr/lib "${@:2}"
    log make -j"$(nproc)"
    log make install
    popd > /dev/null
    # libtool files name final paths and lead the linker astray.
    find "$sys" -name '*.la' -delete
}
mes() { # mes <name> <meson options>
    echo "$1"
    local o use=()
    # Options come and go between versions; say which ones no longer exist.
    for o in "${@:2}"; do
        case $o in -Dauto_features=* | -Ddefault_library=*) use+=("$o"); continue ;; esac
        if { cat "out/src/$1"/meson{.options,_options.txt} 2> /dev/null || true; } | tr -d '\n' | grep -E "option\([[:space:]]*'$(sed 's/^-D//; s/=.*//' <<< "$o")'" > /dev/null; then use+=("$o"); else echo "  $1 has no option $o"; fi
    done
    log meson setup "out/src/$1/b" "out/src/$1" --prefix=/usr --libdir=lib --sysconfdir=/etc --localstatedir=/var --buildtype=release --wrap-mode=nodownload "${use[@]}"
    log ninja -C "out/src/$1/b" install
}
# X.org's projects are moving from one build tool to the other.
either() { if [ -x "out/src/$1/configure" ]; then auto "$1" --disable-static --disable-docs --disable-specs --disable-devel-docs --disable-freetype; else mes "$1" -Dauto_features=disabled; fi; fix; }
zlib() { echo zlib; pushd out/src/zlib > /dev/null; log ./configure --prefix=/usr --libdir=/usr/lib; log make -j"$(nproc)"; log make install; popd > /dev/null; }
license() { for n in "$@"; do for f in COPYING LICENSE LICENCE COPYING.txt LICENSE.txt license.terms COPYING.LGPLv2.1; do [ -f "out/src/$n/$f" ] && cp "out/src/$n/$f" "$out/share/licenses/$n.txt" && break; done; done; }
eudev() { auto eudev --disable-static --sbindir=/usr/bin --sysconfdir=/etc --with-rootprefix=/usr --with-rootlibdir=/usr/lib --with-rootlibexecdir=/usr/lib/udev --disable-manpages --disable-kmod --disable-blkid --disable-selinux --disable-mtd_probe --disable-tpm2 --disable-hwdb; }

case $group in
media)
    get zlib ffmpeg x264 libvpx opus lame dav1d
    # Built in, for PNG pictures and some films.
    CFLAGS="-O2 -fPIC" zlib; find "$sys/usr/lib" -name 'libz.so*' -delete
    auto x264 --enable-static --disable-cli --enable-pic
    auto libvpx --enable-static --disable-shared --enable-pic --disable-examples --disable-tools --disable-docs --disable-unit-tests --enable-vp9-highbitdepth
    auto opus --enable-static --disable-shared --disable-doc --disable-extra-programs
    auto lame --enable-static --disable-shared --disable-frontend --disable-decoder
    mes dav1d -Ddefault_library=static -Denable_tools=false -Denable_tests=false
    # The programs share these libraries, so the codecs are there only once. Nothing in them uses the network.
    auto ffmpeg --enable-shared --disable-static --disable-doc --disable-debug --disable-network --disable-ffplay --disable-autodetect --enable-gpl \
        --enable-libx264 --enable-libvpx --enable-libopus --enable-libmp3lame --enable-libdav1d --enable-zlib --pkg-config-flags=--static --extra-libs='-lpthread -lm'
    cp -a "$sys"/usr/bin/{ffmpeg,ffprobe} "$out/bin/"
    find "$sys/usr/lib" -maxdepth 1 \( -name 'libav*.so*' -o -name 'libsw*.so*' -o -name 'libpostproc.so*' \) -exec cp -a {} "$out/lib/" \;
    license zlib ffmpeg x264 libvpx opus lame dav1d
    ;;
sound)
    get zlib libffi pcre2 glib lua alsa-lib eudev expat dbus pipewire wireplumber
    zlib
    auto libffi --disable-static --disable-docs --disable-multi-os-directory
    auto pcre2 --disable-static --enable-jit
    auto expat --disable-static --without-docbook --without-examples --without-tests
    eudev
    mes glib -Dauto_features=disabled -Dtests=false -Dglib_debug=disabled
    # Others ask these files where glib's own tools are.
    sed -i "s|^bindir=.*|bindir=$sys/usr/bin|" "$sys"/usr/lib/pkgconfig/g*-2.0.pc
    # They need this glib, not the older one of the build machine.
    export LD_LIBRARY_PATH=$sys/usr/lib
    echo lua; log make -C out/src/lua -j"$(nproc)" linux MYCFLAGS=-fPIC
    log make -C out/src/lua install INSTALL_TOP="$sys/usr"
    printf 'prefix=/usr\nName: Lua\nDescription: Lua\nVersion: 5.4.8\nLibs: -L${prefix}/lib -llua -lm -ldl\nCflags: -I${prefix}/include\n' | tee "$sys/usr/lib/pkgconfig/lua-5.4.pc" > "$sys/usr/lib/pkgconfig/lua.pc"
    auto alsa-lib --disable-static --disable-python --without-debug --with-plugindir=/usr/lib/alsa-lib --with-configdir=/usr/share/alsa
    mes dbus -Dauto_features=disabled -Dmessage_bus=true -Dtools=true -Dmodular_tests=disabled -Dintrusive_tests=false -Dsession_socket_dir=/tmp
    mes pipewire -Dauto_features=disabled -Dsession-managers='[]' -Dspa-plugins=enabled -Dalsa=enabled -Dpipewire-alsa=enabled -Dudev=enabled -Ddbus=enabled \
        -Daudioconvert=enabled -Daudiomixer=enabled -Daudiotestsrc=enabled -Dcontrol=enabled -Dsupport=enabled -Drlimits-install=false -Dudevrulesdir=/usr/lib/udev/rules.d
    mes wireplumber -Dauto_features=disabled -Dintrospection=disabled -Ddoc=disabled -Dsystem-lua=true -Dsystem-lua-version=5.4 -Dsystemd=disabled -Delogind=disabled -Dtests=false
    cp -a "$sys"/usr/bin/{pipewire,pipewire-pulse,pw-dump,pw-cli,pw-link,pw-metadata,wireplumber,wpctl,dbus-daemon,dbus-send,dbus-monitor,dbus-run-session,gdbus} "$out/bin/"
    for l in lib{glib,gobject,gio,gmodule}-2.0 libffi libpcre2-8 libz libasound libdbus-1 libexpat libpipewire-0.3 libwireplumber-0.5; do cp -a "$sys"/usr/lib/$l.so* "$out/lib/"; done
    cp -a "$sys"/usr/lib/{pipewire-0.3,spa-0.2,wireplumber-0.5,alsa-lib} "$out/lib/"
    cp -a "$sys"/usr/share/{alsa,pipewire,wireplumber,alsa-card-profile,dbus-1} "$out/share/"
    mkdir -p "$out/lib/udev/rules.d" "$root/out/sound/etc"
    find "$sys/usr/lib/udev/rules.d" -name '*alsa*' -exec cp {} "$out/lib/udev/rules.d/" \;
    [ -d "$sys/etc/alsa" ] && cp -a "$sys/etc/alsa" "$root/out/sound/etc/"
    license zlib libffi pcre2 glib alsa-lib expat dbus pipewire wireplumber
    ;;
x11)
    get zlib expat libffi libdrm wayland wayland-protocols openssl xorgproto xcb-proto libxau libxdmcp libxcb xtrans libx11 libxext libfontenc libxfont2 libxkbfile libxshmfence libxcvt xkbcomp font-util pixman xwayland
    zlib
    echo openssl; pushd out/src/openssl > /dev/null
    log ./Configure linux-x86_64 --prefix=/usr --libdir=lib --openssldir=/etc/ssl shared no-tests no-docs no-legacy
    log make -j"$(nproc)"; log make install_sw DESTDIR="$sys"; popd > /dev/null
    auto expat --disable-static --without-docbook --without-examples --without-tests
    auto libffi --disable-static --disable-docs --disable-multi-os-directory
    mes libdrm -Dauto_features=disabled -Dman-pages=disabled -Dtests=false
    mes wayland -Dtests=false -Ddocumentation=false -Ddtd_validation=false
    # From here pkg-config files name where things are now, since some projects read paths out of them.
    fix() { find "$sys/usr" -name '*.pc' -exec sed -i "s|^prefix=/usr\$|prefix=$sys/usr|; s|=/usr/|=$sys/usr/|" {} \;; }
    export PKG_CONFIG_SYSROOT_DIR=
    mkdir -p "$sys/usr/share/pkgconfig"; fix
    mes wayland-protocols -Dtests=false; fix
    mes xorgproto; fix
    either xcb-proto
    PYTHONPATH=$(dirname "$(find "$sys" -type d -name xcbgen)"); export PYTHONPATH
    sed -i "s|^pythondir=.*|pythondir=$PYTHONPATH|" "$sys"/usr/share/pkgconfig/xcb-proto.pc
    for l in libxau libxdmcp libxcb xtrans libx11 libxext libfontenc libxkbfile libxshmfence; do either $l; done
    either font-util
    either libxfont2
    either xkbcomp
    mes libxcvt; fix
    mes pixman -Dauto_features=disabled -Dtests=disabled -Ddemos=disabled; fix
    # Without glamor X apps are drawn by the processor.
    mes xwayland -Dglamor=false -Dglx=false -Dsecure-rpc=false -Dsha1=libcrypto -Dxvfb=false -Dlibdecor=false -Dsystemd_notify=false -Dlibunwind=false -Ddtrace=false \
        -Ddocs=false -Ddevel-docs=false -Dxselinux=false -Dxwayland_ei=false -Dxdmcp=false -Dxdm-auth-1=false -Dxkb_dir=/usr/share/X11/xkb -Dxkb_output_dir=/tmp -Dxkb_bin_dir=/usr/bin
    cp -a "$sys"/usr/bin/{Xwayland,xkbcomp} "$out/bin/"
    for l in libX11 libX11-xcb libXext libXau libXdmcp libxcb libxcb-shm libxcb-render libxcb-randr libxcb-xfixes libxcb-shape libxcb-composite libxcb-res libxkbfile libXfont2 libfontenc libxshmfence libxcvt libpixman-1 libcrypto libssl libz; do cp -a "$sys"/usr/lib/$l.so* "$out/lib/"; done
    mkdir -p "$out/share/X11"; cp -a "$sys/usr/share/X11/locale" "$sys/usr/share/X11/XErrorDB" "$out/share/X11/"
    license xwayland pixman openssl libx11 libxcb
    ;;
python)
    get tcl tk python
    export PKG_CONFIG_SYSROOT_DIR=
    # An app of its own: it lives in /apps/python and carries what only it needs.
    app=/apps/python/current
    here=$sys$app
    for n in tcl tk; do
        echo $n; pushd "out/src/$n/unix" > /dev/null
        extra=(); [ $n = tk ] && extra=(--with-tcl="$root/out/src/tcl/unix" --x-includes="$sys/usr/include" --x-libraries="$sys/usr/lib" --disable-xft --disable-xss)
        log ./configure --prefix=$app --enable-64bit --enable-shared "${extra[@]}"
        log make -j"$(nproc)"; log make install; popd > /dev/null
    done
    echo python; pushd out/src/python > /dev/null
    export CPPFLAGS="-I$sys/usr/include -I$here/include" LDFLAGS="-L$sys/usr/lib -L$here/lib -Wl,-rpath,$app/lib -Wl,-rpath-link,$sys/usr/lib:$here/lib"
    export TCLTK_CFLAGS="-I$here/include" TCLTK_LIBS="-L$here/lib -ltk8.6 -ltcl8.6"
    log env LD_LIBRARY_PATH="$sys/usr/lib:$here/lib" ./configure --prefix=$app --disable-test-modules --with-openssl="$sys/usr" --with-ensurepip=install \
        $(for m in _curses _curses_panel _sqlite3 readline _zstd _gdbm _dbm _uuid _lzma _bz2; do echo "py_cv_module_$m=n/a"; done)
    log env LD_LIBRARY_PATH="$sys/usr/lib:$here/lib" make -j"$(nproc)"
    log env LD_LIBRARY_PATH="$sys/usr/lib:$here/lib" make install; popd > /dev/null
    # Links cannot be packed, so take what they stand for; and leave out what only builders need.
    out=$root/out/python/files; mkdir -p "$out"
    tar -C "$here" -chf - --exclude='*.a' --exclude=__pycache__ --exclude='share/man' --exclude='./man' --exclude='lib/tk8.6/demos' --exclude='lib/tcl8.6/tzdata' --exclude='lib/pkgconfig' \
        --exclude='idlelib' --exclude='turtledemo' --exclude='lib/python3.*/config-*' --exclude='include/tcl*' --exclude='include/tk*' . | tar -C "$out" -xf -
    chmod -R u+w "$out"
    for m in _tkinter _ssl _hashlib _ctypes zlib; do ls "$out"/lib/python3.*/lib-dynload/$m.* > /dev/null || { echo "missing module: $m"; exit 1; }; done
    ;;
fonts)
    get liberation notoemoji
    mkdir -p "$out/share/fonts"
    cp out/src/liberation/Liberation{Sans,Serif}-{Regular,Bold,Italic,BoldItalic}.ttf out/src/liberation/LiberationMono-{Regular,Bold}.ttf "$out/share/fonts/"
    cp out/src/liberation/LICENSE "$out/share/licenses/Liberation.txt"
    cp out/src/notoemoji/*.ttf "$out/share/fonts/NotoEmoji.ttf"
    printf 'Noto Emoji. Copyright 2013 Google LLC. SIL Open Font License 1.1, https://openfontlicense.org\n' > "$out/share/licenses/NotoEmoji.txt"
    ;;
*) echo "use: extras.sh media | sound | x11 | python | fonts" >&2; exit 2 ;;
esac

find "$out" -type f -exec sh -c 'file -b "$1" | grep -q ELF && strip --strip-unneeded "$1"' _ {} \;
bad=0
for need in $(find "$out" -type f -exec sh -c 'file -b "$1" | grep -q ELF && readelf -d "$1"' _ {} \; | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' | sort -u); do
    case $need in libc.so.6 | libm.so.6 | libdl.so.2 | libpthread.so.0 | librt.so.1 | libresolv.so.2 | libutil.so.1 | ld-linux-x86-64.so.2 | libgcc_s.so.1 | libstdc++.so.6) continue ;; esac
    # These come with the desktop, or with the group before.
    case $need in libudev.so.1 | libwayland-*.so.* | libdrm.so.2 | libffi.so.8 | libz.so.1 | libexpat.so.1) continue ;; esac
    [ "$group" = python ] && [ -e "$sys/usr/lib/$need" ] && continue
    find "$out" -name "$need" | grep -q . || { echo "missing: $need"; bad=1; }
done
du -sh "$out"/* | sort -h
[ $bad = 0 ]
