#!/usr/bin/env bash
# =============================================================================
# build-swtpm.sh — libtpms + swtpm → $OUT/libswtpm.so
# Émulateur TPM 2.0 requis pour Windows 11, appelé via socket UNIX par QEMU
# (chardev=socket, swtpm-sock — guide p.10 et p.12).
# NB : exécuter build-deps.sh avant (OpenSSL + glib + libtasn1 dans $PREFIX).
# =============================================================================
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/00-env.sh"
check_host_tools

[ -f "$PREFIX/lib/libssl.a" ] || die "OpenSSL absent de \$PREFIX → lancez d'abord ./build-deps.sh"
[ -f "$PREFIX/lib/pkgconfig/glib-2.0.pc" ] || die "glib absente de \$PREFIX → lancez d'abord ./build-deps.sh"
# swtpm 0.10 interroge pkg-config en dur pour libtasn1 (configure.ac:175) :
[ -f "$PREFIX/lib/pkgconfig/libtasn1.pc" ] || die "libtasn1 absente de \$PREFIX → relancez ./build-deps.sh (section 12)"
# PKG_CONFIG_PATH est déjà exporté par 00-env.sh → configure voit nos .pc ARM64.

# bionic n'a pas index() (fonction BSD retirée) : libtpms/swtpm l'utilisent
# encore → remplacée par strchr(), strictement équivalente. Idempotent.
patch_strchr() {
    grep -rlE '\bindex\(' "$1" --include='*.c' --include='*.h' 2>/dev/null | while read -r f; do
        sed -i 's/\bindex(/strchr(/g' "$f"
    done
}

# --- 1. libtpms --------------------------------------------------------------
TPMS_DIR="$SRC/libtpms"
clone_ref "https://github.com/stefanberger/libtpms.git" "$TPMS_DIR" "$LIBTPMS_TAG"
patch_strchr "$TPMS_DIR"
log "libtpms ($LIBTPMS_TAG)"
if [ ! -f "$PREFIX/lib/libtpms.a" ]; then
    ( cd "$TPMS_DIR" \
      && ./autogen.sh --host="$TARGET" --prefix="$PREFIX" \
           --with-tpm2 --disable-shared --enable-static --without-seccomp \
           CFLAGS="$CFLAGS" CPPFLAGS="-I$PREFIX/include" \
           LDFLAGS="-L$PREFIX/lib $LDFLAGS" \
      && make -j"$JOBS" && make install )
    ok "libtpms installée dans \$PREFIX"
else ok "libtpms déjà installée"; fi

# --- 2. swtpm (binaire client renommé libswtpm.so) ---------------------------
SWTPM_DIR="$SRC/swtpm"
clone_ref "https://github.com/stefanberger/swtpm.git" "$SWTPM_DIR" "$SWTPM_TAG"
patch_strchr "$SWTPM_DIR"
log "swtpm ($SWTPM_TAG)"
( cd "$SWTPM_DIR" \
  && ./autogen.sh --host="$TARGET" --prefix="$PREFIX" \
       --with-tpm2 --without-curses --without-gnutls --without-seccomp --disable-tests --disable-shared --enable-static \
       CFLAGS="$CFLAGS" CPPFLAGS="-I$PREFIX/include" \
       LDFLAGS="-L$PREFIX/lib $LDFLAGS" LIBS="-lffi -lgmp" \
  && make -j"$JOBS" ) \
  || die "build swtpm — vérifiez libtasn1/libcrypto/glib dans \$PREFIX (build-deps.sh)"

BIN_SWTPM="$SWTPM_DIR/src/swtpm/.libs/swtpm"          # binaire réel (libtool)
[ -f "$BIN_SWTPM" ] || BIN_SWTPM="$SWTPM_DIR/src/swtpm/swtpm"
[ -f "$BIN_SWTPM" ] || die "binaire swtpm introuvable après make"
cp -f "$BIN_SWTPM" "$OUT/libswtpm.so"
"$STRIP" "$OUT/libswtpm.so"
ok "libswtpm.so ($(du -h "$OUT/libswtpm.so" | cut -f1))"
echo "Astuce : WinDroid le lance via preCommand (socket UNIX) — voir
WinDroidViewModel.kt et le message « swtpm-sock introuvable » p.12 en cas d'échec."
