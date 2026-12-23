#!/bin/bash
# Runs inside the car compositor: shows the menu and opens the applications.
cd "$(dirname "$0")" || exit 1
D=$PWD; declare -A PID
# The menu draws without OpenGL. If Qt sees the wayland-egl plugin of the
# applications it loads it with Android's OpenGL and the menu closes: it gets a
# plugin folder without that one.
for m in platforms wayland-shell-integration; do mkdir -p run/qt-menu/$m; cp -f qt/plugins/$m/* run/qt-menu/$m/; done
# position (Speed.qml, weather): the phone's own plugins (lomiri), so the menu keeps the GPS on
mkdir -p run/qt-menu/position; ln -sf /usr/lib/aarch64-linux-gnu/qt5/plugins/position/*.so run/qt-menu/position/
car() { gdbus call --session --dest org.linauto.Car --object-path /org/linauto/Car --method "org.linauto.Car1.$@" 2>&1; }
# panel on the right: what plays (panel.py writes the address of this session here)
pkill -u "$(id -u)" -f "panel.py run/panel.url"; rm -f run/panel.url; python3 panel.py run/panel.url touches > run/panel.log 2>&1 & PID[panel]=$!
for i in $(seq 30); do [ -s run/panel.url ] && break; sleep 0.1; done
export PANEL=$(cat run/panel.url 2>/dev/null)
sed -i '/^var link = /d' run/menu-data.js; echo "var link = \"$PANEL\";" >> run/menu-data.js
# media-hub plays on by itself when the application that started a stream is gone: pause it
hubpause() { DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus timeout 4 gdbus call --session --dest org.mpris.MediaPlayer2.MediaHub \
    --object-path /org/mpris/MediaPlayer2 --method org.mpris.MediaPlayer2.Player.Pause >/dev/null 2>&1; }
trap 'for p in "${PID[@]}"; do kill -- "-$p" 2>/dev/null || kill "$p" 2>/dev/null; done; hubpause' EXIT
while read -r a b c _rest; do
  case "$a $b" in
    "MENU home") car ShowHome >/dev/null ;;
    "MENU keyboard") car ShowKeyboard "$c" >/dev/null ;;
    "MENU panel") car ShowPanel "$c" >/dev/null ;;
    "MENU key") read -r s _ <<<"$_rest"; car TypeKey "$c" "$s" >/dev/null ;;
    "MENU background")   # starts without covering the active application
      if ! { [ -n "${PID[$c]}" ] && kill -0 "${PID[$c]}" 2>/dev/null; }; then
        setsid bash "run/apps/$c.sh" > "run/app-$c.log" 2>&1 < /dev/null & PID[$c]=$!; car OpenInBackground "${PID[$c]}" >/dev/null; echo "menu: opening $c behind (pid ${PID[$c]})"; fi ;;
    "MENU open")
      if [ -n "${PID[$c]}" ] && kill -0 "${PID[$c]}" 2>/dev/null; then echo "menu: back to $c $(car Activate "pid:${PID[$c]}")"
      else setsid bash "run/apps/$c.sh" > "run/app-$c.log" 2>&1 < /dev/null & PID[$c]=$!; echo "menu: opening $c (pid ${PID[$c]})"; fi ;;
    "MENU close")   # long press in the strip: ends the application and what it started
      p=${PID[$c]}
      if [ -n "$p" ] && kill -0 "$p" 2>/dev/null; then
        kill -TERM -- "-$p" 2>/dev/null || kill -TERM "$p" 2>/dev/null
        for i in $(seq 10); do kill -0 "$p" 2>/dev/null || break; sleep 0.3; done
        kill -0 "$p" 2>/dev/null && { kill -KILL -- "-$p" 2>/dev/null || kill -KILL "$p" 2>/dev/null; }
        case "$c" in radio|music) hubpause ;; esac
        echo "menu: closed $c (pid $p)"
      else echo "menu: $c was not open"; fi
      unset "PID[$c]" ;;
    *) echo "$a $b $c $_rest" ;;
  esac
done < <(
  export LD_LIBRARY_PATH=$D/qt/lib:$D/extra QT_PLUGIN_PATH=$D/run/qt-menu QT_LOGGING_TO_CONSOLE=1
  export QT_QPA_PLATFORM=wayland QT_QPA_PLATFORMTHEME= QT_QUICK_BACKEND=software QT_WAYLAND_DISABLE_WINDOWDECORATION=1
  export QT_WAYLAND_CLIENT_BUFFER_INTEGRATION=nenhuma
  { "$(command -v qmlscene || echo /usr/lib/aarch64-linux-gnu/qt5/bin/qmlscene)" $MENU_ARGS menu.qml; echo "menu: closed with code $?"; } 2>&1 | sed -u 's/^qml: //')
