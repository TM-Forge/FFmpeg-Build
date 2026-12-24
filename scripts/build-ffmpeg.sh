#!/usr/bin/env bash
# Build the pinned FFmpeg + libva + libdrm runtime release for TM-Forge apps.
set -euo pipefail

OUT_DIR="${1:-dist}"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
ROOT="${TMOS_BUILD_ROOT:-${RUNNER_TEMP:-/tmp}/tmforge-ffmpeg-build}"
JOBS="${JOBS:-$(nproc)}"

CONFIG_FILE="${BUILD_CONFIG:-$REPO_ROOT/ffmpeg-build.conf}"
if [[ -f "$CONFIG_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$CONFIG_FILE"
fi
FFMPEG_TAG="${FFMPEG_TAG:?FFMPEG_TAG is required in ffmpeg-build.conf}"
LIBDRM_VERSION="${LIBDRM_VERSION:-2.4.134}"
LIBDRM_TAG="${LIBDRM_TAG:-libdrm-$LIBDRM_VERSION}"
LIBVA_VERSION="${LIBVA_VERSION:?LIBVA_VERSION is required in ffmpeg-build.conf}"

log() { printf 'build-ffmpeg: %s\n' "$*" >&2; }
die() { printf 'build-ffmpeg: %s\n' "$*" >&2; exit 1; }

NINJA_BIN="${NINJA:-ninja}"
for tool in git make cc c++ meson "$NINJA_BIN" pkg-config; do
  command -v "$tool" >/dev/null || die "required build tool missing: $tool"
done

mkdir -p "$OUT_DIR"
OUT_DIR="$(cd -- "$OUT_DIR" && pwd)"
mkdir -p "$ROOT"

clone_tag() {
  local repo=$1 tag=$2 dest=$3
  if [[ ! -d "$dest/.git" ]]; then
    rm -rf -- "$dest"
    git config --global --add safe.directory '*' 2>/dev/null || true
    git clone --depth 1 --single-branch --branch "$tag" "$repo" "$dest"
  fi
  git -C "$dest" fetch --depth 1 origin "refs/tags/$tag" 2>/dev/null || true
  git -C "$dest" checkout --force --detach "$(git -C "$dest" rev-parse "refs/tags/$tag" 2>/dev/null || printf HEAD)"
}

# --- libdrm ------------------------------------------------------------------
LIBDRM_SRC="$ROOT/libdrm-src-$LIBDRM_VERSION"
LIBDRM_BUILD="$ROOT/libdrm-build-$LIBDRM_VERSION"
LIBDRM_STAGE="$ROOT/libdrm-stage-$LIBDRM_VERSION"
clone_tag https://gitlab.freedesktop.org/mesa/drm.git "$LIBDRM_TAG" "$LIBDRM_SRC"
log "building libdrm $LIBDRM_VERSION"
rm -rf -- "$LIBDRM_BUILD" "$LIBDRM_STAGE"
meson setup "$LIBDRM_BUILD" "$LIBDRM_SRC" \
  --prefix=/usr --libdir=lib64 --buildtype=release --wrap-mode=nodownload \
  -Dtests=false -Dinstall-test-programs=false -Dman-pages=disabled \
  -Dvalgrind=disabled -Dcairo-tests=disabled -Dudev=false \
  -Damdgpu=enabled -Dradeon=enabled -Dintel=disabled -Dnouveau=disabled \
  -Dvmwgfx=disabled -Domap=disabled -Dexynos=disabled -Dfreedreno=disabled \
  -Dtegra=disabled -Dvc4=disabled -Detnaviv=disabled
"$NINJA_BIN" -C "$LIBDRM_BUILD" -j"$JOBS"
DESTDIR="$LIBDRM_STAGE" meson install -C "$LIBDRM_BUILD"

LIBDRM_SDK="$ROOT/libdrm-sdk-$LIBDRM_VERSION"
rm -rf -- "$LIBDRM_SDK"
mkdir -p "$LIBDRM_SDK/usr/include" "$LIBDRM_SDK/usr/lib64/pkgconfig"
cp -a "$LIBDRM_STAGE/usr/include/." "$LIBDRM_SDK/usr/include/"
cp -a "$LIBDRM_STAGE/usr/lib64"/libdrm*.so* "$LIBDRM_SDK/usr/lib64/"
for pc in "$LIBDRM_STAGE"/usr/lib64/pkgconfig/*.pc; do
  [[ -e $pc ]] || continue
  base="$(basename "$pc")"
  cp -a "$pc" "$LIBDRM_SDK/usr/lib64/pkgconfig/$base"
  sed -i "s|^prefix=/usr$|prefix=$LIBDRM_SDK/usr|" "$LIBDRM_SDK/usr/lib64/pkgconfig/$base"
done

LIBDRM_PAYLOAD="$ROOT/libdrm-payload-$LIBDRM_VERSION"
rm -rf -- "$LIBDRM_PAYLOAD"
mkdir -p "$LIBDRM_PAYLOAD/usr/lib64"
cp -a "$LIBDRM_STAGE/usr/lib64"/libdrm*.so* "$LIBDRM_PAYLOAD/usr/lib64/"

# --- libva (DRM only) --------------------------------------------------------
LIBVA_SRC="$ROOT/libva-src-$LIBVA_VERSION"
LIBVA_BUILD="$ROOT/libva-build-$LIBVA_VERSION"
LIBVA_STAGE="$ROOT/libva-stage-$LIBVA_VERSION"
clone_tag https://github.com/intel/libva.git "$LIBVA_VERSION" "$LIBVA_SRC"
LIBVA_COMMIT="$(git -C "$LIBVA_SRC" rev-parse HEAD)"
log "building libva $LIBVA_VERSION"
rm -rf -- "$LIBVA_BUILD" "$LIBVA_STAGE"
PKG_CONFIG_PATH="$LIBDRM_SDK/usr/lib64/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}" \
  meson setup "$LIBVA_BUILD" "$LIBVA_SRC" \
  --prefix=/usr --libdir=lib64 --buildtype=release --wrap-mode=nodownload \
  -Ddisable_drm=false -Dwith_x11=no -Dwith_glx=no -Dwith_wayland=no -Dwith_win32=no \
  -Denable_docs=false
"$NINJA_BIN" -C "$LIBVA_BUILD" -j"$JOBS"
DESTDIR="$LIBVA_STAGE" meson install -C "$LIBVA_BUILD"

LIBVA_PAYLOAD="$ROOT/libva-payload-$LIBVA_VERSION"
rm -rf -- "$LIBVA_PAYLOAD"
mkdir -p "$LIBVA_PAYLOAD/usr/lib64"
for library in libva.so.2 libva-drm.so.2; do
  compgen -G "$LIBVA_STAGE/usr/lib64/$library*" >/dev/null || die "libva build is missing $library"
  for item in "$LIBVA_STAGE/usr/lib64/$library"*; do
    [[ -e $item || -L $item ]] && cp -a -- "$item" "$LIBVA_PAYLOAD/usr/lib64/"
  done
done
cp -a "$LIBDRM_PAYLOAD/usr/lib64"/libdrm*.so* "$LIBVA_PAYLOAD/usr/lib64/"

LIBVA_SDK="$ROOT/libva-sdk-$LIBVA_VERSION"
rm -rf -- "$LIBVA_SDK"
mkdir -p "$LIBVA_SDK/usr/include" "$LIBVA_SDK/usr/lib64/pkgconfig"
cp -a "$LIBVA_STAGE/usr/include/va" "$LIBVA_SDK/usr/include/"
cp -a "$LIBVA_STAGE/usr/lib64/libva.so"* "$LIBVA_SDK/usr/lib64/"
cp -a "$LIBVA_STAGE/usr/lib64/libva-drm.so"* "$LIBVA_SDK/usr/lib64/"
for pc in libva.pc libva-drm.pc; do
  cp -a "$LIBVA_STAGE/usr/lib64/pkgconfig/$pc" "$LIBVA_SDK/usr/lib64/pkgconfig/$pc"
  sed -i "s|^prefix=/usr$|prefix=$LIBVA_SDK/usr|" "$LIBVA_SDK/usr/lib64/pkgconfig/$pc"
done

# --- FFmpeg ------------------------------------------------------------------
FFMPEG_SRC="$ROOT/ffmpeg-src-$FFMPEG_TAG"
FFMPEG_PAYLOAD="$ROOT/ffmpeg-payload-$FFMPEG_TAG"
clone_tag https://github.com/FFmpeg/FFmpeg.git "$FFMPEG_TAG" "$FFMPEG_SRC"
FFMPEG_COMMIT="$(git -C "$FFMPEG_SRC" rev-parse HEAD)"
log "building FFmpeg $FFMPEG_TAG"
rm -rf -- "$FFMPEG_PAYLOAD"
mkdir -p "$FFMPEG_PAYLOAD"
FFMPEG_CONFIG=(
  --prefix=/usr --libdir=/usr/lib64 --shlibdir=/usr/lib64
  --disable-static --enable-shared --disable-debug --disable-doc --disable-autodetect
  --enable-gpl --enable-version3 --enable-openssl --enable-libdrm --enable-vaapi
  --enable-decoder=h264 --enable-hwaccel=h264_vaapi --enable-encoder=h264_vaapi --enable-sdl2
  --enable-libfreetype --enable-libharfbuzz --enable-zlib --enable-libmp3lame
)
(
  cd "$FFMPEG_SRC"
  PKG_CONFIG_PATH="$LIBVA_SDK/usr/lib64/pkgconfig:$LIBDRM_SDK/usr/lib64/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}" \
    ./configure "${FFMPEG_CONFIG[@]}"
  make -j"$JOBS"
  make DESTDIR="$FFMPEG_PAYLOAD" install
)

FFMPEG_SDK="$ROOT/ffmpeg-sdk-$FFMPEG_TAG"
rm -rf -- "$FFMPEG_SDK"
mkdir -p "$FFMPEG_SDK/usr/include" "$FFMPEG_SDK/usr/lib64/pkgconfig"
cp -a "$FFMPEG_PAYLOAD/usr/include/." "$FFMPEG_SDK/usr/include/"
cp -a "$FFMPEG_PAYLOAD/usr/lib64/pkgconfig/." "$FFMPEG_SDK/usr/lib64/pkgconfig/"
find "$FFMPEG_PAYLOAD/usr/lib64" -maxdepth 1 \( -type f -o -type l \) -name '*.so*' \
  -exec cp -a -t "$FFMPEG_SDK/usr/lib64/" -- {} +
printf 'FFmpeg tag: %s\nFFmpeg commit: %s\n' "$FFMPEG_TAG" "$FFMPEG_COMMIT" >"$FFMPEG_SDK/VERSION"

# --- package release archive -------------------------------------------------
NAME="ffmpeg-linux-x64-$FFMPEG_TAG"
PKG="$OUT_DIR/$NAME"
rm -rf -- "$PKG"
mkdir -p "$PKG/sdk/usr/lib64/pkgconfig" "$PKG/sdk/usr/include" "$PKG/bin" \
  "$PKG/libva/lib64" "$PKG/libva/share/tmos"
cp -a "$FFMPEG_SDK/." "$PKG/sdk/"
for tool in ffmpeg ffprobe ffplay; do
  [[ -x "$FFMPEG_PAYLOAD/usr/bin/$tool" ]] || die "FFmpeg build is missing $tool"
  cp -a "$FFMPEG_PAYLOAD/usr/bin/$tool" "$PKG/bin/$tool"
done
for library in "$LIBVA_PAYLOAD/usr/lib64"/libva.so* "$LIBVA_PAYLOAD/usr/lib64"/libva-drm.so* \
  "$LIBVA_PAYLOAD/usr/lib64"/libdrm*.so*; do
  [[ -e $library || -L $library ]] || continue
  cp -a -- "$library" "$PKG/libva/lib64/"
done
printf '{"version":"%s","tag":"%s","commit":"%s","drm":true,"x11":false,"glx":false,"wayland":false,"fingerprint":"github-actions"}\n' \
  "$LIBVA_VERSION" "$LIBVA_VERSION" "$LIBVA_COMMIT" >"$PKG/libva/share/tmos/libva-build-manifest.json"

tar -C "$OUT_DIR" -czf "$OUT_DIR/$NAME.tar.gz" "$NAME"
( cd "$OUT_DIR" && sha256sum "$NAME.tar.gz" > "$NAME.tar.gz.sha256" )
log "packed $OUT_DIR/$NAME.tar.gz"
