#!/bin/bash
# Report about the phone: only reads, changes nothing in the system.
# Read report.txt before you share it.
cd "$(dirname "$0")" || exit 1
OUT=report.txt
kcfg() { zcat /proc/config.gz 2>/dev/null | grep -E "^CONFIG_($1)=" || echo "(no /proc/config.gz, or option not set)"; }
{
echo "== system"; uname -srm; grep -E 'PRETTY|VERSION' /etc/os-release; head -8 /etc/system-image/channel.ini 2>/dev/null
nproc; free -m | head -2; df -h "$HOME" | tail -1
echo "== kernel USB"; kcfg 'USB_CONFIGFS|USB_CONFIGFS_F_FS|USB_CONFIGFS_F_ACC|USB_CONFIGFS_UEVENT'
echo "== processes"; ps ax -o comm= | grep -E 'pulse|pipewire|lomiri|mir|usb_moded|ofono|ModemManager' | sort | uniq -c
echo "== Qt, sound, Bluetooth, Wi-Fi"; for p in qmlscene pactl parec paplay dbus-run-session gdbus nmcli bluetoothctl openssl; do command -v $p || echo "missing: $p"; done
python3 -c "import dbus, dbus.service, dbus.mainloop.glib; from gi.repository import GLib; print('python3 D-Bus and GLib ok')" 2>&1 | tail -1
dpkg-query -W 'libqt5core5*' 2>/dev/null
echo "== libraries missing (libs/ has the usual ones)"; for b in bin/*; do ldd "$b" 2>/dev/null | grep 'not found' | sed "s|^|$b |"; done
echo "== end"
} > "$OUT" 2>&1
cat "$OUT"; echo; echo "Saved in $PWD/$OUT"
