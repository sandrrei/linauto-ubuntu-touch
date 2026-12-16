#!/bin/bash
# Runs inside the car compositor: shows the menu and opens the applications.
cd "$(dirname "$0")" || exit 1
D=$PWD; declare -A PID
# The menu draws without OpenGL. If Qt sees the wayland-egl plugin of the
# applications it loads it with Android's OpenGL and the menu closes: it gets a
# plugin folder without that one.
for m in platforms wayland-shell-integration; do mkdir -p run/qt-menu/$m; cp -f qt/plugins/$m/* run/qt-menu/$m/; done
car() { gdbus call --session --dest org.linauto.Car --object-path /org/linauto/Car --method "org.linauto.Car1.$@" 2>&1; }
# panel on the right: what plays (panel.py writes the address of this session here)
pkill -u "$(id -u)" -f "panel.py run/panel.url"; rm -f run/panel.url; python3 panel.py run/panel.url touches > run/panel.log 2>&1 & PID[panel]=$!
for i in $(seq 30); do [ -s run/panel.url ] && break; sleep 0.1; done
export PANEL=$(cat run/panel.url 2>/dev/null)
sed -i '/^var link = /d' run/menu-data.js; echo "var link = \"$PANEL\";" >> run/menu-data.js
trap 'kill "${PID[@]}" 2>/dev/null' EXIT
while read -r a b c _rest; do
  case "$a $b" in
    "MENU home") car ShowHome >/dev/null ;;
    "MENU keyboard") car ShowKeyboard "$c" >/dev/null ;;
    "MENU panel") car ShowPanel "$c" >/dev/null ;;
    "MENU key") read -r s _ <<<"$_rest"; car TypeKey "$c" "$s" >/dev/null ;;
    "MENU background")   # starts without covering the active application
      if ! { [ -n "${PID[$c]}" ] && kill -0 "${PID[$c]}" 2>/dev/null; }; then
        bash "run/apps/$c.sh" > "run/app-$c.log" 2>&1 < /dev/null & PID[$c]=$!; car OpenInBackground "${PID[$c]}" >/dev/null; echo "menu: opening $c behind (pid ${PID[$c]})"; fi ;;
    "MENU open")
      if [ -n "${PID[$c]}" ] && kill -0 "${PID[$c]}" 2>/dev/null; then echo "menu: back to $c $(car Activate "pid:${PID[$c]}")"
      else bash "run/apps/$c.sh" > "run/app-$c.log" 2>&1 < /dev/null & PID[$c]=$!; echo "menu: opening $c (pid ${PID[$c]})"; fi ;;
    *) echo "$a $b $c $_rest" ;;
  esac
done < <(
  export LD_LIBRARY_PATH=$D/qt/lib:$D/extra QT_PLUGIN_PATH=$D/run/qt-menu QT_LOGGING_TO_CONSOLE=1
  export QT_QPA_PLATFORM=wayland QT_QPA_PLATFORMTHEME= QT_QUICK_BACKEND=software QT_WAYLAND_DISABLE_WINDOWDECORATION=1
  export QT_WAYLAND_CLIENT_BUFFER_INTEGRATION=none
  { "$(command -v qmlscene || echo /usr/lib/aarch64-linux-gnu/qt5/bin/qmlscene)" $MENU_ARGS menu.qml; echo "menu: closed with code $?"; } 2>&1 | sed -u 's/^qml: //')
