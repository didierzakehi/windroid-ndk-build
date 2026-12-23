#!/usr/bin/env bash
# =============================================================================
# build-all.sh — Orchestrateur complet (Linux ou WSL2, guide p.9 §02)
#   ./build-all.sh                 → tout construire (deps + 7 binaires + ELF)
#   ./build-all.sh --skip-deps     → dépendances déjà compilées
#   ./build-all.sh --install <dir> → en plus, copier vers jniLibs du projet
# Durée indicative : 2-4 h selon la machine (QEMU et Wine sont les plus longs).
# =============================================================================
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/00-env.sh"

SKIP_DEPS=0; INSTALL_DIR=""
while [ $# -gt 0 ]; do
    case "$1" in
        --skip-deps) SKIP_DEPS=1; shift ;;
        --install)   INSTALL_DIR="${2:?--install attend un chemin}"; shift 2 ;;
        *) die "option inconnue : $1 ( --skip-deps | --install <dir> )" ;;
    esac
done

log "Début du build — cible $TARGET (API $API), NDK $(basename "$ANDROID_NDK_HOME")"
START="$SECONDS"
step() { local t0="$SECONDS"; "$HERE/$1" || die "$1 a échoué — corrigez puis relancez (les étapes sont idempotentes)"
         ok "$1 terminé en $((SECONDS - t0)) s"; }

[ "$SKIP_DEPS" -eq 1 ] || step build-deps.sh
step build-qemu.sh
step build-swtpm.sh
step build-pr.sh
step build-box64.sh
step build-wine.sh
step build-freerdp.sh

log "Contrôle qualité ELF"
"$HERE/check-elf.sh" "$OUT"

if [ -n "$INSTALL_DIR" ]; then
    step "install-jnilibs.sh"
    "$HERE/install-jnilibs.sh" "$INSTALL_DIR"
fi

log "Build terminé en $(( (SECONDS - START) / 60 )) min — contenu de $OUT :"
ls -lh "$OUT"
cat <<'EOF'

Rappel des prochaines étapes (guides p.9-12) :
  1. ./get-ovmf.sh                          → firmware OVMF (Windows 11)
  2. ./install-jnilibs.sh <projet-WinDroid> → .so + firmware dans le projet
  3. Vérifier useLegacyPackaging + extractNativeLibs (le script les contrôle)
  4. ./gradlew app:assembleDebug            → APK
  5. Onglet Diagnostic de WinDroid → 7 binaires au vert « Présent »
EOF
