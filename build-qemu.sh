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

QEMU_DIR="$(fetch_tar "https://download.qemu.org/qemu-${QEMU_VERSION}.tar.xz")"
QBUILD="$BUILD/qemu"

log "QEMU $QEMU_VERSION → configure (x86_64-softmmu)"
if [ ! -f "$QBUILD/config-host.mak" ]; then
    ( cd "$QBUILD" 2>/dev/null || { mkdir -p "$QBUILD" && cd "$QBUILD"; }
      export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
      # BIOS/VGA précompilés requis pour booter un PC x86 (pc-bios/bios.bin)
      if [ ! -f "$QEMU_DIR/pc-bios/bios.bin" ]; then
          ( cd "$QEMU_DIR" && git submodule update --init --depth 1 \
              roms/seabios roms/vgabios roms/sgabios ) || \
              warn "submodules roms indisponibles → vérifiez pc-bios/bios.bin avant le premier boot"
      fi
      "$QEMU_DIR/configure" \
        --cross-cc="$CC" \
        --target-list=x86_64-softmmu \
        --prefix="$QBUILD/install" \
        --enable-pie --enable-mttcg --enable-tools --enable-vnc \
        --enable-slirp --enable-tpm \
        --audio-drv-list= \
        --disable-gtk --disable-sdl --disable-curses --disable-opengl \
        --disable-virglrenderer --disable-docs --disable-guest-agent \
        --disable-libusb --disable-smartcard --disable-spice \
        --disable-libiscsi --disable-libnfs --disable-virtfs \
        --disable-zstd --disable-snappy --disable-bzip2 \
        --disable-gnutls --disable-nettle --disable-gcrypt \
        --disable-capstone --disable-fdt \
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
