#!/bin/bash
# linauto on the car radio, wireless (Bluetooth + Wi-Fi), without Waydroid or USB.
#   bash 4-car.sh check   at home: checks everything with the simulated radio (no sudo)
#   bash 4-car.sh         in the PARKED car: Ctrl+C ends
#   bash 4-car.sh serve   waits for the car all the time (linauto-car user service;
#                         the bridge is the felix-aa-ut system service)
cd "$(dirname "$0")" || exit 1
D=$PWD; mkdir -p run extra; chmod +x bin/*; MODE=${1:-car}
EX=/usr/lib/aarch64-linux-gnu
export LD_LIBRARY_PATH=$D/extra
for l in $(ldd bin/linauto-* 2>/dev/null | awk '/not found/{print $1}' | sort -u); do [ -f "libs/$l" ] && cp "libs/$l" extra/; done
export XDG_RUNTIME_DIR=$D/run/xdg; mkdir -p "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"
# the phone's PulseAudio (the XDG_RUNTIME_DIR above belongs to the kit)
export PULSE_SERVER=unix:/run/user/$(id -u)/pulse/native
QML=$(command -v qmlscene || echo $EX/qt5/bin/qmlscene)
cat > run/screen.sh <<S
#!/bin/bash
export LD_LIBRARY_PATH=$D/qt/lib:$D/extra QT_PLUGIN_PATH=$D/qt/plugins QT_WAYLAND_CLIENT_BUFFER_INTEGRATION=none
export QT_QPA_PLATFORM=wayland QT_QPA_PLATFORMTHEME= QT_QUICK_BACKEND=software QT_WAYLAND_DISABLE_WINDOWDECORATION=1
exec $QML $D/car.qml
S
# APP: another program instead of the test screen (see 9-app.sh)
SCREEN=${APP:-$D/run/screen.sh}
# video: the phone's own encoder chip if it has one we know (Samsung MFC:
# Pixel Fold, other Tensor and Exynos phones), else the CPU. ENCODER=software
# or ENCODER=v4l2:/dev/videoN chooses by hand.
ENC=${ENCODER:-}
if [ -z "$ENC" ]; then
  ENC=software
  for n in /sys/class/video4linux/video*/name; do
    [ "$(cat "$n" 2>/dev/null)" = s5p-mfc-enc ] && { d=${n%/name}; ENC=v4l2:/dev/${d##*/}; break; }
  done
fi
echo "  video encoder: $ENC"
cat > run/car.toml <<S
device_name = "Ubuntu Touch"
[identity]
cert="$D/run/phone.crt"
key="$D/run/phone.key"
[transport]
kind="tcp-listen"
address="127.0.0.1:5288"
[audio]
enabled=true
microphone=false
[bluetooth]
enabled=false
[video]
encoder="$ENC"
source="compositor"
max_width=1280
max_height=720
max_fps=${FPS:-30}
compositor=["$D/bin/linauto-compositor","--renderer","pixman","--shell","/bin/bash $SCREEN"]
[capture]
enabled=true
dir="$D/run/capture"
max_total_mb=40
S
bad=0
need() { if eval "$2" >/dev/null 2>&1; then echo "  ok     $1"; else echo "  MISSING  $1"; bad=1; fi; }
echo "Checks:"
need "python3 with D-Bus and GLib" 'python3 -c "import dbus, dbus.service, dbus.mainloop.glib; from gi.repository import GLib"'
need "PulseAudio (pactl, parec, paplay)" 'command -v parec && command -v paplay && pactl info'
need "nmcli" 'command -v nmcli'
need "wlan0" 'test -e /sys/class/net/wlan0'
need "BlueZ" 'command -v bluetoothctl'
if ss -ltn | grep -q '127.0.0.1:5288 '; then echo "  MISSING  the car application is still open: close it first"; echo "FAILED: the car application is still open"; exit 1; fi
if [ "$MODE" != serve ] && pgrep -f 'felix-aa-wireless|aa-wireless' >/dev/null; then echo "  MISSING  another aa-wireless bridge is running"; bad=1; fi
echo "  cores online: $(cat /sys/devices/system/cpu/online)"

# ZLink5 sends touch positions inside the visible area
export LINAUTO_TOUCH=${LINAUTO_TOUCH-visible}
rm -rf run/car-*.log run/car.h264 run/capture run/pcm; mkdir -p run/pcm
# plays the test melody whenever the sound output of the car appears
chime() { local n=0 c; while kill -0 $$ 2>/dev/null && [ ! -e run/stop ]; do
  c=$(grep -c 'audio sink linauto_media' run/car-linauto.log 2>/dev/null); [ "${c:-0}" -gt $n ] && { n=$c; sleep 4; paplay test-sound.wav; }; sleep 1; done; }
rm -f run/stop
# every 5 s: cores online, Wi-Fi signal and whether the radio answers (to understand cuts)
stats() { while kill -0 $$ 2>/dev/null && [ ! -e run/stop ]; do
  p=$(ping -c 1 -W 2 192.168.43.1 2>/dev/null | sed -n 's/.*time=//p')
  echo "$(date +%T) cpu=$(cat /sys/devices/system/cpu/online) wifi=$(awk '/wlan0/{print $3,$4}' /proc/net/wireless 2>/dev/null) radio=${p:-no answer} mobile=$(gdbus call --system --dest org.ofono --object-path /ril_0 --method org.ofono.NetworkRegistration.GetProperties 2>/dev/null | grep -oE "'(Strength|Technology)': <[^>]*>" | grep -oE "<[^>]*>" | tr -d "<>'\n" | sed "s/byte //") bat=$(cat /sys/class/power_supply/battery/capacity 2>/dev/null)"
  sleep 5; done; }
OUT0=$(LC_ALL=C pactl info 2>/dev/null | sed -n 's/^Default Sink: //p')
{ [ "$MODE" = car ] || [ -n "$APP" ]; } && export RUST_LOG=info,linauto_compositor=debug
[ "$MODE" = serve ] && export RUST_LOG=info
# equalizer: eq/parec filters what the real parec records (without it: no equalizer)
export LINAUTO_EQ=$D/eq.conf; EQP=$PATH
[ -f eq/parec ] && chmod +x eq/parec && { timeout 5 eq/parec --version >/dev/null 2>&1 && EQP=$D/eq:$PATH || echo "  equalizer does not start here: left out"; }
# serve, right after the phone starts: the Android side (graphics, GPS) must be up before
# the screen of the car can draw with the GPU
if [ "$MODE" = serve ]; then
  for i in $(seq 120); do [ "$(getprop sys.boot_completed 2>/dev/null)" = 1 ] && break; sleep 2; done
  echo "$(date '+%F %T') phone ready (boot_completed=$(getprop sys.boot_completed 2>/dev/null))"
fi
PATH=$EQP dbus-run-session -- bin/linauto-session --config run/car.toml > run/car-linauto.log 2>&1 & L=$!
sleep 2
kill -0 $L 2>/dev/null || { echo "linauto did not start:"; tail -3 run/car-linauto.log; exit 1; }
[ -n "$APP" ] || chime >/dev/null 2>&1 &
[ "$MODE" = car ] && { echo "icmp_ignore=$(cat /proc/sys/net/ipv4/icmp_echo_ignore_all)"; grep -H . /sys/devices/system/cpu/cpu*/core_ctl/{min_cpus,max_cpus,enable} 2>/dev/null; stats; } > run/car-stats.log 2>/dev/null &
[ "$MODE" = car ] && python3 net-probe.py run/stop > run/car-net.log 2>&1 &
if [ "$MODE" = serve ]; then       # one car after the other, until the service stops
  trap 'touch run/stop; pkill -INT -P $L linauto 2>/dev/null' TERM INT
  echo "$(date '+%F %T') waiting for the car (the bridge: felix-aa-ut)"
  wait $L; wait $L 2>/dev/null
  for m in $(pactl list short modules 2>/dev/null | awk '/sink_name=linauto_media/{print $1}'); do pactl unload-module "$m"; done
  [ -n "$OUT0" ] && [ "$OUT0" != linauto_media ] && pactl set-default-sink "$OUT0" 2>/dev/null
  echo "$(date '+%F %T') stopped"; exit 0
fi
pack() { touch run/stop; # pid $L is dbus-run-session; stops linauto through it
  pkill -INT -P $L linauto 2>/dev/null || kill $L 2>/dev/null
  wait $L 2>/dev/null
  # if something was left behind: restores the phone's sound output
  for m in $(pactl list short modules 2>/dev/null | awk '/sink_name=linauto_media/{print $1}'); do pactl unload-module "$m"; done
  [ -n "$OUT0" ] && [ "$OUT0" != linauto_media ] && pactl set-default-sink "$OUT0" 2>/dev/null
  echo "sound output: before $OUT0, after $(LC_ALL=C pactl info 2>/dev/null | sed -n 's/^Default Sink: //p')" >> run/car-linauto.log
  echo "cores at the end: $(cat /sys/devices/system/cpu/online)" >> run/car-linauto.log
  OUT=car-$MODE-$(date +%H%M%S).tar.gz   # every attempt is kept
  tar czf "$OUT" run/car-*.log run/capture 2>/dev/null; cp "$OUT" "results-$MODE.tar.gz"
  echo "Results: $D/results-$MODE.tar.gz (copy: $OUT)"
}

if [ "$MODE" = check ]; then
  W=40; [ -n "$TAPS_APP" ] && W=75
  [ -f run/hu.crt ] || openssl req -x509 -newkey rsa:2048 -nodes -keyout run/hu.key -out run/hu.crt -days 365 -subj /CN=sim 2>/dev/null
  TAPS="--at 8:tap:512,276 --at 10:tap:512,276 --at 15:bye"
  [ -n "$APP" ] && TAPS=${TAPS_APP:-"--at 15:tap:191,353 --at 18:tap:319,462 --at 24:bye"}
  bin/linauto-hu-sim --cert run/hu.crt --key run/hu.key --listen 127.0.0.1:5000 --profile zlink --audio-dir run/pcm --video-out run/car.h264 \
    $TAPS > run/car-hu.log 2>&1 & H=$!
  sleep 1; timeout $W python3 bridge/selftest.py > run/car-bridge.log 2>&1
  kill $H 2>/dev/null; wait $H 2>/dev/null
  N=$(grep -c 'qml: TAP' run/car-linauto.log)
  [ -n "$APP" ] && cp run/car.h264 run/capture/app.h264 2>/dev/null
  pack
  if [ -n "$APP" ]; then
    grep -E ' connected$|ended after|pictures sent|after input|rror|not found|annot' run/car-linauto.log | grep -vE 'Connections|smithay' | cut -c1-200 | tail -20
    C=$(grep -c 'shell.*ended' run/car-linauto.log); X=$(grep -c 'after input' run/car-linauto.log)
    if [ "$C" = 0 ] && [ "$X" -gt 0 ]; then echo "OK: the application opened on the radio and answered to touch"
    elif [ "$C" = 0 ]; then echo "ALMOST: the application stayed open, but no answer to touch was seen"
    else echo "FAILED: the application closed $C times"; fi
    exit
  fi
  S=$(cat run/pcm/*.pcm 2>/dev/null | wc -c)
  if [ "$N" = 2 ] && [ $bad = 0 ] && [ "$S" -gt 200000 ]; then echo "OK: ready for the car (picture, touch and sound)"
  else echo "FAILED: touches=$N, sound=$S bytes, missing=$bad"; fi
  exit
fi

[ $bad = 0 ] || { echo "Fix what is missing first."; pack; exit 1; }
MAC=$(bluetoothctl devices Connected 2>/dev/null | awk '{print $2}' | while read -r m; do
  bluetoothctl info "$m" | grep -qi 4de17a00-52cb-11e6-bdf4-0800200c9a66 && echo "$m" && break; done)
[ -n "$MAC" ] && echo "  radio connected by Bluetooth: $MAC" || echo "  radio not on Bluetooth yet: pair it in the settings and open ZLink5 on the radio"
sudo -v || { pack; exit 1; }
rm -f run/bridge.pid
trap 'echo; echo "Ending..."' INT
echo "Connecting to the radio. Ctrl+C ends."
sudo sh -c 'echo $$ > "$1/run/bridge.pid"; exec python3 "$1/bridge/felix-aa-wireless" --no-start-server --waydroid 127.0.0.1:5288' sh "$D" 2>&1 | tee run/car-bridge.log
sleep 1
P=$(cat run/bridge.pid 2>/dev/null); [ -n "$P" ] && [ -d "/proc/$P" ] && sudo kill -TERM "$P" && sleep 5
trap - INT
pack
echo "--- summary"
grep -hoE 'TLS TLSv[^;]*|car: .*|using video mode.*|video: .*sent.*|session ended.*|audio .*' run/car-linauto.log | tail -12
grep -c 'qml: TAP' run/car-linauto.log | sed 's/^/touches on the screen: /'
