#!/usr/bin/env bash
# =============================================================================
# get-wine.sh — Wine x86_64 (WoW64) préconstruit, destiné au ROOTFS
# Wine n'est pas un .so Android : c'est un ensemble de fichiers x86_64 exécutés
# par Box64 dans le rootfs glibc. Source : github.com/Kron4ek/Wine-Builds
# =============================================================================
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/00-env.sh"

VER="11.20"
NAME="wine-${VER}-amd64-wow64.tar.xz"
SHA="482a493c755dcea776199b86560e0fb0f969bb0275c67d88120b0b35b0df34b9"
DEST="$OUT/wine"; mkdir -p "$DEST"

log "Wine $VER (x86_64, WoW64)"
curl -fL --retry 3 --connect-timeout 30 \
    "https://github.com/Kron4ek/Wine-Builds/releases/download/${VER}/${NAME}" \
    -o "$DEST/$NAME" || die "téléchargement de Wine"
echo "$SHA  $DEST/$NAME" | sha256sum -c - || die "empreinte Wine incorrecte"
ok "$NAME ($(du -h "$DEST/$NAME" | cut -f1))"
echo "À extraire dans <filesDir>/rootfs/opt/ puis lancer :
  box64 /opt/wine-${VER}-amd64-wow64/bin/wine"
