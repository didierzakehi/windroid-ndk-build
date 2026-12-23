#!/usr/bin/env bash
# =============================================================================
# build-freerdp.sh — FreeRDP client → $OUT/libfreerdp-client.so (Mode C, p.11)
# Client RDP natif : presse-papiers +auto-reconnect, args générés par
# RdpProbeClient.buildFreeRdpArgs (ex. : +clipboard /auto-reconnect).
# NB : exécuter build-deps.sh avant (OpenSSL + zlib statiques).
# -----------------------------------------------------------------------------
# Choix du client CLI :
#  - Par défaut, ce script construit `sfreerdp` (client de référence FreeRDP,
#    GDI logiciel, sans dépendance X11/SDL — exécutable sur Android tel quel).
#  - Pour toutes les fonctionnalités de `xfreerdp` (audio AAudio, etc.), il
#    faut appliquer votre patch WinDroid AVANT cmake : mettez WITH_SAMPLE=OFF
#    et WITH_X11=ON dans ce script + fournissez libX11 (voir README §Limites).
# =============================================================================
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/00-env.sh"
check_host_tools

[ -f "$PREFIX/lib/libssl.a" ] || die "OpenSSL absent de \$PREFIX → lancez d'abord ./build-deps.sh"

FREERDP_DIR="$SRC/freerdp"
clone_ref "https://github.com/FreeRDP/FreeRDP.git" "$FREERDP_DIR" "$FREERDP_TAG"

# --- Patch aarch64/Clang : FreeRDP 2.x ajoute -mfloat-abi=... pour ARM
#     (invalide sur aarch64 → "unsupported option '-mfloat-abi=' for target
#     'aarch64-none-linux-android24'"). On retire cette option des fichiers
#     CMake avant la configuration. Idempotent : « || true » évite que grep,
#     sans résultat à la relance, arrête le script (set -o pipefail).
log "Patch -mfloat-abi= (option ARM 32-bit invalide sur aarch64)"
{ grep -rlF -- "-mfloat-abi=" "$FREERDP_DIR" 2>/dev/null || true; } \
    | xargs -r sed -i -E 's/-mfloat-abi=[^ ") ]*//g'

# --- FreeRDP 2.x et libssl.a (OpenSSL 3) définissent tous deux « tls_free » :
#     en statique, ld.lld refuse le doublon. On renomme celui de FreeRDP.
log "Patch tls_free (conflit avec OpenSSL statique)"
{ grep -rlw --include='*.[ch]' tls_free "$FREERDP_DIR" || true; } \
    | xargs -r sed -i 's/\btls_free\b/freerdp_tls_free/g'

log "FreeRDP ($FREERDP_TAG) — client CLI"
cmake -S "$FREERDP_DIR" -B "$BUILD/freerdp" \
    -DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK_HOME/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI=$ABI -DANDROID_PLATFORM=android-$API \
    -DCMAKE_INSTALL_PREFIX="$PREFIX" \
    -DCMAKE_PREFIX_PATH="$PREFIX" \
    -DCMAKE_FIND_ROOT_PATH="$PREFIX" \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF \
    -DWITH_CLIENT=ON -DWITH_SERVER=OFF \
    -DWITH_SAMPLE=ON -DWITH_X11=OFF -DWITH_WAYLAND=OFF \
    -DWITH_GSTREAMER_1_0=OFF -DWITH_CUPS=OFF -DWITH_PULSE=OFF \
    -DWITH_ALSA=OFF -DWITH_OSS=OFF -DWITH_FFMPEG=OFF -DWITH_OPENH264=OFF \
    -DWITH_JPEG=OFF -DWITH_LIBUSB=OFF -DWITH_PCSC=OFF \
    -DCHANNEL_URBDRC=OFF -DCHANNEL_PRINTER=OFF \
    -DWITH_MANPAGES=OFF \
    -DWITH_OPENSSL=ON \
    -DCMAKE_EXE_LINKER_FLAGS="-Wl,-z,max-page-size=16384"
# --target sfreerdp : ne pas compiler la bibliothèque JNI du client Android
cmake --build "$BUILD/freerdp" --target sfreerdp -j"$JOBS"

CLIENT_BIN="$BUILD/freerdp/client/Sample/sfreerdp"
if [ ! -f "$CLIENT_BIN" ] && [ -f "$BUILD/freerdp/client/X11/xfreerdp" ]; then
    CLIENT_BIN="$BUILD/freerdp/client/X11/xfreerdp"   # si vous avez appliqué un patch
fi
[ -f "$CLIENT_BIN" ] || die "client FreeRDP introuvable (client/Sample/sfreerdp attendu)"
cp -f "$CLIENT_BIN" "$OUT/libfreerdp-client.so"
"$STRIP" "$OUT/libfreerdp-client.so"
ok "libfreerdp-client.so ($(du -h "$OUT/libfreerdp-client.so" | cut -f1))"
echo "Astuce : testez la joignabilité avant tout — WinDroid ouvre un socket
TCP sur le port 3389 (RdpProbe, délai max 3 s — guide p.6)."
