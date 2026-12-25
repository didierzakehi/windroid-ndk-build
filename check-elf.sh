#!/usr/bin/env bash
# =============================================================================
# check-elf.sh — Vérification des binaires produits (guide p.12, étapes #1-#2)
# 1) ELF 64-bit ARM aarch64 (jamais x86-64 — erreur « wrong ELF class »),
#    sauf binaires glibc du rootfs : libbox64.so (aarch64) et libwine.so (x86-64)
# 2) Type DYN (PIE) — requis par Android
# 3) Alignement des segments LOAD (16 Ko recommandé pour API 35/36)
# 4) Dépendances dynamiques NEEDED inattendues (« CANNOT LINK EXECUTABLE »)
# Usage : ./check-elf.sh [répertoire_contenant_les_.so]   (défaut : $OUT)
# =============================================================================
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/00-env.sh"

DIR="${1:-$OUT}"
command -v file >/dev/null || die "utilitaire « file » absent (apt install file)"

# Bibliothèques système Android autorisées (bionic + libs stables du NDK)
ALLOWED_RE='^(libc\.so|libm\.so|libdl\.so|liblog\.so|libOpenSLES\.so|libz\.so|libstdc\+\+\.so|libc\+\+_shared\.so)$'

FAIL=0
log "Vérification ELF de $DIR"
for f in "$DIR"/*.so; do
    [ -e "$f" ] || die "aucun .so dans $DIR"
    name="$(basename "$f")"
    printf '\n--- %s ---\n' "$name"

    # Binaires glibc du rootfs, lancés via PRoot et jamais par Android
    # directement : les règles PIE/NEEDED d'Android ne s'appliquent pas et
    # leur architecture est volontairement différente d'aarch64 :
    #   - libbox64.so : aarch64 glibc (DynaRec, cross-compilateur glibc)
    #   - libwine.so  : x86_64 glibc (Wine, traduit à l'exécution par Box64)
    case "$name" in
        libbox64.so) EXPECTED='ARM aarch64' ;;
        libwine.so)  EXPECTED='x86-64' ;;
        *) EXPECTED='' ;;
    esac
    if [ -n "$EXPECTED" ]; then
        if file "$f" | grep -q "$EXPECTED"; then
            ok "binaire glibc rootfs ($EXPECTED) : contrôles bionic ignorés"
        else
            warn "$(file "$f")"
            warn "architecture inattendue pour $name (attendu : $EXPECTED)"; FAIL=1
        fi
        continue
    fi

    # 1) Architecture
    if file "$f" | grep -q 'ARM aarch64'; then
        ok "architecture : ARM aarch64"
    else
        warn "$(file "$f")"; warn "PAS aarch64 → « wrong ELF class / bad ELF magic » au lancement"; FAIL=1
    fi

    # 2) Type ELF (PIE = DYN)
    TYPE="$($READELF -h "$f" | awk '/Type:/{print $2}')"
    if [ "$TYPE" = "DYN" ]; then
        ok "type ELF : DYN (PIE)"
    elif [ "$name" = "libproot_loader.so" ] && [ "$TYPE" = "EXEC" ]; then
        ok "type ELF : EXEC (normal pour le chargeur statique de PRoot)"
    else
        warn "type ELF : $TYPE — Android exige DYN (PIE), sinon crash exec"; FAIL=1
    fi

    # 3) Alignement des segments LOAD
    ALIGN="$($READELF -lW "$f" | awk '/LOAD/{print $NF}' | sort -n | head -1)"
    case "$ALIGN" in
        0x4000|0x10000) ok "alignement LOAD : $ALIGN (16 Ko — prêt pour API 35/36)" ;;
        *) warn "alignement LOAD : ${ALIGN:-?} (< 16 Ko) — recompilez avec -Wl,-z,max-page-size=16384 pour cibler l'API 35+" ;;
    esac

    # 4) Dépendances NEEDED
    NEEDS="$($READELF -d "$f" | awk '/NEEDED/{print $NF}' | tr -d '[]' || true)"
    if [ -z "$NEEDS" ]; then
        ok "aucune dépendance dynamique inattendue"
    else
        while IFS= read -r lib; do
            [ -z "$lib" ] && continue
            if echo "$lib" | grep -Eq "$ALLOWED_RE"; then
                ok "NEEDED $lib (système Android)"
            else
                warn "NEEDED $lib → « CANNOT LINK EXECUTABLE » si absente : recompilez cette
         dépendance en statique dans \$PREFIX (guide p.12)" ; FAIL=1
            fi
        done <<< "$NEEDS"
    fi
done

printf '\n'
if [ "$FAIL" -eq 0 ]; then
    ok "Tous les binaires sont conformes."
else
    die "un ou plusieurs binaires sont non conformes — corrigez avant de les copier dans jniLibs"
fi
