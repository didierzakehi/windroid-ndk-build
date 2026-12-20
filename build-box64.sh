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

log "Box64 ($BOX64_REF) — DynaRec ARM64"
cmake -S "$BOX64_DIR" -B "$BUILD/box64" \
    -DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK_HOME/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI=$ABI -DANDROID_PLATFORM=android-$API \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DARM64=ON -DARM_DYNAREC=ON \
    -DCMAKE_EXE_LINKER_FLAGS="-Wl,-z,max-page-size=16384"
cmake --build "$BUILD/box64" -j"$JOBS"

BOX64_BIN="$BUILD/box64/box64"
[ -f "$BOX64_BIN" ] || die "binaire box64 introuvable après cmake --build"
cp -f "$BOX64_BIN" "$OUT/libbox64.so"
"$STRIP" "$OUT/libbox64.so"
ok "libbox64.so ($(du -h "$OUT/libbox64.so" | cut -f1))"
echo "Astuce : Box64 attend un rootfs glibc (Wine x86_64 n'utilise pas Bionic,
d'où PRoot + ld-linux-aarch64.so.1 — guide p.11). En cas de SIGSEGV au
démarrage, passez le profil DynaRec sur « Compatibilité stricte » (p.12)."
