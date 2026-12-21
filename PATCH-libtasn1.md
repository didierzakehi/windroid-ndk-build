# PATCH — libtasn1 pour swtpm 0.10 (à appliquer sur votre dépôt GitHub)

## Pourquoi
swtpm v0.10.0 exige libtasn1 **sans condition** : sa ligne 175 de `configure.ac`
fait `pkg-config --libs libtasn1` avant même de regarder les options
`--without-gnutls` (le bloc de sélection du backend crypto est déjà réglé sur
openssl par défaut). Aucun flag configure ne désactive ce test.
- Le runner Ubuntu n'a pas de libtasn1-devel → échec « Is libtasn1-devel installed? ».
- Ma sandbox locale en avait une (côté hôte) → divergence d'où la validation passée.
- Solution propre : compiler libtasn1 (petite, sans dépendance) dans build-deps.sh.

## 1) build-deps.sh — insérer AVANT la ligne `log "Terminé. Contenu de $PREFIX/lib :"`

```bash
# --- 12. libtasn1 (statique — exigée sans condition par swtpm 0.10) -----------
if [ ! -f "$PREFIX/lib/pkgconfig/libtasn1.pc" ]; then
    log "libtasn1 (4.19.0)"
    TASN1_DIR=""
    for _u in \
        "https://ftp.gnu.org/gnu/libtasn1/libtasn1-4.19.0.tar.gz" \
        "https://mirror.csclub.uwaterloo.ca/gnu/libtasn1/libtasn1-4.19.0.tar.gz" \
        "https://ftpmirror.gnu.org/libtasn1/libtasn1-4.19.0.tar.gz"; do
        if TASN1_DIR="$(fetch_tar "$_u")"; then break; fi
    done
    [ -n "$TASN1_DIR" ] || die "libtasn1 : aucun miroir accessible"
    ( cd "$TASN1_DIR"
      [ -f ./configure ] || autoreconf -fi
      ./configure --host="$TARGET" --prefix="$PREFIX" \
          --disable-shared --enable-static --disable-doc \
          CFLAGS="$CFLAGS" CPPFLAGS="-I$PREFIX/include" \
          LDFLAGS="-L$PREFIX/lib $LDFLAGS" ) || die "configure libtasn1"
    make -C "$TASN1_DIR" -j"$JOBS" install || die "build/install libtasn1"
    ok "libtasn1 installée"
else ok "libtasn1 déjà installée"; fi
```

(ftp.gnu.org est l'emplacement canonique des paquets GNU ; les deux autres sont
des miroirs standard — même motif que la section libiconv du script.)

## 2) build-swtpm.sh — ajouter UNE ligne, juste avant le bloc `( cd "$SWTPM_DIR" ...`

```bash
# pkg-config doit voir nos .pc ARM64 (libtasn1, libcrypto) : swtpm 0.10
# interroge pkg-config en dur pour libtasn1
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
```

Sans elle, configure trouve `-lcrypto` via LDFLAGS mais `pkg-config --libs
libcrypto` renverrait vide, et libtasn1 resterait introuvable.

## 3) Relance
Commit des 2 fichiers modifiés → **Actions → Run workflow**.
Étapes idempotentes : les 19 libs déjà présentes sont détectées « déjà installée »,
seule libtasn1 (~1 min) se compile, puis swtpm doit aller au bout.
