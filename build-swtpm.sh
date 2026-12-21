#!/usr/bin/env bash
# =============================================================================
# build-swtpm.sh — libtpms + swtpm → $OUT/libswtpm.so
# Émulateur TPM 2.0 requis pour Windows 11, appelé via socket UNIX par QEMU
# (chardev=socket, swtpm-sock — guide p.10 et p.12).
# NB : exécuter build-deps.sh avant (OpenSSL + glib dans $PREFIX).
# =============================================================================
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/00-env.sh"
check_host_tools

[ -f "$PREFIX/lib/libssl.a" ] || die "OpenSSL absent de \$PREFIX → lancez d'abord ./build-deps.sh"
[ -f "$PREFIX/lib/pkgconfig/glib-2.0.pc" ] || die "glib absente de \$PREFIX → lancez d'abord ./build-deps.sh"

# --- 1. libtpms --------------------------------------------------------------
TPMS_DIR="$SRC/libtpms"
clone_ref "https://github.com/stefanberger/libtpms.git" "$TPMS_DIR" "$LIBTPMS_TAG"
# clang r27+ refuse les déclarations implicites : libtpms 0.10.x utilise index()
# (legacy BSD, absente de bionic) — remplacement idempotent par strchr()
RP="$TPMS_DIR/src/tpm2/RuntimeProfile.c"
if [ -f "$RP" ] && grep -qE '\bindex\(' "$RP"; then
    sed -i 's/\bindex(/strchr(/g' "$RP"
    ok "patch index() → strchr() appliqué"
fi
log "libtpms ($LIBTPMS_TAG)"
if [ ! -f "$PREFIX/lib/libtpms.a" ]; then
    ( cd "$TPMS_DIR" \
      && ./autogen.sh --host="$TARGET" --prefix="$PREFIX" \
           --with-tpm2 --disable-shared --enable-static \
           CFLAGS="$CFLAGS" CPPFLAGS="-I$PREFIX/include" \
           LDFLAGS="-L$PREFIX/lib $LDFLAGS" \
      && make -j"$JOBS" && make install )
    ok "libtpms installée dans \$PREFIX"
else ok "libtpms déjà installée"; fi

# --- 2. swtpm (binaire client renommé libswtpm.so) ---------------------------
SWTPM_DIR="$SRC/swtpm"
clone_ref "https://github.com/stefanberger/swtpm.git" "$SWTPM_DIR" "$SWTPM_TAG"
# même patch index() → strchr() pour swtpm (bionic n'a pas index())
for _f in "$SWTPM_DIR"/src/swtpm/*.c; do
    if [ -f "$_f" ] && grep -qE '\bindex\(' "$_f"; then
        sed -i 's/\bindex(/strchr(/g' "$_f"
        ok "patch strchr appliqué à $(basename "$_f")"
    fi
done
log "swtpm ($SWTPM_TAG)"
( cd "$SWTPM_DIR" \
  && ./autogen.sh --host="$TARGET" --prefix="$PREFIX" \
       --with-tpm2 --without-curses --without-gnutls --without-seccomp \
       --disable-tests \
       CFLAGS="$CFLAGS" CPPFLAGS="-I$PREFIX/include" \
       LDFLAGS="-L$PREFIX/lib $LDFLAGS" \
       LIBS="-lffi -lgmp" \
  && make -j"$JOBS" ) \
  || die "build swtpm — si configure exige gnutls, ajoutez gmp+nettle+gnutls statiques dans \$PREFIX"

BIN_SWTPM="$SWTPM_DIR/src/swtpm/swtpm"
# libtool : le vrai binaire ELF est dans .libs/ (au-dessus : script wrapper)
[ -f "$SWTPM_DIR/src/swtpm/.libs/swtpm" ] && BIN_SWTPM="$SWTPM_DIR/src/swtpm/.libs/swtpm"
[ -f "$BIN_SWTPM" ] || die "binaire swtpm introuvable après make"
cp -f "$BIN_SWTPM" "$OUT/libswtpm.so"
"$STRIP" "$OUT/libswtpm.so"
ok "libswtpm.so ($(du -h "$OUT/libswtpm.so" | cut -f1))"
echo "Astuce : WinDroid le lance via preCommand (socket UNIX) — voir
WinDroidViewModel.kt et le message « swtpm-sock introuvable » p.12 en cas d'échec."
