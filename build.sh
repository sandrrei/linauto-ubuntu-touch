#!/bin/bash
# Builds the arm64 programs on a PC with Ubuntu 24.04 or newer:
#   bash build.sh
# Gets linauto at the commit the patches were made for, applies them and fills
# bin/ and gl/*.so. The packages it needs are in the README.
set -e
cd "$(dirname "$0")"; D=$PWD
COMMIT=29e72d39a286345505a19fbc904476e0b6b773ea
T=aarch64-unknown-linux-gnu; CC=aarch64-linux-gnu-gcc
if [ ! -d build/linauto ]; then
  git clone "${LINAUTO:-https://github.com/masterxq/linauto}" build/linauto.new
  git -C build/linauto.new checkout -q "$COMMIT"
  git -C build/linauto.new -c user.name=build -c user.email=build@localhost am -q "$D"/patches/*.patch
  mv build/linauto.new build/linauto
fi
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER=$CC CC_aarch64_unknown_linux_gnu=$CC CXX_aarch64_unknown_linux_gnu=aarch64-linux-gnu-g++
export PKG_CONFIG_ALLOW_CROSS=1 PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig
export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$D/build/target}
(cd build/linauto
 cargo build --locked --release --target $T --no-default-features -p linauto-session
 cargo build --locked --release --target $T -p linauto-compositor -p linauto-hu-sim)
mkdir -p bin
for p in session compositor hu-sim; do aarch64-linux-gnu-strip -o bin/linauto-$p "$CARGO_TARGET_DIR/$T/release/linauto-$p"; done
$CC -O2 -o eq/parec eq/parec.c -lm
$CC -shared -fPIC -O2 -o gl/libenvfix.so gl/env-fix.c
$CC -shared -fPIC -O2 -o gl/libnohybrisvideo.so gl/no-hybris-video.c
$CC -shared -fPIC -O2 -o gl/libnoscreensaver.so gl/screensaver-stub.c
ls -l bin gl/*.so
