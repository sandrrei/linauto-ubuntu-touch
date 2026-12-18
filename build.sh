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
# drawing with the phone's GPU (Qt 5.15 private headers of the arm64 packages)
Q=/usr/include/aarch64-linux-gnu/qt5 V=$(ls /usr/include/aarch64-linux-gnu/qt5/QtCore | grep -m1 '^5\.')
INC="-I$Q -I$Q/QtCore -I$Q/QtGui -I$Q/QtGui/$V -I$Q/QtGui/$V/QtGui -I$Q/QtCore/$V -I$Q/QtCore/$V/QtCore -I$Q/QtWaylandClient -I$Q/QtWaylandClient/$V -I$Q/QtWaylandClient/$V/QtWaylandClient -I$Q/QtXkbCommonSupport/$V -I$Q/QtXkbCommonSupport/$V/QtXkbCommonSupport"
mkdir -p qt/plugins/wayland-graphics-integration-client
/usr/lib/qt5/bin/moc $INC -o gpu/hybris-shm.moc gpu/hybris-shm.cpp
aarch64-linux-gnu-g++ -std=c++17 -O2 -fPIC -shared -o qt/plugins/wayland-graphics-integration-client/libhybris-shm.so gpu/hybris-shm.cpp \
  -Igpu $INC -lQt5WaylandClient -lQt5Gui -lQt5Core -ldl
$CC -shared -fPIC -O2 -o gl/libenvfix.so gl/env-fix.c
$CC -shared -fPIC -O2 -o gl/libnohybrisvideo.so gl/no-hybris-video.c
$CC -shared -fPIC -O2 -o gl/libnoscreensaver.so gl/screensaver-stub.c
ls -l bin gl/*.so
