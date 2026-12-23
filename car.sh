#!/bin/bash
# Ubuntu Touch applications on the car radio, with a menu:
#   bash car.sh            in the PARKED car; Ctrl+C ends and starts the Android Auto bridge again
#   bash car.sh test       at home, with the simulated radio (no sudo)
#   bash car.sh install    adds "AA: apps on the radio" to the fx menu
#   bash car.sh serve      used by the linauto-car service (see service/): waits for the car all the time
cd "$(dirname "$0")" || exit 1
D=$PWD; mkdir -p run/apps
if [ "$1" = install ]; then
  L=~/.fx-commands; [ -f $L ] || cp /usr/share/felix/fx-commands $L || exit 1
  [ -f $L.before-car ] || cp $L $L.before-car
  { echo "AA: apps on the radio (parked car)     | bash ~/linauto-ut/car.sh"; grep -v '^AA: apps ' $L; } > $L.new && mv $L.new $L
  grep -n '^AA: apps' $L; exit
fi
# prepares the applications of menu.txt that this phone has
js=""
while IFS='|' read -r k n c o4; do
  case $k in ''|\#*) continue;; esac
  if o=$(bash 9-app.sh --gen "$k" 2>&1); then
    i=$(sed -n 's/^icon: //p' <<<"$o"); js+="{key:\"$k\",name:\"$n\",color:\"${c:-#444444}\",icon:\"${i:+file://$i}\",wide:$([ "$o4" = wide ] && echo true || echo false)},"; echo "menu: $n"
  else echo "menu: $n is not on this phone"; fi
done < menu.txt
echo ".pragma library
var apps = [$js];" > run/menu-data.js
export APP=$D/menu.sh LINAUTO_RAIL=$(python3 -c 'import re;print(round(88*float(re.search(r"var bars = ([0-9.]+)",open("sizes.js").read()).group(1))))') LINAUTO_XKB_LAYOUT=pt
[ "$1" = serve ] && exec bash 4-car.sh serve
# the service holds the car's address; stopped during a test or a run by hand, started again after
SVC=$(systemctl --user is-active linauto-car 2>/dev/null)
if [ "$SVC" = active ]; then systemctl --user stop linauto-car; trap 'systemctl --user start linauto-car' EXIT; fi
if [ "$1" = test ]; then
  export MENU_ARGS="${MENU_ARGS:+$MENU_ARGS }nowelcome"   # no welcome page over the buttons the test taps
  # opens Radio, home, Music (new home buttons), back to the 1st from the strip
  export TAPS_APP="--at 8:tap:220,152 --at 22:tap:33,516 --at 26:tap:220,405 --at 38:tap:33,140 --at 44:tap:33,516 --at 50:bye"
  bash 4-car.sh check > run/test.txt 2>&1; grep -aE 'MISSING|Results' run/test.txt
  grep -a '^FAILED: the car' run/test.txt && exit 1
  echo "--- menu"; grep -a '^menu:' run/car-linauto.log | sort | uniq -c
  echo "--- panel"; tail -3 run/panel.log | cut -c1-200; grep -a WEATHER run/car-linauto.log | sort | uniq -c | head -3
  [ -s menu-linauto.conf ] && grep -q '^at=[1-9]' menu-linauto.conf && echo "weather: received" || echo "weather: no data yet (needs a position and network)"
  for f in run/app-*.log; do [ -s "$f" ] && { echo "--- $f"; grep -aviE 'Connections|deprecated' "$f" | tail -4 | cut -c1-200; }; done
  grep -aE '\.qml:[0-9]+.*(not unique|unavailable|is not a type|Expected|Unexpected|ReferenceError|TypeError)' run/car-linauto.log | sort | uniq -c | head -5
  if grep -aqE '(menu|Home|Speed)\.qml:[0-9]+.*(not unique|unavailable|is not a type|Expected|Unexpected)' run/car-linauto.log; then echo "FAILED: the menu does not load, do not go to the car, send all of this"
  elif grep -aq '^menu: closed' run/car-linauto.log && ! grep -aq '^menu: back to' run/car-linauto.log; then echo "FAILED: do not go to the car, send all of this"
  elif grep -aq '^menu: back to .*true' run/car-linauto.log; then echo "OK: menu and switching work"
  else echo "INCOMPLETE: do not go to the car, send all of this"; fi
  exit
fi
WAS=$(systemctl is-active felix-aa-wireless); WASUT=$(systemctl is-active felix-aa-ut 2>/dev/null)
trap : INT
sudo systemctl stop felix-aa-wireless felix-aa-ut 2>/dev/null
# The screen may go off, the phone must not go to sleep: it would cut the connection.
# Let go when this script ends, however it ends. KEEP_SCREEN=1: screen on as well.
sudo sh -c 'trap "" INT HUP; echo linauto-car > /sys/power/wake_lock
  while kill -0 "$1" 2>/dev/null; do sleep 2; done; echo linauto-car > /sys/power/wake_unlock' sh $$ &
if [ "$KEEP_SCREEN" = 1 ]; then
  python3 -c '
import dbus, os, time
b = dbus.SystemBus(); owner = os.getppid()
b.get_object("com.canonical.Unity.Screen", "/com/canonical/Unity/Screen").keepDisplayOn(dbus_interface="com.canonical.Unity.Screen")
while os.getppid() == owner: time.sleep(2)' &
fi
bash 4-car.sh
[ "$WAS" = active ] && sudo systemctl start felix-aa-wireless
[ "$WASUT" = active ] && sudo systemctl start felix-aa-ut
echo "Android Auto bridge: $(systemctl is-active felix-aa-wireless)"
