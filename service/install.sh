#!/bin/bash
# On the Fold, as phablet: our application waits for the car by itself (also after a
# reboot) and becomes the default; Waydroid stays one fx entry away.
#   bash ~/linauto-ut/service/install.sh
cd "$(dirname "$0")" || exit 1
sudo -v || exit 1
sudo mount -o remount,rw / || exit 1
sudo install -m 755 felix-aa-ut /usr/local/bin/felix-aa-ut
sudo install -m 644 felix-aa-ut.service /etc/systemd/system/felix-aa-ut.service
sudo install -m 755 felix-aa-mode /usr/libexec/felix/felix-aa-mode
sync; sudo mount -o remount,ro / 2>/dev/null
sudo systemctl daemon-reload
mkdir -p ~/.config/systemd/user && install -m 644 linauto-car.service ~/.config/systemd/user/
systemctl --user daemon-reload
# fx: the 3 car entries at the top
L=$HOME/.fx-commands
[ -f "$L" ] || cp /usr/share/felix/fx-commands "$L"
cp "$L" "$L.antes-39"
{ echo "Car: our Ubuntu Touch app (default)      | /usr/libexec/felix/felix-aa-mode ut"
  echo "Car: Android Auto from Waydroid          | /usr/libexec/felix/felix-aa-mode waydroid"
  echo "Car: which one is on                     | /usr/libexec/felix/felix-aa-mode status"
  grep -vE '^(Car|AA): ' "$L"; } > "$L.new" && mv "$L.new" "$L"
/usr/libexec/felix/felix-aa-mode ut
