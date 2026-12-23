#!/bin/bash
# Opens an Ubuntu Touch application in the window of the car radio, in landscape.
#   bash 9-app.sh list                shows the installed applications
#   bash 9-app.sh calculator          at home, with the simulated radio (no sudo)
#   bash 9-app.sh calculator car      in the PARKED car
#   bash 9-app.sh radio               tests two radio stations
# The application runs without its usual confinement (AppArmor): use only
# applications you trust. Close it on the phone first.
cd "$(dirname "$0")" || exit 1
D=$PWD; mkdir -p run/apps run/logos extra-gl; OUT=run/app.sh
[ "$1" = --gen ] && { GEN=1; shift; OUT=run/apps/$1.sh; }   # only writes the script of the application (for the menu)
desktops() { ls ~/.local/share/applications/*.desktop /usr/share/applications/*.desktop 2>/dev/null; }
if [ -z "$1" ] || [ "$1" = list ]; then
  desktops | while read -r f; do n=$(sed -n 's/^Name=//p' "$f" | head -1); echo "$(basename "$f" .desktop)   [$n]"; done | sort; exit; fi
if [ "$1" = radio ]; then   # our own radio application, without .desktop
  F=radio-linauto.desktop; E="qmlscene \${PANEL:+panel=\$PANEL} $D/radio.qml"; P=$D; printf "icon: %s\n" "$D/radio.svg"
elif [ "$1" = phone ]; then   # our own phone screen
  F=phone-linauto.desktop; E="qmlscene \${PANEL:+panel=\$PANEL} $D/phone.qml"; P=$D; printf "icon: %s\n" "$D/phone.svg"
else
# a name that starts with the word wins: LibreMaps' file is called libremaps.juujbyg_pure-maps_...
F=$(for p in "^$1" "$1"; do desktops | while read -r f; do basename "$f" .desktop | grep -qi -- "$p" && echo "$f" && break; done; done | head -1)
[ -n "$F" ] || { echo "no application with \"$1\". See: bash 9-app.sh list"; exit 1; }
E=$(sed -n 's/^Exec=//p' "$F" | head -1 | sed -E 's/%[a-zA-Z]//g; s/^(\S*\/)?aa-exec(-click)?( -p \S+| -x)* (-- )?//')
P=$(sed -n 's/^Path=//p' "$F" | head -1); [ -d "$P" ] || P=$HOME
fi
echo "application: $(basename "$F" .desktop)"; echo "command: $E"; echo "folder: $P"
X=$(command -v "${E%% *}") && { echo "program: $(ls -lL "$X" | cut -c1-40) $(readlink -f "$X")"; head -c 2 "$(readlink -f "$X")" | grep -q "#!" && sed -n 1,25p "$X"; }
A=aarch64-linux-gnu
PAD=$(ls /usr/lib/$A/libtls-padding.so /usr/lib/$A/libhybris/libtls-padding.so 2>/dev/null | head -1)
echo "padding for Android libraries: ${PAD:-not found}"
# GPU: applications draw with the phone's GPU (qt/plugins/.../libhybris-shm.so) unless
# GPU=0; without the plugin, or with GPU=0, Mesa draws with the CPU as before.
G=$D/qt/plugins/wayland-graphics-integration-client/libhybris-shm.so
if [ "${GPU:-1}" != 0 ] && [ -f "$G" ]; then
  GL="export QT_WAYLAND_CLIENT_BUFFER_INTEGRATION=hybris-shm"; LIBS=$P/lib/$A:$P/lib:$D/qt/lib:$D/extra; echo "drawing: GPU (hybris-shm)"
else
  GL="export QT_WAYLAND_CLIENT_BUFFER_INTEGRATION=wayland-egl LIBGL_ALWAYS_SOFTWARE=1 LIBGL_DRIVERS_PATH=$D/gl/dri LP_NUM_THREADS=4
export __EGL_VENDOR_LIBRARY_FILENAMES=$D/gl/egl/mesa.json MESA_SHADER_CACHE_DIR=$D/run/shaders"; LIBS=$D/gl/lib:$P/lib/$A:$P/lib:$D/qt/lib:$D/extra:$D/extra-gl; echo "drawing: CPU (Mesa)"
fi
WEB=; case "$E" in *webapp-container*|*morph*) WEB="export QTWEBENGINE_CHROMIUM_FLAGS=--disable-gpu";; esac
LINK=; [ "$1" = radio ] || [ "$1" = phone ] && LINK='# without the menu (test at home) the radio application needs its own panel.py
if [ -z "$PANEL" ]; then rm -f run/panel-radio.url; env -u LD_PRELOAD -u LD_LIBRARY_PATH python3 panel.py run/panel-radio.url > run/panel-radio.log 2>&1 &
  for i in 1 2 3 4 5 6 7 8 9 10; do [ -s run/panel-radio.url ] && break; sleep 0.2; done; export PANEL=$(cat run/panel-radio.url); fi'
cat > "$OUT" <<S
#!/bin/bash
cd "$P"
$LINK
unset QT_QUICK_BACKEND DISPLAY QML_NO_TOUCH_COMPRESSION
export QT_QPA_PLATFORM=wayland QT_QPA_PLATFORMTHEME= QT_WAYLAND_DISABLE_WINDOWDECORATION=1
export QT_PLUGIN_PATH=$D/qt/plugins:/usr/lib/$A/qt5/plugins
$GL
# like lomiri-app-launch: tells the application where its files are
export APP_DIR=$P XDG_DATA_DIRS=$P/share:$P:\${XDG_DATA_DIRS:-/usr/local/share:/usr/share}
export QT_LOGGING_TO_CONSOLE=1
# keys come from the keyboard on the car screen, not from the one of the phone
export QT_IM_MODULE=none
export GRID_UNIT_PX=${GRID:-10} APP_ID=$(basename "$F" .desktop)
# Applications that also load Android libraries (libhybris: music, video, camera):
# libtls-padding has to be the first, and they need more static TLS space
export LD_PRELOAD=${PAD:+$PAD:}$D/gl/libnoscreensaver.so:$D/gl/libnohybrisvideo.so:$D/gl/libenvfix.so
export LINAUTO_QT_PLUGINS=$D/qt/plugins
# web applications: the browser engine draws without GPU
$WEB
export GLIBC_TUNABLES=glibc.rtld.optional_static_tls=16384
# the phone's usual bus, for media-hub and the other services
[ -S /run/user/$(id -u)/bus ] && export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus
export LD_LIBRARY_PATH=$LIBS
export PATH=$P/lib/$A/bin:$P:\$PATH:/usr/lib/$A/qt5/bin QML2_IMPORT_PATH=$P/lib/$A:\$QML2_IMPORT_PATH
exec $E
S
if [ -n "$GEN" ] && { [ "$1" = radio ] || [ "$1" = phone ]; }; then [ -e run/gl-ok ] && exit
elif [ -n "$GEN" ]; then   # icon for the menu
  I=$(sed -n 's/^Icon=//p' "$F" | head -1); for i in "$I" "$P/$I"; do [[ $i = /* ]] && [ -f "$i" ] && echo "icon: $i" && break; done
  [ -e run/gl-ok ] && exit
fi
# only the libraries the phone does not have
rm -f extra-gl/*
for i in 1 2 3; do
  for l in $(for f in gl/lib/*.so* qt/plugins/wayland-graphics-integration-client/*.so; do LD_LIBRARY_PATH=$D/gl/lib:$D/qt/lib:$D/extra:$D/extra-gl ldd "$f" 2>/dev/null; done | awk '/not found/{print $1}' | sort -u); do
    [ -f "gl/fallback/$l" ] && cp "gl/fallback/$l" extra-gl/ || echo "missing: $l"; done; done
echo "libraries added: $(ls extra-gl | tr '\n' ' ')"
touch run/gl-ok
[ -n "$GEN" ] && exit
export APP=$D/run/app.sh
[ "$2" = car ] && exec bash 4-car.sh
if [ "$1" = radio ]; then
  echo "trying RFM and Comercial, about 1 minute (no sound on the phone)..."
  export TAPS_APP="--at 12:tap:70,105 --at 38:tap:200,105 --at 60:bye"
  bash 4-car.sh check > run/test.txt 2>&1
  grep -a "qml: RADIO" run/car-linauto.log | cut -c1-200; grep -aE 'ended after' run/car-linauto.log | head -3
  n=$(grep -ac 'RADIO playing' run/car-linauto.log); s=$(cat run/pcm/*.pcm 2>/dev/null | wc -c)
  if [ "$n" = 0 ]; then
    echo "--- do the addresses answer? (not played)"
    grep -ao 'RADIO trying .*' run/car-linauto.log | grep -o 'http[^ ]*' | sort -u | head -6 | python3 -c '
import sys, urllib.request
for u in sys.stdin.read().split():
    try:
        r = urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent": "Mozilla/5.0"}), timeout=8)
        print(" ", r.status, r.headers.get("Content-Type"), len(r.read(20000)), "bytes", u)
    except Exception as e: print("  error", e, u)'
    echo "--- alternatives"; for t in gst-launch-1.0 gst-play-1.0 ffplay mpv mpg123 ffmpeg; do command -v $t; done; python3 -c "import gi; gi.require_version('Gst','1.0'); from gi.repository import Gst; print('python Gst ok')" 2>&1 | tail -1
    echo "--- sound service"; journalctl --since "2 min ago" --no-pager -o cat | grep -iE 'media-hub|gst|playbin|decod' | grep -iE 'err|warn|fail|uri|missing|denied' | cut -c1-220 | sort | uniq -c | tail -12
  fi
  grep -q ':rmnet\|dev rmnet' <<<"$(ip -4 route show default | head -1)" && echo "network: mobile data" || echo "network: Wi-Fi"
  echo "stations played: $n of 2; sound sent to the radio: $((s/1024)) KB"
  [ "$n" -gt 0 ] && [ "$s" -gt 400000 ] && echo "OK: the stations play" || echo "FAILED: send all of this"
  exit
fi
bash 4-car.sh check
