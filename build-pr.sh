#!/usr/bin/env bash
# =============================================================================
# build-pr.sh — talloc (statique) + PRoot → $OUT/libproot.so
# Conteneur rootless Wine/Box64 : appelé avec --kill-on-exit -r <filesDir>/rootfs
# -b /dev -b <prefix>:/home/windroid/.wine (guide p.11).
# Astuce Android : PROOT_TMP_DIR=$cacheDir au moment de l'exécution.
# =============================================================================
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/00-env.sh"
check_host_tools

# --- 1. libtalloc statique (compilation directe, sans waf) -------------------
TALLOC_DIR="$(fetch_tar "https://www.samba.org/ftp/talloc/talloc-${TALLOC_VERSION}.tar.gz")"
log "talloc ($TALLOC_VERSION)"
if [ ! -f "$PREFIX/lib/libtalloc.a" ]; then
    TMP_O="$BUILD/talloc-obj"; mkdir -p "$TMP_O"
    "$CC" $CFLAGS -I"$TALLOC_DIR" -c "$TALLOC_DIR/talloc.c" -o "$TMP_O/talloc.o"
    "$AR" rcs "$PREFIX/lib/libtalloc.a" "$TMP_O/talloc.o"
    cp -f "$TALLOC_DIR/talloc.h" "$PREFIX/include/"
    ok "libtalloc.a installée"
else ok "libtalloc déjà installée"; fi

# --- 2. PRoot ----------------------------------------------------------------
PROOT_DIR="$SRC/proot"
clone_ref "https://github.com/proot-me/proot.git" "$PROOT_DIR" "$PROOT_REF"
log "PRoot ($PROOT_REF)"
# make -C src avec arguments en ligne de commande (ils écrasent le Makefile)
make -C "$PROOT_DIR/src" -j"$JOBS" \
    CC="$CC" \
    CFLAGS="-O2 -fPIC -I$PREFIX/include -D_FILE_OFFSET_BITS=64" \
    LDFLAGS="-L$PREFIX/lib -Wl,-z,max-page-size=16384" \
    LDLIBS="-ltalloc"

PROOT_BIN="$PROOT_DIR/src/proot"
[ -f "$PROOT_BIN" ] || die "binaire proot introuvable après make"
cp -f "$PROOT_BIN" "$OUT/libproot.so"
"$STRIP" "$OUT/libproot.so"
ok "libproot.so ($(du -h "$OUT/libproot.so" | cut -f1))"
echo "Astuce : liens symboliques du rootfs → conservez PROOT_TMP_DIR=\$cacheDir
dans WineBox64CommandBuilder.kt (guide p.11)."
