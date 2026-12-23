#!/bin/bash
# Builds this source tree as a static 64-bit (x86_64) macOS binary: bin/phantomjs
# On Apple silicon the build and the binary run under Rosetta 2. See MACOS-X86_64.md.
#
#   usage: ./build-macos-x86_64.sh        (override SDK=... or JOBS=... in the environment)
#
# Needs: the Command Line Tools with the macOS 15.4 SDK, about 3 GB of disk, no spaces in the path,
# and Rosetta 2 on Apple silicon. OpenSSL 1.0.2u is downloaded and linked statically.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")" && pwd -P)
SDK=${SDK:-/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk}
JOBS=${JOBS:-$(sysctl -n hw.ncpu)}
DEPLOY=10.13   # also in src/qt/configure and src/qt/mkspecs/common/g++-macx.conf
OPENSSL_URL=https://github.com/openssl/openssl/releases/download/OpenSSL_1_0_2u/openssl-1.0.2u.tar.gz
OPENSSL_SHA=ecd0c6ffb493dd06707d38b14bb4d8c2288bb7033735606569d8f90f89669d16

# Everything below runs as x86_64, so that configure, clang and the Qt host tools all target x86_64.
if [ "$(uname -m)" != x86_64 ]; then exec arch -x86_64 /bin/bash "$ROOT/build-macos-x86_64.sh"; fi

case "$ROOT" in *" "*) echo "the path must not contain spaces: $ROOT" >&2; exit 1;; esac
[ -d "$SDK" ] || { echo "SDK not found: $SDK (set SDK=...)" >&2; exit 1; }

# Only the system toolchain, nothing from Homebrew and similar.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
export SDKROOT=$SDK MACOSX_DEPLOYMENT_TARGET=$DEPLOY
unset CC CXX CFLAGS CXXFLAGS LDFLAGS CPATH LIBRARY_PATH MAKEFLAGS QMAKESPEC QTDIR

SSL=$ROOT/openssl-build
mkdir -p "$SSL/src" "$SSL/lib" "$SSL/include"
[ -f "$SSL/openssl.tar.gz" ] || curl -fsSL -o "$SSL/openssl.tar.gz" "$OPENSSL_URL"
echo "$OPENSSL_SHA  $SSL/openssl.tar.gz" | shasum -a 256 -c - >/dev/null || { echo "OpenSSL checksum mismatch" >&2; exit 1; }

echo "== OpenSSL 1.0.2u (log: $SSL/build.log)"
tar -xzf "$SSL/openssl.tar.gz" -C "$SSL/src" --strip-components=1
(
    cd "$SSL/src"
    # openssldir ends up in the binary: it must be a folder that only the system can write to
    ./Configure darwin64-x86_64-cc no-shared no-zlib --openssldir=/System/Library/OpenSSL -mmacosx-version-min=$DEPLOY
    make build_libs   # serial: the 1.0.2 makefiles race on "ar r" with -j
    cp libssl.a libcrypto.a "$SSL/lib/"
    cp -RL include/openssl "$SSL/include/"
) > "$SSL/build.log" 2>&1

echo "== PhantomJS 1.9.8 with Qt 4.8.4 and QtWebKit (log: $ROOT/build.log)"
BIN=$ROOT/bin/phantomjs
rm -f "$BIN"
(
    cd "$ROOT"
    export OPENSSL_LIBS="-L$SSL/lib -lssl -lcrypto"
    ./build.sh --confirm --jobs "$JOBS" --qt-config "-openssl-linked -I $SSL/include -L $SSL/lib"
) > "$ROOT/build.log" 2>&1 || true   # judged by the checks below: src/qt/preconfig.sh does not stop on errors
[ -x "$BIN" ] || { echo "build failed, see $ROOT/build.log (search for 'error:')" >&2; exit 1; }

# Qt stores the folder it was built in, and looks for plugins there. Point it at an empty, root-owned
# folder instead, so that nobody can put a plugin there on another Mac. Qt reserves room for this.
perl -0777 -pi -e 's{(qt_(?:prfx|docs|hdrs|libs|bins|plug|imps|data|trns|xmpl|demo)path=)([^\0]+)(\0*)}{$1 . "/var/empty" . "\0" x (length($2) + length($3) - 10)}ge' "$BIN"

echo "== checks"
file "$BIN" | grep -q 'Mach-O 64-bit executable x86_64' || { echo "not an x86_64 binary" >&2; exit 1; }
[ "$("$BIN" --version)" = 1.9.8 ] || { echo "--version is not 1.9.8" >&2; exit 1; }
if grep -q -a -F "$ROOT" "$BIN"; then echo "the build path is still in the binary" >&2; exit 1; fi
if otool -L "$BIN" | tail -n +2 | grep -Ev '^[[:space:]]+(/System/Library/|/usr/lib/)'; then
    echo "links a library outside the system" >&2; exit 1
fi
echo "built: $BIN"
shasum -a 256 "$BIN"
