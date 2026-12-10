#!/bin/sh

# show commands
set -x

# same package name as in build.sh
pkgname="tcl"
[ -z "$PKG_NAME" ] || pkgname="$PKG_NAME"

# path of this script
scriptdir="$(cd "$(dirname "$0")" && pwd -P)"
# remove install dir and packages created by build.sh
rm -Rf "$scriptdir/$pkgname"
rm -f "$scriptdir/$pkgname"[-_]*.tar.xz

make distclean
rm -f config.cache config.log confdefs.h test-results.log test-results-retry.log
