#!/usr/bin/env bash
# =============================================================================
# get-ovmf.sh — Firmware UEFI OVMF pour Windows 11 (TPM 2.0 + Secure Boot)
# Récupère OVMF_CODE.fd, OVMF_CODE.secboot.fd et OVMF_VARS.fd (guide p.10)
# puis les place dans $OUT/firmware/ prêts à copier dans
# app/src/main/assets/firmware/ (copiés vers <filesDir>/firmware/ au 1er boot).
# =============================================================================
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/00-env.sh"

DEST="$OUT/firmware"; mkdir -p "$DEST"
log "Firmware UEFI OVMF → $DEST"

from_apt() {
    # 1) Paquet ovmf déjà installé sur la machine hôte ?
    for d in /usr/share/OVMF /usr/share/ovmf /usr/share/qemu; do
        [ -d "$d" ] || continue
        cp -f "$d"/OVMF_CODE_4M.fd          "$DEST/OVMF_CODE.fd"        2>/dev/null || true
        cp -f "$d"/OVMF_CODE_4M.secboot.fd  "$DEST/OVMF_CODE.secboot.fd" 2>/dev/null || true
        cp -f "$d"/OVMF_VARS_4M.fd          "$DEST/OVMF_VARS.fd"        2>/dev/null || true
        cp -f "$d"/OVMF_CODE.fd             "$DEST/OVMF_CODE.fd"        2>/dev/null || true
        cp -f "$d"/OVMF_CODE.secboot.fd     "$DEST/OVMF_CODE.secboot.fd" 2>/dev/null || true
        cp -f "$d"/OVMF_VARS.fd             "$DEST/OVMF_VARS.fd"        2>/dev/null || true
    done
    [ -f "$DEST/OVMF_CODE.fd" ] && [ -f "$DEST/OVMF_VARS.fd" ]
}

from_prebuilt() {
    # 2) Binaires préconstruits (dépôt ovmf-prebuilt, release vérifiée le 20/12/2026)
    local url="${OVMF_PREBUILT_URL:-https://github.com/rust-osdev/ovmf-prebuilt/releases/download/edk2-stable202611-r1/edk2-stable202611-r1-bin.tar.xz}"
    log "Téléchargement $url"
    curl -fL "$url" -o "$BUILD/ovmf.tar.xz" || return 1
    rm -rf "$BUILD/ovmf-x" && mkdir -p "$BUILD/ovmf-x"
    tar -xJf "$BUILD/ovmf.tar.xz" -C "$BUILD/ovmf-x"
    local base; base="$(find "$BUILD/ovmf-x" -type d -name x64 | head -1)"
    [ -n "$base" ] || return 1
    cp -f "$base/code.fd" "$DEST/OVMF_CODE.fd" 2>/dev/null || true
    cp -f "$base/vars.fd" "$DEST/OVMF_VARS.fd" 2>/dev/null || true
    [ -f "$DEST/OVMF_CODE.fd" ] && [ -f "$DEST/OVMF_VARS.fd" ]
}

if from_apt; then
    ok "OVMF copié depuis le paquet ovmf de l'hôte"
elif from_prebuilt; then
    ok "OVMF téléchargé (ovmf-prebuilt)"
else
    die "aucune source disponible.
    → sudo apt install ovmf   puis relancez ce script
    → ou exportez OVMF_PREBUILT_URL=<url .tar.xz direct>"
fi

[ -f "$DEST/OVMF_CODE.secboot.fd" ] || warn "OVMF_CODE.secboot.fd absent de cette source.
    Secure Boot requiert la variante secboot (paquet ovmf Debian/Ubuntu ou edk2 compilé).
    Sans elle : Windows 11 fonctionne avec LabConfig / Bypass Secure Boot (guide p.4)."

log "Contenu de $DEST :"
ls -lh "$DEST"
echo "
Prochaine étape (guide p.10) :
  cp $DEST/*.fd <projet>/app/src/main/assets/firmware/
puis copie vers <filesDir>/firmware/ au premier lancement de la VM."
