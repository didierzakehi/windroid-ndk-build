#!/usr/bin/env bash
# =============================================================================
# build-qemu.sh — QEMU x86_64-softmmu (MTTCG, VNC, QMP, TPM, slirp)
# Produit  : $OUT/libqemu-system-x86_64.so + $OUT/libqemu-img.so   (guide p.10)
# NB : exécuter build-deps.sh avant ce script.
# =============================================================================
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/00-env.sh"
check_host_tools

[ -f "$PREFIX/lib/pkgconfig/glib-2.0.pc" ] \
    || die "glib absente de \$PREFIX → lancez d'abord ./build-deps.sh"

# pkg-config ne doit voir QUE nos .pc ARM64 — sinon les .pc hôtes (libcurl →
# -I glibc) cassent le cross. Exporté au niveau script : make/ninja en profitent.
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

# Outils croisés que QEMU 9.2 détecte par noms génériques (pas d'option
# --cross-cc générique) : CC/CXX/AR/RANLIB/STRIP/READELF viennent de 00-env.sh.
BINP="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin"
export OBJCOPY="$BINP/llvm-objcopy" NM="$BINP/llvm-nm" AS="$CC" LD="$BINP/ld.lld"

QEMU_DIR="$(fetch_tar "https://download.qemu.org/qemu-${QEMU_VERSION}.tar.xz")"
QBUILD="$BUILD/qemu"

# --- Patchs bionic idempotents ------------------------------------------------
# 1) hostmem-shm.c : shm_open()/shm_unlink() absentes de bionic (API < 26)
HSHM="$QEMU_DIR/backends/hostmem-shm.c"
if [ -f "$HSHM" ] && ! grep -q WINDROID_BIONIC_SHM "$HSHM"; then
    sed -i '0,|#include "qemu/osdep.h"|s||#include "qemu/osdep.h"\n/* WINDROID_BIONIC_SHM : shm_open() absente de bionic (API < 26) */\n#if defined(__BIONIC__)\n#include <errno.h>\nstatic int shm_open(const char *path, int oflag, mode_t mode) { errno = ENOSYS; return -1; }\nstatic int shm_unlink(const char *path) { errno = ENOSYS; return -1; }\n#endif|' "$HSHM" \
      || warn "patch hostmem-shm.c non appliqué"
fi
# 2) ivshmem-server : IPC SysV (semget/shmget) absents de bionic API<27 → exclu
for SRV_MB in "$QEMU_DIR"/contrib/ivshmeserver/meson.build \
              "$QEMU_DIR"/contrib/ivshmem-server/meson.build; do
    [ -f "$SRV_MB" ] || continue
    grep -q WINDROID "$SRV_MB" && continue
    cp "$SRV_MB" "$SRV_MB.windroid-orig"
    echo "# WINDROID : ivshmem-server exclu (IPC SysV absents de bionic)" > "$SRV_MB"
done
# 3) ivshmem-test (qtest) exclu pour la même raison
QTMB="$QEMU_DIR/tests/qtest/meson.build"
if [ -f "$QTMB" ] && grep -q "ivshmem-test" "$QTMB"; then
    sed -i "s/\\['ivshmem-test'\\]/[]/g" "$QTMB"
fi

log "QEMU $QEMU_VERSION → configure (x86_64-softmmu)"
if [ ! -f "$QBUILD/config-host.mak" ]; then
    ( cd "$QBUILD" 2>/dev/null || { mkdir -p "$QBUILD" && cd "$QBUILD"; }
      # BIOS/VGA précompilés requis pour booter un PC x86 (pc-bios/bios.bin)
      if [ ! -f "$QEMU_DIR/pc-bios/bios.bin" ]; then
          ( cd "$QEMU_DIR" && git submodule update --init --depth 1 \
              roms/seabios roms/vgabios roms/sgabios ) || \
              warn "submodules roms indisponibles → vérifiez pc-bios/bios.bin avant le premier boot"
      fi
      "$QEMU_DIR/configure" \
        --cpu=aarch64 --cross-prefix= \
        --target-list=x86_64-softmmu \
        --prefix="$QBUILD/install" \
        --enable-pie --enable-tools --enable-vnc \
        --enable-slirp --enable-tpm \
        --audio-drv-list= \
        --disable-gtk --disable-sdl --disable-curses --disable-opengl \
        --disable-virglrenderer --disable-docs --disable-guest-agent \
        --disable-libusb --disable-smartcard --disable-spice \
        --disable-libiscsi --disable-libnfs --disable-virtfs \
        --disable-zstd --disable-snappy --disable-bzip2 \
        --disable-gnutls --disable-nettle --disable-gcrypt \
        --disable-capstone --disable-fdt \
        --disable-vhost-user --disable-vhost-kernel --disable-vhost-vdpa \
        --disable-werror ) || die "configure QEMU (voir \$BUILD/qemu pour les logs)"
fi

log "Compilation QEMU (-j$JOBS, plusieurs minutes)"
make -C "$QBUILD" -j"$JOBS"

log "Copie vers $OUT (nommage lib*.so requis par SELinux W^X, guide p.9)"
cp -f "$QBUILD/qemu-system-x86_64" "$OUT/libqemu-system-x86_64.so"
cp -f "$QBUILD/qemu-img"           "$OUT/libqemu-img.so"
"$STRIP" "$OUT/libqemu-system-x86_64.so" "$OUT/libqemu-img.so"
ok "libqemu-system-x86_64.so ($(du -h "$OUT/libqemu-system-x86_64.so" | cut -f1))"
ok "libqemu-img.so ($(du -h "$OUT/libqemu-img.so" | cut -f1))"
echo "Astuce : la commande QEMU exacte générée par WinDroid est visible dans
l'onglet Viewport → Console CLI (QemuCommandBuilder.kt, guide p.7)."
