#!/usr/bin/env bash
# =============================================================================
# build-deps.sh — Dépendances statiques de QEMU et swtpm dans $PREFIX
# zlib, OpenSSL, libffi, libiconv, pcre2, glib, pixman, libslirp (guide p.10)
# =============================================================================
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/00-env.sh"
check_host_tools
log "Dépendances → $PREFIX (jobs=$JOBS)"

# --- 1. Cross-file Meson + wrapper pkg-config (guide p.10) --------------------
log "Génération $BUILD/android-arm64.cross"
cat > "$BUILD/pkg-config-target" <<EOF
#!/bin/sh
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"
exec pkg-config "\$@"
EOF
chmod +x "$BUILD/pkg-config-target"

cat > "$BUILD/android-arm64.cross" <<EOF
[binaries]
c = '$CC'
cpp = '$CXX'
ar = '$AR'
strip = '$STRIP'
pkg-config = '$BUILD/pkg-config-target'

[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'aarch64'
endian = 'little'

[built-in options]
c_args = ['-I$PREFIX/include', '-O2', '-fPIC', '-D_FILE_OFFSET_BITS=64']
c_link_args = ['-L$PREFIX/lib', '-Wl,-z,max-page-size=16384']
cpp_args = ['-I$PREFIX/include', '-O2', '-fPIC']
cpp_link_args = ['-L$PREFIX/lib', '-Wl,-z,max-page-size=16384']
EOF
ok "cross-file écrit"

# --- 2. zlib (statique) ------------------------------------------------------
ZLIB_DIR="$(fetch_tar "https://github.com/madler/zlib/archive/refs/tags/${ZLIB_TAG}.tar.gz")"
log "zlib ($ZLIB_TAG)"
if [ ! -f "$PREFIX/lib/libz.a" ]; then
    ( cd "$ZLIB_DIR" \
      && CC="$CC" AR="$AR" RANLIB="$RANLIB" CFLAGS="$CFLAGS" LDFLAGS="$LDFLAGS" \
         ./configure --static --prefix="$PREFIX" \
      && make -j"$JOBS" && make install )
    ok "zlib installée"
else ok "zlib déjà installée"; fi

# --- 3. OpenSSL (statique, requis par libtpms et FreeRDP) --------------------
OPENSSL_DIR="$(fetch_tar "https://github.com/openssl/openssl/archive/refs/tags/${OPENSSL_TAG}.tar.gz")"
log "OpenSSL ($OPENSSL_TAG)"
if [ ! -f "$PREFIX/lib/libssl.a" ]; then
    ( cd "$OPENSSL_DIR" \
      && ./Configure android-arm64 --prefix="$PREFIX" --libdir=lib \
           --openssldir="$PREFIX/ssl" -D__ANDROID_API__=$API \
           no-shared no-tests \
      && make -j"$JOBS" && make install_sw )
    ok "OpenSSL installé"
else ok "OpenSSL déjà installé"; fi

# --- 4. libffi (statique) ----------------------------------------------------
LIBFFI_DIR="$(fetch_tar "https://github.com/libffi/libffi/releases/download/v${LIBFFI_VERSION}/libffi-${LIBFFI_VERSION}.tar.gz")"
log "libffi ($LIBFFI_VERSION)"
if [ ! -f "$PREFIX/lib/libffi.a" ]; then
    ( cd "$LIBFFI_DIR" \
      && ./configure --host="$TARGET" --prefix="$PREFIX" \
           --disable-shared --enable-static \
           CFLAGS="$CFLAGS" LDFLAGS="$LDFLAGS" \
      && make -j"$JOBS" && make install )
    ok "libffi installée"
else ok "libffi déjà installée"; fi

# --- 5. libiconv (statique, glib sur Android ≤ API 27) -----------------------
# Plusieurs miroirs GNU en cascade (ftp.gnu.org peut être lent/bloqué).
LIBICONV_DIR=""
for _u in \
    "https://mirrors.kernel.org/gnu/libiconv/libiconv-${LIBICONV_VERSION}.tar.gz" \
    "https://ftpmirror.gnu.org/libiconv/libiconv-${LIBICONV_VERSION}.tar.gz" \
    "https://ftp.gnu.org/pub/gnu/libiconv/libiconv-${LIBICONV_VERSION}.tar.gz" ; do
    if LIBICONV_DIR="$(fetch_tar "$_u")"; then break; fi
    warn "miroir injoignable : $_u → suivant"
done
[ -n "$LIBICONV_DIR" ] || die "libiconv : aucun miroir GNU joignable"
log "libiconv ($LIBICONV_VERSION)"
if [ ! -f "$PREFIX/lib/libiconv.a" ]; then
    ( cd "$LIBICONV_DIR" \
      && ./configure --host="$TARGET" --prefix="$PREFIX" \
           --disable-shared --enable-static \
           CFLAGS="$CFLAGS" LDFLAGS="$LDFLAGS" \
      && make -j"$JOBS" && make install )
    ok "libiconv installée"
else ok "libiconv déjà installée"; fi

# --- 6. pcre2 (statique, requise par glib) -----------------------------------
PCRE2_DIR="$SRC/pcre2"
clone_ref "https://github.com/PCRE2Project/pcre2.git" "$PCRE2_DIR" "$PCRE2_TAG"
log "pcre2 ($PCRE2_TAG)"
if [ ! -f "$PREFIX/lib/libpcre2-8.a" ]; then
    ( cd "$PCRE2_DIR" \
      && cmake -S . -B "$BUILD/pcre2" \
           -DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK_HOME/build/cmake/android.toolchain.cmake" \
           -DANDROID_ABI=$ABI -DANDROID_PLATFORM=android-$API \
           -DCMAKE_INSTALL_PREFIX="$PREFIX" -DBUILD_SHARED_LIBS=OFF \
           -DPCRE2_SUPPORT_UNICODE=ON -DPCRE2_SUPPORT_JIT=ON \
           -DPCRE2_BUILD_PCRE2_16=OFF -DPCRE2_BUILD_PCRE2_32=OFF \
           -DPCRE2_BUILD_PCRE2GREP=OFF \
      && cmake --build "$BUILD/pcre2" -j"$JOBS" \
      && cmake --install "$BUILD/pcre2" )
    ok "pcre2 installée"
else ok "pcre2 déjà installée"; fi

# --- 7. glib (statique, via Meson + cross-file) ------------------------------
GLIB_DIR="$SRC/glib"
clone_ref "https://github.com/GNOME/glib.git" "$GLIB_DIR" "$GLIB_TAG"
log "glib ($GLIB_TAG)"
if [ ! -f "$PREFIX/lib/pkgconfig/glib-2.0.pc" ]; then
    meson setup "$BUILD/glib" "$GLIB_DIR" \
        --cross-file="$BUILD/android-arm64.cross" \
        --prefix="$PREFIX" -Ddefault_library=static \
        -Dselinux=disabled -Dlibmount=disabled -Dxattr=false \
        -Dtests=false -Dgtk_doc=false
    ninja -C "$BUILD/glib" install
    ok "glib installée"
else ok "glib déjà installée"; fi

# --- 8. pixman (statique) ----------------------------------------------------
PIXMAN_DIR="$SRC/pixman"
clone_ref "https://gitlab.freedesktop.org/pixman/pixman.git" "$PIXMAN_DIR" "$PIXMAN_TAG"
log "pixman ($PIXMAN_TAG)"
if [ ! -f "$PREFIX/lib/libpixman-1.a" ]; then
    meson setup "$BUILD/pixman" "$PIXMAN_DIR" \
        --cross-file="$BUILD/android-arm64.cross" \
        --prefix="$PREFIX" -Ddefault_library=static \
        -Dtests=disabled -Ddemos=disabled -Dlibpng=disabled
    ninja -C "$BUILD/pixman" install
    ok "pixman installée"
else ok "pixman déjà installée"; fi

# --- 9. libslirp (statique, réseau user-mode de QEMU) ------------------------
SLIRP_DIR="$SRC/libslirp"
clone_ref "https://gitlab.freedesktop.org/slirp/libslirp.git" "$SLIRP_DIR" "$LIBSLIRP_TAG"
log "libslirp ($LIBSLIRP_TAG)"
if [ ! -f "$PREFIX/lib/libslirp.a" ]; then
    meson setup "$BUILD/libslirp" "$SLIRP_DIR" \
        --cross-file="$BUILD/android-arm64.cross" \
        --prefix="$PREFIX" -Ddefault_library=static
    ninja -C "$BUILD/libslirp" install
    ok "libslirp installée"
else ok "libslirp déjà installée"; fi

# --- 10. json-glib (statique, requise par swtpm 0.10) ------------------------
if [ ! -f "$PREFIX/lib/pkgconfig/json-glib-1.0.pc" ]; then
    JSONGLIB_DIR="$(fetch_tar "https://github.com/GNOME/json-glib/archive/refs/tags/${JSONGLIB_TAG}.tar.gz")"
    log "json-glib ($JSONGLIB_TAG)"
    meson setup "$BUILD/json-glib" "$JSONGLIB_DIR" \
        --cross-file="$BUILD/android-arm64.cross" \
        --prefix="$PREFIX" -Ddefault_library=static \
        -Dtests=false -Dconformance=false -Dinstalled_tests=false \
        -Dintrospection=disabled -Ddocumentation=disabled -Dnls=disabled
    ninja -C "$BUILD/json-glib" install
    ok "json-glib installée"
else ok "json-glib déjà installée"; fi

# --- 11. GMP (statique, exigée par swtpm) -------------------------------------
if [ ! -f "$PREFIX/lib/libgmp.a" ]; then
    # Miroirs GNU en cascade : gmplib.org est parfois injoignable depuis les runners.
    GMP_DIR=""
    for _u in \
        "https://mirrors.kernel.org/gnu/gmp/gmp-${GMP_VERSION}.tar.xz" \
        "https://ftpmirror.gnu.org/gmp/gmp-${GMP_VERSION}.tar.xz" \
        "https://ftp.gnu.org/gnu/gmp/gmp-${GMP_VERSION}.tar.xz" \
        "https://gmplib.org/download/gmp/gmp-${GMP_VERSION}.tar.xz" ; do
        if GMP_DIR="$(fetch_tar "$_u")"; then break; fi
        warn "miroir injoignable : $_u → suivant"
    done
    [ -n "$GMP_DIR" ] || die "GMP : aucun miroir accessible"
    log "GMP ($GMP_VERSION)"
    ( cd "$GMP_DIR" \
      && ./configure --host="$TARGET" --prefix="$PREFIX" \
           --disable-shared --enable-static --enable-cxx=no \
           CFLAGS="$CFLAGS" LDFLAGS="$LDFLAGS" \
      && make -j"$JOBS" && make install )
    ok "GMP installée"
else ok "GMP déjà installée"; fi

# --- 12. libtasn1 (statique — exigée SANS condition par swtpm 0.10 : son
#         configure.ac:175 fait pkg-config --libs libtasn1 quels que soient
#         les --with/--without ; le runner Ubuntu n'a pas libtasn1-devel) -----
if [ ! -f "$PREFIX/lib/pkgconfig/libtasn1.pc" ]; then
    log "libtasn1 ($LIBTASN1_VERSION)"
    TASN1_DIR=""
    for _u in \
        "https://ftp.gnu.org/gnu/libtasn1/libtasn1-${LIBTASN1_VERSION}.tar.gz" \
        "https://mirror.csclub.uwaterloo.ca/gnu/libtasn1/libtasn1-${LIBTASN1_VERSION}.tar.gz" \
        "https://ftpmirror.gnu.org/libtasn1/libtasn1-${LIBTASN1_VERSION}.tar.gz"; do
        if TASN1_DIR="$(fetch_tar "$_u")"; then break; fi
    done
    [ -n "$TASN1_DIR" ] || die "libtasn1 : aucun miroir accessible"
    ( cd "$TASN1_DIR"
      [ -f ./configure ] || autoreconf -fi
      ./configure --host="$TARGET" --prefix="$PREFIX" \
          --disable-shared --enable-static --disable-doc \
          CFLAGS="$CFLAGS" CPPFLAGS="-I$PREFIX/include" \
          LDFLAGS="-L$PREFIX/lib $LDFLAGS" ) || die "configure libtasn1"
    make -C "$TASN1_DIR" -j"$JOBS" install || die "build/install libtasn1"
    ok "libtasn1 installée"
else ok "libtasn1 déjà installée"; fi

log "Terminé. Contenu de $PREFIX/lib :"
ls -1 "$PREFIX/lib"/*.a 2>/dev/null || true
