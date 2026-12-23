-wine.sh
#!/usr/bin/env bash
# ================================================================================
# build-wine.sh — Wine (x86_64) → $OUT/libwine.so + $OUT/wine-x86_64/ (7ᵉ binaire)
# Couche de compatibilité Windows, exécutée par Box64 dans la glibc rootfs via
# PRoot (même architecture que Winlator, guide p.5/p.11).
#
# - Côté unix : compilé NATIVEMENT (gcc/glibc x86_64), PAS avec le NDK :
# Wine tourne dans le rootfs et est traduit à l'exécution par Box64.
# - Côté PE : compilé par mingw-w64 (x86_64-w64-mingw32) — obligatoire
# depuis Wine 5.3 (les dll Windows sont de vrais binaires PE).
# - Architecture : x86_64 uniquement (--enable-archs=x86_64). Boîte64 ne
# traduit que le 64 bits ; les applications 32 bits exigeaient box86.
#
# Sorties :
# $OUT/libwine.so → le chargeur Wine (ELF x86_64 — 7ᵉ binaire du diagnostic)
# $OUT/wine-x86_64/ → arbre usr/ complet (bin, lib/wine, share/wine) à
# recopier tel quel dans le rootfs (<rootfs>/usr/)
# ================================================================================
source  "$(cd " $(dirname "${BASH_SOURCE[0]}" ) " && pwd)/00-env.sh"
check_host_tools

# Idempotence : rien à faire si Wine est déjà construit et installé
si [ -f "$OUT/libwine.so" ] && [ -d "$OUT/wine-x86_64/usr/lib/wine" ]; alors
    ok  "Wine $WINE_VERSION déjà construit — étape ignorée"
    sortie 0
fi

# Wine s'exécute DANS le rootfs glibc (via PRoot) : on ignore les compilateurs
# et options NDK (bionic) exportées par 00-env.sh, ainsi que PKG_CONFIG_PATH qui
# pointe vers les .pc ARM64 de $PREFIX (sinon configurer lierait les mauvaises
# bibliothèques).
XENV =(env -u CC -u CXX -u CFLAGS -u CXXFLAGS -u CPPFLAGS -u LDFLAGS \
      -u AR -u RANLIB -u PKG_CONFIG_PATH)

# --- 1. Outils hôtes ---------------------------------------------------------
# Côté PE : mingw-w64 est requis sans condition depuis Wine 5.3.
si ! commande -v x86_64-w64-mingw32-gcc >/dev/null 2>&1; alors
    log  "Installation du compilateur croisé PE (mingw-w64 x86_64)"
    sudo apt-get mise à jour \
        && sudo apt-get install -y gcc-mingw-w64-x86-64 \
        || die  "installez gcc-mingw-w64-x86-64 (compilateur PE requis depuis Wine 5.3)"
fi
# Bibliothèques natives du côté unix : X11 (pilote graphique winex11.drv),
# OpenGL (opengl32.dll via GLX), freetype + fontconfig (rendu des politiques),
# gnutls (HTTPS de wininet). Le rootfs devra fournir ces mêmes libs en x86_64.
si ! dpkg -s libx11-dev libfreetype-dev libfontconfig-dev libgnutls28-dev >/dev/null 2>&1; alors
    log  "Installation des bibliothèques natives (X11, OpenGL, freetype, gnutls)"
    sudo apt-get mise à jour \
        && sudo apt-get install -y \
            libx11-dev libxext-dev libxrender-dev libxrandr-dev libxi-dev \
            libxcursor-dev libxinerama-dev libxcomposite-dev libxxf86vm-dev \
            libxfixes-dev libgl-dev libfreetype-dev libfontconfig-dev libgnutls28-dev \
        || die  "installez libx11-dev libgl-dev libfreetype-dev libfontconfig-dev libgnutls28-dev"
fi

# --- 2. Sources ---------------------------------------------------------------
WINE_DIR = ""
pour _u dans \
    "https://dl.winehq.org/wine/source/11.0/wine-$WINE_VERSION.tar.xz" \
    "https://github.com/wine-mirror/wine/archive/refs/tags/wine-$WINE_VERSION.tar.gz" ; faire
    si  WINE_DIR = "$(fetch_tar " $_u ")" ; alors break; fin
terminé
[ -n "$WINE_DIR" ] || die  "sources Wine $WINE_VERSION : aucun miroir accessible"

# --- 3. Configurer -------------------------------------------------------------
journal  "Wine $WINE_VERSION — configure (unix natif x86_64 + PE mingw-w64)"
mkdir -p "$BUILD/wine"
# Construire hors-arbre (hors-arbre). Les pilotes absents du rootfs sont désactivés
# expliciter (audio, Vulkan, Wayland…) : ce qui n'est pas installé sur l'hôte
# serait de toute façon désactivée automatiquement par configure.
( cd "$BUILD/wine" \
  "${XENV[@]}" bash "$WINE_DIR/configure" --prefix=/usr \
    --enable-archs=x86_64 --disable-tests \
    --sans-alsa --sans-pulse --sans-cups --sans-gstreamer \
    --sans-vulkan --sans-sdl --sans-dbus --sans-oss4 \
    --sans-v4l2 --sans-opencl --sans-wayland ) \
    || { tail -n 30 "$BUILD/wine/config.log" 2>/dev/null; die  "configurer Wine" ; }

# --- 4. Compilation -----------------------------------------------------------
log  "Wine — compilation (-j$JOBS, tests désactivés)"
if ! "${XENV[@]}" make -C "$BUILD/wine" -j "$JOBS" > "$BUILD/wine.log" 2>&1; then
    grep -m20 -A3 -i 'error'  "$BUILD/wine.log" || tail -n 40 "$BUILD/wine.log"
    die  "compilation Wine — journal complet : $BUILD/wine.log"
fi

# --- 5. Installation (arbre DESTDIR, prêt pour le rootfs) ---------------------
log  "Wine — installation dans l'arbre rootfs"
rm -rf "$BUILD/wine-root"
"${XENV[@]}" make -C "$BUILD/wine" install DESTDIR = "$BUILD/wine-root" \
    >> "$BUILD/wine.log" 2>& 1 \
    || { tail -n 40 "$BUILD/wine.log" ; die  "installation de Wine (make install)" ; }

WINE_USR = "$BUILD/wine-root/usr"
[ -x "$WINE_USR/bin/wine" ] || die  "chargeur de vin introuvable dans l'arbre installé"

# Nettoyage des symboles : les .so unix avec le strip natif, les PE (.dll/.exe)
# avec le strip mingw (le strip GNU de l'hôte ne lit pas le format PE).
bûche  "Vin — strip de l'arbre"
trouver  "$WINE_USR/lib/wine" -name '*.so' -exec strip --strip-unneeded {} + 2>/dev/null || true
trouver  "$WINE_USR/lib/wine" \( -name '*.dll' -o -name '*.exe' \) \
    -exec x86_64-w64-mingw32-strip --strip-unneeded {} + 2>/dev/null || true
supprimer --strip-unneeded "$WINE_USR/bin/wine"  "$WINE_USR/bin/wineserver" 2>/dev/null || true

# --- 6. Artefacts ---------------------------------------------------------------
log  "Copie des artefacts Vin"
rm -rf "$OUT/wine-x86_64"
mkdir -p "$OUT/wine-x86_64"
cp -a "$WINE_USR"  "$OUT/wine-x86_64/usr"
# 7ᵉ binaire : le chargeur Wine (même convention que libbox64.so / libproot.so)
cp -f "$OUT/wine-x86_64/usr/bin/wine"  "$OUT/libwine.so"
supprimer --strip-unneeded "$OUT/libwine.so" 2>/dev/null || true
ok  "libwine.so ($(du -h " $OUT /libwine.so " | cut -f1))"
ok  "arbre rootfs : $OUT/wine-x86_64/usr ($(du -sh " $OUT /wine-x86_64 " | cut -f1))"
echo  "Astuce : recopiez $OUT/wine-x86_64/usr dans <rootfs>/usr (monté par PRoot,
guide p.11) puis lancez <rootfs>/usr/bin/wine sous Box64 — le chargeur seul
(libwine.so) ne suffit pas, il cherche ses dll dans ../lib/wine. Le rootfs
doit également fournir les libs x86_64 liées par Wine (libX11, libGL, libfreetype,
libfontconfig, libgnutls, libc — par exemple. apt install dans un rootfs Ubuntu)."
