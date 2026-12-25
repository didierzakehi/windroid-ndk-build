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
    # talloc.c inclut "replace.h" (couche de portabilité Samba) : version minimale
    cat > "$TMP_O/replace.h" <<'EOF'
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include <unistd.h>
#include <errno.h>
#include <limits.h>
#define HAVE_VA_COPY 1
#define HAVE_CONSTRUCTOR_ATTRIBUTE 1
#define HAVE_INTPTR_T 1
#ifndef MIN
#define MIN(a,b) ((a)<(b)?(a):(b))
#endif
#define TALLOC_BUILD_VERSION_MAJOR 2
#define TALLOC_BUILD_VERSION_MINOR 4
#define TALLOC_BUILD_VERSION_RELEASE 2
EOF
    "$CC" $CFLAGS -D_GNU_SOURCE -I"$TMP_O" -I"$TALLOC_DIR" -c "$TALLOC_DIR/talloc.c" -o "$TMP_O/talloc.o"
    "$AR" rcs "$PREFIX/lib/libtalloc.a" "$TMP_O/talloc.o"
    cp -f "$TALLOC_DIR/talloc.h" "$PREFIX/include/"
    ok "libtalloc.a installée"
else ok "libtalloc déjà installée"; fi

# --- 2. PRoot ----------------------------------------------------------------
PROOT_DIR="$SRC/proot"
# Fork Termux : émule les appels système que le filtre seccomp d'Android
# bloque (sinon le programme invité meurt avec le signal 31, SIGSYS).
clone_ref "https://github.com/termux/proot.git" "$PROOT_DIR" "$PROOT_REF"
log "PRoot ($PROOT_REF)"
# Le GNUmakefile de PRoot exige talloc.pc et complète CFLAGS/LDFLAGS avec « += » :
# on les passe par l'environnement (en argument de make, ils seraient écrasés).
mkdir -p "$PREFIX/lib/pkgconfig"
cat > "$PREFIX/lib/pkgconfig/talloc.pc" <<EOF
Name: talloc
Description: talloc statique
Version: $TALLOC_VERSION
Cflags: -I$PREFIX/include
Libs: -L$PREFIX/lib -ltalloc
EOF
PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig" CFLAGS="$CFLAGS -I$PREFIX/include" LDFLAGS="$LDFLAGS -L$PREFIX/lib" \
make -C "$PROOT_DIR/src" -j"$JOBS" proot WITHOUT_PYTHON=1 \
    CC="$CC" LD="$CC" STRIP="$STRIP" \
    OBJCOPY="$BIN/llvm-objcopy" OBJDUMP="$BIN/llvm-objdump"

PROOT_BIN="$PROOT_DIR/src/proot"
[ -f "$PROOT_BIN" ] || die "binaire proot introuvable après make"
cp -f "$PROOT_BIN" "$OUT/libproot.so"
"$STRIP" "$OUT/libproot.so"
ok "libproot.so ($(du -h "$OUT/libproot.so" | cut -f1))"

LOADER_BIN="$PROOT_DIR/src/loader/loader"
[ -f "$LOADER_BIN" ] || die "chargeur PRoot introuvable après make"
cp -f "$LOADER_BIN" "$OUT/libproot_loader.so"
"$STRIP" "$OUT/libproot_loader.so"
ok "libproot_loader.so"
echo "Astuce : liens symboliques du rootfs → conservez PROOT_TMP_DIR=\$cacheDir
dans WineBox64CommandBuilder.kt (guide p.11)."
