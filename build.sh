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
# absolute path, so that the build refers to its source and library
# directories by absolute paths (tests change the working directory)
sh "$scriptdir/$conf" --prefix="$outdir" --enable-static --disable-shared --enable-64bit --with-pic $DBG_ARGS

# Guard against a misconfigured build: when configure test programs fail
# to compile (e.g. with newer compilers), configure wrongly replaces C library
# functions by the implementations in compat/ (compat/strtod.c loses precision).
# None of them is needed on current Linux and macOS systems.
# Set TCL_ALLOW_COMPAT=1 to skip this check on exotic platforms.
if [ "$plat" != windows ] && [ -z "$TCL_ALLOW_COMPAT" ]; then
    compat="$(sed -n 's/^COMPAT_OBJS[[:space:]]*=[[:space:]]*//p' Makefile)"
    if [ -n "$compat" ] || grep -q 'strtod=fixstrtod' Makefile; then
        echo "ERROR: configure selected compat replacements: '$compat'" \
             "$(grep -o 'strtod=fixstrtod' Makefile)"
        echo "This indicates failed configure tests, see config.log."
        exit 1
    fi
fi

# configuration only (e.g. 'sh build.sh release cfgonly'): stop here
[ "$2" != cfgonly ] || exit 0

# Additional warning flags for compiling only, e.g.
# TCL_EXTRA_WARNINGS=-Werror=old-style-definition; they are appended to
# CFLAGS_WARNING at make time instead of CFLAGS, because configure would apply
# them to its test programs too (-Werror makes those fail and leads to a
# misconfigured build).
if [ -n "$TCL_EXTRA_WARNINGS" ]; then
    warnflags="$(sed -n 's/^CFLAGS_WARNING[[:space:]]*=[[:space:]]*//p' Makefile)"
    set -- CFLAGS_WARNING="$warnflags $TCL_EXTRA_WARNINGS"
else
    set --
fi

make -j 4 "$@"

make install "$@"

# Files of the source tree that are needed to build Tk (and other extensions)
# against this package but are not installed: Tcl's private headers (Tk
# includes tclInt.h), the script library (Tk's tests use
# $TCL_SRC_DIR/library), files used by Tk's Makefiles and the tools used by
# Tk's maintainer targets ($TCL_SRC_DIR/tools). They keep their relative
# paths, because Tk 8.4 expects the layout of the source tree
# ($TCL_SRC_DIR/generic, $TCL_SRC_DIR/win, "../win/tclWinPort.h"), and
# TCL_SRC_DIR in the installed tclConfig.sh points there.
# Linux/macOS also get generic/tclDTrace.d, the definition of Tcl's DTrace
# probes (Tcl supports DTrace only in unix/); the header tclDTrace.h is
# generated from it only by builds with --enable-dtrace, which these are not.
# Not included: the WinHelp tools (man2help.tcl, man2tcl.c), as WinHelp is no
# longer supported by Windows.
srcout="$outdir/src"
rm -rf "$srcout"
mkdir -p "$srcout/generic" "$srcout/doc" "$srcout/tools"
for f in tcl.h tclDecls.h tclPlatDecls.h tclInt.h tclIntDecls.h \
         tclIntPlatDecls.h tclPort.h tclMath.h; do
    cp "$scriptdir/generic/$f" "$srcout/generic/"
done
if [ "$plat" = windows ]; then
    mkdir -p "$srcout/win"
    cp "$scriptdir/win/tclWinPort.h" "$scriptdir/win/cat.c" "$srcout/win/"
    # win/Makefile: genstubs
    cp "$scriptdir/tools/genStubs.tcl" "$srcout/tools/"
else
    mkdir -p "$srcout/unix"
    cp "$scriptdir/unix/tclUnixPort.h" "$srcout/unix/"
    cp "$scriptdir/generic/tclDTrace.d" "$srcout/generic/"
    # unix/Makefile: genstubs, html, dist
    cp "$scriptdir/tools/genStubs.tcl" "$scriptdir/tools/tcltk-man2html.tcl" \
       "$scriptdir/tools/eolFix.tcl" "$srcout/tools/"
fi
cp "$scriptdir/doc/man.macros" "$srcout/doc/"
cp -R "$scriptdir/library" "$srcout/library"
cfg="$outdir/lib/tclConfig.sh"
sed "s|^TCL_SRC_DIR=.*|TCL_SRC_DIR='$srcout'|" "$cfg" > "$cfg.tmp"
mv "$cfg.tmp" "$cfg"
grep -q "^TCL_SRC_DIR='$srcout'\$" "$cfg"

chmod 755 "$outdir/lib/tclConfig.sh"
[ -z "$TAG_NAME" ] || ver="-$TAG_NAME"
tar Jcf "${pkgname}${ver}_${plat}_${arch}_${mode}.tar.xz" "$pkgname"
