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

# bionic n'a pas shm_open (POSIX) : le backend memory-backend-shm est neutralisé
# sur Android (le backend memfd, utilisable, reste compilé)
HMS="$QEMU_DIR/backends/hostmem-shm.c"
if [ -f "$HMS" ] && ! grep -q "__ANDROID__" "$HMS"; then
    sed -i '1i#if !defined(__ANDROID__) /* bionic: pas de shm_open */' "$HMS"
    printf '#endif\n' >> "$HMS"
    ok "patch hostmem-shm (bionic) appliqué"
fi
# idem : ivshmem-server (contrib) utilise shm_open → exclu de la cible aarch64
MQB="$QEMU_DIR/meson.build"
if [ -f "$MQB" ] && ! grep -q "cpu_family() != 'aarch64'" "$MQB"; then
    sed -i "s|    subdir('contrib/ivshmem-server')|# windroid: bionic sans shm_open\n    if host_machine.cpu_family() != 'aarch64'\n      subdir('contrib/ivshmem-server')\n    endif|" "$MQB"
    ok "patch ivshmem-server (bionic) appliqué"
fi
# le test qtest d'ivshmem tire les mêmes sources → exclu aussi
QTB="$QEMU_DIR/tests/qtest/meson.build"
if [ -f "$QTB" ] && grep -q "\['ivshmem-test'\] : \[\]" "$QTB"; then
    sed -i "s|\['ivshmem-test'\]|\[\]|" "$QTB"
    ok "patch ivshmem-test (bionic) appliqué"
fi

# pkg-config ne doit voir QUE nos dépendances ARM64 : les .pc de l'hôte
# (libcurl, gnutls…) injecteraient des -I glibc et casseraient le cross.
# Exporté au niveau du script : make → ninja → meson-regenerate doit
# hériter du même environnement que le configure initial.
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

log "QEMU $QEMU_VERSION → configure (x86_64-softmmu)"
if [ ! -f "$QBUILD/config-host.mak" ]; then
    ( cd "$QBUILD" 2>/dev/null || { mkdir -p "$QBUILD" && cd "$QBUILD"; }
      # QEMU 9.2 : pas d'option générique --cross-cc ; mode croisé via
      # --cpu=aarch64 + --cross-prefix (vide) + variables CC/CXX/AR/... (guide p.10)
      export CC CXX AR RANLIB STRIP READELF
      export AS="$BIN/llvm-as" OBJCOPY="$BIN/llvm-objcopy" NM="$BIN/llvm-nm" LD="$BIN/ld.lld"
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
