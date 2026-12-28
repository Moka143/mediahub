#!/usr/bin/env bash
# Builds the Windows playback library, libmpv-2.dll, from pinned sources.
#
#   tool/libmpv/build.sh [work-dir]        # default: build/libmpv
#
# Cross-compiles on macOS, in about ten minutes. x86-64 Linux is prepared for
# but has not been tried. Everything it needs beyond
# a C compiler, git, curl, make and python3 is put in the work folder, and
# nothing is installed.
#
# The path of the work folder ends up in the file, so build one that will be
# published outside your home folder: tool/libmpv/build.sh /tmp/libmpv. Two
# builds are not byte for byte the same; the hash in windows/CMakeLists.txt is
# of the one file that was tested.
#
# Why our own: the file media_kit ships is built with a list of allowed
# decoders that leaves out PGS (Blu-ray subtitles) and TrueHD. Those subtitles
# showed nothing and those soundtracks were silent. media_kit's newer file has
# both decoders but is built without OpenGL, which is the only way
# media_kit_video can draw with the GPU.
#
# So this is the same mpv commit as media_kit_libs_windows_video 1.0.11, and
# FFmpeg with the same list of formats plus the missing decoders. Left out is
# what the app never reaches: mpv's own windows and their shader compilers,
# scripting, archives, capture devices, JPEG XL, Intel QSV (Windows' own
# D3D11 decoding covers those GPUs), zimg and soxr (FFmpeg's scaler and
# resampler do that work).
#
# Licence: LGPL v3 or later, as the file it replaces — FFmpeg with
# --disable-gpl --disable-nonfree, mpv with -Dgpl=false. This script and the
# sources it names are the corresponding source.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
work="${1:-$root/build/libmpv}"
mkdir -p "$work"
work="$(cd "$work" && pwd)"

dl="$work/downloads"
src="$work/src"
out="$work/out"
tools="$work/tools"
prefix="$work/prefix"
target=x86_64-w64-mingw32
jobs="$(getconf _NPROCESSORS_ONLN)"
mkdir -p "$dl" "$src" "$out" "$tools" "$prefix/lib/pkgconfig"

mpv_commit=652a1dd90711839acdccc08004056d25514ef2d8

# name | sha256 | url
sources="
zlib|38ef96b8dfe510d42707d9c781877914792541133e1870841463bfa73f883e32|https://github.com/madler/zlib/releases/download/v1.3.1/zlib-1.3.1.tar.xz
libiconv|8f74213b56238c85a50a5329f77e06198771e70dd9a739779f4c02f65d971313|https://ftp.gnu.org/pub/gnu/libiconv/libiconv-1.17.tar.gz
mbedtls|bc54b818e87f49c0b3281dd85d24adaede0e63b4e822e3fbd49c005a38b9595b|https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-3.6.8/mbedtls-3.6.8.tar.bz2
dav1d|401813f1f89fa8fd4295805aa5284d9aed9bc7fc1fdbe554af4292f64cbabe21|https://downloads.videolan.org/pub/videolan/dav1d/1.5.1/dav1d-1.5.1.tar.xz
libxml2|a2c9ae7b770da34860050c309f903221c67830c86e4a7e760692b803df95143a|https://download.gnome.org/sources/libxml2/2.13/libxml2-2.13.9.tar.xz
freetype|0550350666d427c74daeb85d5ac7bb353acba5f76956395995311a9c6f063289|https://downloads.sourceforge.net/project/freetype/freetype2/2.13.3/freetype-2.13.3.tar.xz
fribidi|1b1cde5b235d40479e91be2f0e88a309e3214c8ab470ec8a2744d82a5a9ea05c|https://github.com/fribidi/fribidi/releases/download/v1.0.16/fribidi-1.0.16.tar.xz
harfbuzz|480b6d25014169300669aa1fc39fb356c142d5028324ea52b3a27648b9beaad8|https://github.com/harfbuzz/harfbuzz/releases/download/10.4.0/harfbuzz-10.4.0.tar.xz
libass|78f1179b838d025e9c26e8fef33f8092f65611444ffa1bfc0cfac6a33511a05a|https://github.com/libass/libass/releases/download/0.17.4/libass-0.17.4.tar.xz
uchardet|e97a60cfc00a1c147a674b097bb1422abd9fa78a2d9ce3f3fdcc2e78a34ac5f0|https://www.freedesktop.org/software/uchardet/releases/uchardet-0.0.8.tar.xz
lcms2|d11af569e42a1baa1650d20ad61d12e41af4fead4aa7964a01f93b08b53ab074|https://github.com/mm2/Little-CMS/releases/download/lcms2.17/lcms2-2.17.tar.gz
ffnvcodec|62b30ab37e4e9be0d0c5b37b8fee4b094e38e570984d56e1135a6b6c2c164c9f|https://github.com/FFmpeg/nv-codec-headers/releases/download/n12.1.14.0/nv-codec-headers-12.1.14.0.tar.gz
angle|cc5911bb15d596fd5a2b362613ad35b7093b427117269a7359054a65746a5f9a|https://github.com/alexmercerind/flutter-windows-ANGLE-OpenGL-ES/releases/download/v1.0.1/ANGLE.7z
ffmpeg|bda602e66efa78163a8c6d3280b984f75e680d6fe4d521761fa8d72c816e2e08|https://ffmpeg.org/releases/ffmpeg-6.1.7.tar.xz
nasm|1412a1c760bbd05db026b6c0d1657affd6631cd0a63cddb6f73cc6d4aa616148|https://www.nasm.us/pub/nasm/releasebuilds/2.16.03/nasm-2.16.03.tar.xz
"
case "$(uname -s)" in
  Darwin) toolchain="llvm-mingw|2b2655975031b8af869c5d466cb890ba5becb8f6863f9fe7c7018b7022b14f8a|https://github.com/mstorsjo/llvm-mingw/releases/download/20231128/llvm-mingw-20231128-ucrt-macos-universal.tar.xz" ;;
  Linux)  toolchain="llvm-mingw|0f21ff3be90311092fe32e0e30878ef3ae9d9437b8d9ac25ef279e0d84e9bb8e|https://github.com/mstorsjo/llvm-mingw/releases/download/20231128/llvm-mingw-20231128-ucrt-ubuntu-20.04-x86_64.tar.xz" ;;
esac

say() { printf '\n== %s\n' "$*"; }

fetch() { # name|sha256|url -> unpacks into $src/name
  local name sha url file got part
  IFS='|' read -r name sha url <<<"$1"
  [ -d "$src/$name" ] && return
  file="$dl/$(basename "$url")"
  [ -f "$file" ] || curl -fsSL --retry 3 --connect-timeout 20 -o "$file" "$url"
  got="$(python3 -c 'import hashlib,sys;print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$file")"
  if [ "$got" != "$sha" ]; then
    echo "CHECKSUM MISMATCH for $file from $url: expected $sha, got $got" >&2
    return 1
  fi
  part="$(mktemp -d "$src/part.XXXXXX")"
  case "$file" in
    # bsdtar, which macOS has as tar, reads 7z; Linux needs 7z itself.
    *.7z) if command -v 7z >/dev/null; then 7z x -y -o"$part" "$file" >/dev/null
          else tar -xf "$file" -C "$part"; fi ;;
    *)    tar -xf "$file" -C "$part" --strip-components=1 ;;
  esac
  mv "$part" "$src/$name"
}

# once <name> <function>: run it in a folder of its own, keep its output in a
# log, and remember that it worked.
once() {
  local dir
  [ -f "$out/$1.done" ] && return
  dir="$(mktemp -d "$out/$1.XXXXXX")"
  # In the background because bash ignores `set -e` inside an `if`, and a step
  # that failed halfway would pass.
  (set -e; cd "$dir"; "$2") >"$out/$1.log" 2>&1 &
  if wait $!; then
    echo "$dir" >"$out/$1.done"
    echo "built $1"
  else
    echo "FAILED $1 — the end of $out/$1.log:" >&2
    tail -40 "$out/$1.log" >&2
    return 1
  fi
}

# all <name>...: build those side by side, two compile jobs each.
all() {
  local pids=() name pid failed=0
  for name in "$@"; do
    (jobs=2; once "$name" "build_$name") &
    pids+=($!)
  done
  for pid in "${pids[@]}"; do wait "$pid" || failed=1; done
  return $failed
}

say 'Sources'
while read -r line; do
  if [ -n "$line" ]; then fetch "$line"; fi
done <<<"$sources"
fetch "$toolchain"
if [ ! -f "$src/mpv/meson.build" ]; then
  # The commit hash is the checksum.
  git init -q "$src/mpv"
  git -C "$src/mpv" fetch -q --depth 1 https://github.com/mpv-player/mpv.git "$mpv_commit"
  git -C "$src/mpv" checkout -q FETCH_HEAD
fi

say 'Tools'
if [ ! -x "$tools/venv/bin/meson" ]; then
  python3 -m venv "$tools/venv"
  "$tools/venv/bin/pip" install -q --disable-pip-version-check \
    meson==1.6.1 ninja==1.11.1.3 cmake==3.31.6 pkgconf==2.3.0.post2
fi
build_nasm() {
  "$src/nasm/configure" --prefix="$tools/nasm"
  make -j"$jobs"
  make install
}
once nasm build_nasm
export PATH="$src/llvm-mingw/bin:$tools/nasm/bin:$tools/venv/bin:$PATH"

# Only our own packages may be found, never the build machine's.
cat >"$tools/pkg-config" <<EOF
#!/bin/sh
PKG_CONFIG_LIBDIR='$prefix/lib/pkgconfig' PKG_CONFIG_PATH= exec '$tools/venv/bin/pkgconf' --static "\$@"
EOF
chmod +x "$tools/pkg-config"
export PKG_CONFIG="$tools/pkg-config"

cat >"$tools/cross.ini" <<EOF
[binaries]
c = '$target-clang'
cpp = '$target-clang++'
ar = '$target-ar'
strip = '$target-strip'
windres = '$target-windres'
dlltool = '$target-dlltool'
nasm = 'nasm'
pkg-config = '$tools/pkg-config'
[built-in options]
c_args = ['-I$prefix/include']
cpp_args = ['-I$prefix/include']
c_link_args = ['-L$prefix/lib', '-static']
cpp_link_args = ['-L$prefix/lib', '-static']
[host_machine]
system = 'windows'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'
EOF

auto() { # autotools: source, then configure options
  local dir="$1"; shift
  CC=$target-clang CXX=$target-clang++ AR=$target-ar RANLIB=$target-ranlib \
  CPPFLAGS="-I$prefix/include" LDFLAGS="-L$prefix/lib" \
    "$src/$dir/configure" --host=$target --prefix="$prefix" \
    --enable-static --disable-shared "$@"
  make -j"$jobs"
  make install
}
mes() { # meson
  local dir="$1"; shift
  meson setup . "$src/$dir" --cross-file "$tools/cross.ini" --prefix "$prefix" \
    --libdir lib --buildtype release --default-library static "$@"
  ninja -j"$jobs"
  ninja install
}
cmk() { # cmake
  local dir="$1"; shift
  cmake "$src/$dir" -G Ninja -DCMAKE_SYSTEM_NAME=Windows \
    -DCMAKE_SYSTEM_PROCESSOR=x86_64 -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_COMPILER=$target-clang -DCMAKE_CXX_COMPILER=$target-clang++ \
    -DCMAKE_RC_COMPILER=$target-windres -DCMAKE_FIND_ROOT_PATH="$prefix" \
    -DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER \
    -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY \
    -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY \
    -DCMAKE_INSTALL_PREFIX="$prefix" -DCMAKE_INSTALL_LIBDIR=lib \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DBUILD_SHARED_LIBS=OFF "$@"
  ninja -j"$jobs"
  ninja install
}

build_zlib() {
  cp -R "$src/zlib/." .
  make -f win32/Makefile.gcc PREFIX=$target- CC=$target-clang -j"$jobs" libz.a
  make -f win32/Makefile.gcc PREFIX=$target- install SHARED_MODE=0 \
    BINARY_PATH="$prefix/bin" INCLUDE_PATH="$prefix/include" \
    LIBRARY_PATH="$prefix/lib"
}
build_libiconv() { auto libiconv --disable-nls --enable-extra-encodings; }
build_mbedtls() {
  cmk mbedtls -DENABLE_TESTING=OFF -DENABLE_PROGRAMS=OFF \
    -DMBEDTLS_FATAL_WARNINGS=OFF -DGEN_FILES=OFF
}
build_dav1d() { mes dav1d -Denable_tools=false -Denable_tests=false; }
build_libxml2() {
  cmk libxml2 -DLIBXML2_WITH_ICONV=OFF -DLIBXML2_WITH_LZMA=OFF \
    -DLIBXML2_WITH_PYTHON=OFF -DLIBXML2_WITH_ZLIB=OFF \
    -DLIBXML2_WITH_PROGRAMS=OFF -DLIBXML2_WITH_TESTS=OFF
}
build_fribidi() { mes fribidi -Ddocs=false -Dtests=false -Dbin=false; }
build_uchardet() { cmk uchardet -DBUILD_BINARY=OFF -DBUILD_STATIC=ON; }
build_lcms2() { mes lcms2; }
build_freetype() {
  mes freetype -Dharfbuzz=disabled -Dbrotli=disabled -Dbzip2=disabled \
    -Dpng=disabled -Dzlib=system
}
build_harfbuzz() {
  mes harfbuzz -Dfreetype=enabled -Dglib=disabled -Dgobject=disabled \
    -Dcairo=disabled -Dicu=disabled -Dtests=disabled -Ddocs=disabled \
    -Dutilities=disabled
}
build_libass() {
  auto libass --disable-fontconfig --disable-libunibreak --enable-directwrite
}

say 'Libraries'
make -s -C "$src/ffnvcodec" PREFIX="$prefix" install >/dev/null
mkdir -p "$prefix/include"
cp -R "$src/angle/include/EGL" "$src/angle/include/KHR" "$prefix/include/"
all zlib libiconv mbedtls dav1d
all libxml2 fribidi uchardet lcms2
once freetype build_freetype
once harfbuzz build_harfbuzz
once libass build_libass

on() { # on decoder a b -> --enable-decoder=a, --enable-decoder=b
  local kind="$1" x; shift
  for x in "$@"; do printf -- '--enable-%s=%s\n' "$kind" "$x"; done
}

build_ffmpeg() {
  local decoders=(
    # Added: what the file being replaced could not play.
    pgssub truehd mlp
    # As it had them.
    flv h263 h263i h263p 'h264*' mpeg1video 'mpeg2*' 'mpeg4*' vp6 vp6a vp6f
    'vp8*' 'vp9*' 'hevc*' 'av1*' libdav1d theora 'msmpeg*' 'mjpeg*' 'wmv*'
    'aac*' ac3 alac als ape 'atrac*' eac3 flac 'gsm*' 'mp1*' 'mp2*' 'mp3*'
    'mpc*' opus 'ra*' ralf shorten tak tta vorbis wavpack 'wma*' 'pcm*' 'dsd*'
    dca ssa ass dvbsub dvdsub srt stl subrip subviewer subviewer1 text vplayer
    webvtt movtext ljpeg jpegls jpeg2000 png gif bmp tiff webp
  )
  local demuxers=(
    concat data flv hls latm live_flv loas m4v mov mpegps mpegts mpegvideo hevc
    rtsp mpeg4 'mjpeg*' avi av1 matroska dash webm_dash_manifest aac ac3 aiff
    ape asf au flac mp3 'mpc*' ogg 'pcm*' rm shorten tak tta wav wv xwma dsf
    truehd dts dtshd ass srt stl webvtt subviewer subviewer1 vplayer
  )
  local parsers=(
    mlp # Added: TrueHD needs it.
    h263 h264 hevc mpeg4 mpeg4video mpegvideo 'aac*' ac3 cook flac gsm
    mpegaudio tak vorbis dca
  )
  local protocols=(
    async cache crypto data ffrtmphttp file ftp hls http httpproxy https pipe
    rtmp rtmps rtmpt rtmpts rtp subfile tcp tls srt
  )
  local opts=() o
  while read -r o; do opts+=("$o"); done < <(
    on decoder "${decoders[@]}"
    on demuxer "${demuxers[@]}"
    on parser "${parsers[@]}"
    on protocol "${protocols[@]}"
    on filter overlay equalizer
  )
  "$src/ffmpeg/configure" --cross-prefix=$target- --cc=$target-clang \
    --cxx=$target-clang++ --prefix="$prefix" --arch=x86_64 --target-os=mingw32 \
    --pkg-config="$tools/pkg-config" --pkg-config-flags=--static \
    --enable-cross-compile --disable-gpl --disable-nonfree --enable-version3 \
    --enable-static --disable-shared --disable-autodetect --enable-small \
    --enable-runtime-cpudetect --disable-doc --disable-programs --disable-gray \
    --disable-swscale-alpha --disable-avdevice --disable-postproc \
    --disable-muxers --disable-encoders --disable-decoders --disable-demuxers \
    --disable-parsers --disable-protocols --disable-filters --enable-bsfs \
    --disable-bsf=mjpeg2jpeg --disable-bsf=mjpega_dump_header \
    --disable-bsf=mov2textsub --disable-bsf=text2movsub --disable-bsf=eac3_core \
    --enable-hwaccels --enable-d3d11va --enable-dxva2 --enable-ffnvcodec \
    --enable-nvdec --enable-cuvid --enable-network --enable-mbedtls \
    --enable-libdav1d --enable-libxml2 --enable-zlib \
    --extra-cflags="-I$prefix/include" --extra-ldflags="-L$prefix/lib" \
    --extra-libs='-lbcrypt -lws2_32' \
    "${opts[@]}"
  make -j"$jobs"
  make install
}
say 'FFmpeg'
once ffmpeg build_ffmpeg

build_mpv() {
  # -liconv: meson only looks for iconv in the compiler's own folders.
  meson setup . "$src/mpv" --cross-file "$tools/cross.ini" --prefix "$prefix" \
    -Dc_link_args="-L$prefix/lib -static -liconv" \
    --libdir lib --buildtype release --default-library shared --prefer-static \
    -Db_ndebug=true -Dgpl=false -Dlibmpv=true -Dcplayer=false -Dtests=false \
    -Dbuild-date=false -Dmanpage-build=disabled -Dcplugins=disabled \
    -Dlua=disabled -Djavascript=disabled -Dlibarchive=disabled \
    -Dlibavdevice=disabled -Dlibplacebo=disabled -Dvulkan=disabled \
    -Dshaderc=disabled -Dspirv-cross=disabled -Dd3d11=disabled \
    -Dzimg=disabled -Djpeg=disabled \
    -Dgl=enabled -Dgl-win32=enabled -Degl-angle=enabled \
    -Degl-angle-win32=enabled -Dd3d-hwaccel=enabled -Dd3d9-hwaccel=enabled \
    -Dgl-dxinterop-d3d9=enabled -Dcuda-hwaccel=enabled -Dcuda-interop=enabled \
    -Dwasapi=enabled -Diconv=enabled -Duchardet=enabled -Dlcms2=enabled \
    -Dzlib=enabled
  ninja -j"$jobs"
}
say 'mpv'
once mpv build_mpv

$target-strip -s -o "$work/libmpv-2.dll" "$(cat "$out/mpv.done")/libmpv-2.dll"
say "$work/libmpv-2.dll"
