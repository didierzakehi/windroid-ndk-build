#!/usr/bin/env bash
# =============================================================================
# build-box64.sh — Box64 (DynaRec ARM64) → $OUT/libbox64.so
# Traducteur JIT x86_64 → ARM64 qui exécute Wine x86_64 dans le rootfs
# (guide p.5 : profils STRONG / Equilibré / Compatibilité).
# =============================================================================
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/00-env.sh"
check_host_tools

BOX64_DIR="$SRC/box64"
clone_ref "https://github.com/ptitSeb/box64.git" "$BOX64_DIR" "$BOX64_REF"

# Box64 s'exécute DANS le rootfs glibc (via PRoot) : on le compile avec le
# toolchain glibc ARM64 de l'hôte, pas avec le NDK (bionic).
if ! command -v aarch64-linux-gnu-gcc >/dev/null; then
    log "Installation du compilateur ARM64 glibc"
    sudo apt-get update \
        && sudo apt-get install -y gcc-aarch64-linux-gnu libc6-dev-arm64-cross \
        || die "installez gcc-aarch64-linux-gnu et libc6-dev-arm64-cross"
fi

log "Box64 ($BOX64_REF) — DynaRec ARM64 (glibc)"
# env -u : ignorer les compilateurs et options NDK exportés par 00-env.sh
XENV=(env -u CC -u CXX -u CFLAGS -u CXXFLAGS -u CPPFLAGS -u LDFLAGS -u AR -u RANLIB)
"${XENV[@]}" cmake -S "$BOX64_DIR" -B "$BUILD/box64" \
    -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
    -DCMAKE_C_COMPILER=aarch64-linux-gnu-gcc \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DARM64=ON -DARM_DYNAREC=ON \
    -DCMAKE_EXE_LINKER_FLAGS="-Wl,-z,max-page-size=16384"
if ! "${XENV[@]}" cmake --build "$BUILD/box64" -j"$JOBS" > "$BUILD/box64.log" 2>&1; then
    grep -m20 -A3 'error' "$BUILD/box64.log" || tail -n 40 "$BUILD/box64.log"
    die "compilation Box64"
fi

BOX64_BIN="$BUILD/box64/box64"
[ -f "$BOX64_BIN" ] || die "binaire box64 introuvable après cmake --build"
cp -f "$BOX64_BIN" "$OUT/libbox64.so"
"$STRIP" "$OUT/libbox64.so"
ok "libbox64.so ($(du -h "$OUT/libbox64.so" | cut -f1))"
echo "Astuce : Box64 attend un rootfs glibc (Wine x86_64 n'utilise pas Bionic,
d'où PRoot + ld-linux-aarch64.so.1 — guide p.11). En cas de SIGSEGV au
démarrage, passez le profil DynaRec sur « Compatibilité stricte » (p.12)."
