#!/bin/sh

# abort if anything fails
set -e
# show commands
set -x

# compiler used for building, clang by default (as before)
cc_cmd="${CC:-clang}"

uname -a
for bin in make gcc clang ld ar ranlib windres; do which $bin || true; done
"$cc_cmd" --version

pkgname="tcl"
[ -z "$PKG_NAME" ] || pkgname="$PKG_NAME"
mode="$1"
[ -z "$mode" ] && mode="$BUILD_MODE" # use env var if empty
# target architecture of the compiler, e.g. x86_64, aarch64, arm64
arch="$("$cc_cmd" -dumpmachine | awk -F- '{print $1}')"
plat="$(uname -s)"
conf=
case "$(echo $plat | cut -d_ -f1)" in
    Linux)   plat=linux;  conf=unix/configure;;
    Darwin)  plat=macos;  conf=unix/configure;;
    MINGW64) plat=windows;conf=win/configure;;
esac

[ -z "$CC" ] || echo "Using CC=$CC"
[ -z "$CXX" ] || echo "Using CXX=$CXX"

# path of this script
scriptdir="$(cd "$(dirname "$0")" && pwd -P)"
# output dir
outdir="$scriptdir/$pkgname"
mkdir -p "$outdir"
# add debug symbols?
DBG_ARGS=
if [ "$mode" = "debug" ]; then
    DBG_ARGS=--enable-symbols
fi

sh "$conf" --prefix="$outdir" --enable-static --disable-shared --enable-64bit --with-pic $DBG_ARGS

make -j 4

make install
[ -z "$TAG_NAME" ] || ver="-$TAG_NAME"
tar Jcf "${pkgname}${ver}_${plat}_${arch}_${mode}.tar.xz" "$pkgname"
