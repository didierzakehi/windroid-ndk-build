#!/usr/bin/env bash
# =============================================================================
# 00-env.sh — Environnement commun de cross-compilation WinDroid (ARM64)
# Sourcing obligatoire au début de chaque script build-*.sh :
#     source "$(dirname "$0")/00-env.sh"
# Toutes les variables sont surchargeables par variable d'environnement.
# =============================================================================
set -euo pipefail

# --- Paramètres cible --------------------------------------------------------
API="${WIN_DROID_API:-24}"                      # minSdk de WinDroid (guide p.9)
TARGET="aarch64-linux-android${API}"
ABI="arm64-v8a"

# --- Détection du NDK --------------------------------------------------------
find_ndk() {
    if [ -n "${ANDROID_NDK_HOME:-}" ] && [ -d "$ANDROID_NDK_HOME/toolchains/llvm" ]; then
        echo "$ANDROID_NDK_HOME"; return 0
    fi
    local cand newest="" d
    for d in "$HOME"/Android/Sdk/ndk/* "$HOME"/Android/ndk/* /opt/android-ndk* /opt/ndk*; do
        [ -d "$d/toolchains/llvm" ] || continue
        newest="$d"   # la boucle globe dans l'ordre, garde la dernière version
    done
    [ -n "$newest" ] && { echo "$newest"; return 0; }
    return 1
}

if ! NDK_DIR="$(find_ndk)"; then
    echo "ERREUR : Android NDK introuvable."
    echo "  -> export ANDROID_NDK_HOME=\$HOME/Android/Sdk/ndk/27.x.x   (NDK r27+ recommandé, guide p.9)"
    exit 1
fi
export ANDROID_NDK_HOME="$NDK_DIR"
# OpenSSL 3.3.7 (Configure android-arm64) lit ANDROID_NDK_ROOT / ANDROID_NDK :
export ANDROID_NDK_ROOT="$ANDROID_NDK_HOME"
export ANDROID_NDK="$ANDROID_NDK_HOME"

# --- Toolchain ---------------------------------------------------------------
PREBUILT="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64"
[ -d "$PREBUILT" ] || PREBUILT="$(echo "$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/* | awk '{print $1}')"
BIN="$PREBUILT/bin"
CLANG="$BIN/${TARGET}-clang"
[ -x "$CLANG" ] || { echo "ERREUR : $CLANG absent (mauvaise API ?)."; exit 1; }

export CC="$CLANG"
export CXX="$BIN/${TARGET}-clang++"
export AR="$BIN/llvm-ar"
export RANLIB="$BIN/llvm-ranlib"
export STRIP="$BIN/llvm-strip"
export READELF="$BIN/llvm-readelf"

# Executables PIE + alignement 16 Ko (exigé à partir de l'API 35, guide p.12)
export CFLAGS="-O2 -fPIC -ffunction-sections -fdata-sections -D_FILE_OFFSET_BITS=64"
export CXXFLAGS="$CFLAGS"
export LDFLAGS="-Wl,--gc-sections -Wl,-z,max-page-size=16384"

# --- Répertoires de travail --------------------------------------------------
export PREFIX="${WIN_DROID_PREFIX:-$HOME/arm64-deps}"        # sysroot de dépendances (guide p.10)
export SRC="${WIN_DROID_SRC:-$HOME/windroid-ndk/src}"        # sources téléchargées
export BUILD="${WIN_DROID_BUILD:-$HOME/windroid-ndk/build}"  # répertoires de build
export OUT="${WIN_DROID_OUT:-$HOME/windroid-ndk/out}"        # futur contenu de jniLibs/arm64-v8a
export JOBS="${JOBS:-$(nproc)}"

export PATH="$BIN:$PREFIX/bin:$PATH"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
mkdir -p "$PREFIX/lib" "$PREFIX/include" "$SRC" "$BUILD" "$OUT"

# --- Versions (surchargeables) — vérifiées le 20/12/2026 ----------------------
QEMU_VERSION="${QEMU_VERSION:-9.2.0}"          # download.qemu.org/qemu-$QEMU_VERSION.tar.xz
OPENSSL_TAG="${OPENSSL_TAG:-openssl-3.3.7}"
LIBFFI_VERSION="${LIBFFI_VERSION:-3.4.6}"
LIBICONV_VERSION="${LIBICONV_VERSION:-1.17}"
ZLIB_TAG="${ZLIB_TAG:-v1.3.1}"
PCRE2_TAG="${PCRE2_TAG:-pcre2-10.46}"
GLIB_TAG="${GLIB_TAG:-2.88.4}"                 # série stable 2.88.x
PIXMAN_TAG="${PIXMAN_TAG:-pixman-0.44.2}"
LIBSLIRP_TAG="${LIBSLIRP_TAG:-v4.9.8}"
JSONGLIB_TAG="${JSONGLIB_TAG:-1.10.8}"         # miroir GitHub GNOME/json-glib
GMP_VERSION="${GMP_VERSION:-6.3.0}"            # gmplib.org/download/gmp
LIBTASN1_VERSION="${LIBTASN1_VERSION:-4.19.0}" # exigée sans condition par swtpm 0.10
LIBTPMS_TAG="${LIBTPMS_TAG:-v0.10.0}"
SWTPM_TAG="${SWTPM_TAG:-v0.10.0}"
PROOT_REF="${PROOT_REF:-master}"
TALLOC_VERSION="${TALLOC_VERSION:-2.4.2}"
BOX64_REF="${BOX64_REF:-v0.3.8}"
FREERDP_TAG="${FREERDP_TAG:-2.11.7}"
WINE_VERSION="${WINE_VERSION:-11.0}"           # stable du 14/01/2026 (dl.winehq.org ; 12.0 encore en RC)

# --- Aides (toutes sur STDERR : fetch_tar retourne son chemin sur STDOUT) -----
log()  { printf '\n\033[1;36m== %s\033[0m\n' "$*" >&2; }
ok()   { printf '\033[1;32m   OK :\033[0m %s\n' "$*" >&2; }
warn() { printf '\033[1;33m   ATTENTION :\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m   ERREUR :\033[0m %s\n' "$*" >&2; exit 1; }

# clone_ref <url> <dir-de-destination> <tag-ou-branche>
# Repli automatique sur la branche par défaut si le tag est introuvable.
clone_ref() {
    local url="$1" dir="$2" ref="$3"
    [ -d "$dir/.git" ] && { ok "$dir déjà présent"; return 0; }
    mkdir -p "$SRC"
    # --recurse-submodules : pcre2-JIT embarque sljit en submodule
    if [ "$ref" != "master" ] && [ "$ref" != "main" ]; then
        git clone --depth 1 --branch "$ref" --recurse-submodules "$url" "$dir" 2>/dev/null && return 0
        warn "référence '$ref' introuvable sur $url → branche par défaut"
    fi
    git clone --depth 1 --recurse-submodules "$url" "$dir"
}

# fetch_tar <url>  → affiche le répertoire extrait
# Le nom du dossier extrait varie selon la source (codeload GitHub nomme
# <repo>-<tag>, p. ex. zlib-1.3.1 pour le tag v1.3.1) : on le détecte donc
# automatiquement au lieu de le déduire du nom du fichier.
fetch_tar() {
    local url="$1"
    local name; name="$(basename "$url")"
    local base; base="${name%.tar.xz}"; base="${base%.tar.gz}"; base="${base%.tgz}"
    local dir="$SRC/$base"
    if [ ! -d "$dir" ]; then
        log "Téléchargement $url"
        mkdir -p "$SRC"
        curl -fL "$url" -o "$SRC/$name"
        local before after newentries top
        before="$(ls -1 "$SRC" 2>/dev/null || true)"
        case "$name" in
            *.tar.xz) tar -xJf "$SRC/$name" -C "$SRC" ;;
            *)        tar -xzf "$SRC/$name" -C "$SRC" ;;
        esac
        rm -f "$SRC/$name"
        after="$(ls -1 "$SRC" 2>/dev/null || true)"
        newentries="$(comm -13 <(echo "$before") <(echo "$after") | wc -l)"
        if [ "$newentries" -eq 1 ] && [ ! -d "$dir" ]; then
            top="$(comm -13 <(echo "$before") <(echo "$after"))"
            mv "$SRC/$top" "$dir"
        fi
    fi
    [ -d "$dir" ] || die "archive $url : répertoire $dir introuvable après extraction"
    echo "$dir"
}

# Vérification des outils hôtes requis
check_host_tools() {
    local missing=()
    local t
    for t in git curl file unzip make cmake meson ninja pkg-config python3 \
             autoconf automake libtoolize; do
        command -v "$t" >/dev/null 2>&1 || missing+=("$t")
    done
    if [ "${#missing[@]}" -gt 0 ]; then
        die "outils manquants : ${missing[*]}
        → sudo apt install -y build-essential git curl unzip file python3 python3-pip python3-venv \\
             meson ninja-build cmake pkg-config autoconf automake libtool autoconf-archive gettext flex bison"
    fi
}
