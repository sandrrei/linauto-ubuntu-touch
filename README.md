# linauto on Ubuntu Touch

Ubuntu Touch applications on the screen of an Android Auto compatible car
radio: wireless, with touch and sound, without Waydroid and without Google
applications.

This is a port of [linauto](https://github.com/masterxq/linauto) by masterxq,
which does the hard part (protocol, video, compositor). This repository has the
patches for Ubuntu Touch and the car screens made for it. Video:
<https://youtu.be/2qyDB6C_ykk>

**Experimental.** Tested with one phone and one radio in a real car. Not
affiliated with or endorsed by Google; Android Auto is a trademark of Google
LLC. No warranty, use it at your own risk. **Use it only in a parked car.**

Most of the code here was written by an AI assistant (Claude), directed and
tested on real hardware by Sandro Rei. It needs review by people who know the
subject.

## What works

| Part | State |
|---|---|
| Pixel Fold (felix), Ubuntu Touch 24.04-2.x | works in the car |
| Pixel 3a XL, Ubuntu Touch 24.04-1.x | picture, touch and test sound work in the car; applications not tested there |
| Radio: ZLink5 on an AC8227L Android radio, wireless | works, 1280x720 (1024x552 visible) |
| Applications in landscape: Music, Calculator, Clock, Pure Maps | work; Pure Maps said "Position unknown" when navigation started |
| Menu, on-screen keyboard, side panel (weather, music), radio stations | work |
| Phone: recent calls, contacts, keypad, calls out and in on the car screen (oFono; sound through the car's Bluetooth hands-free) | works on the Pixel Fold; a second, waiting call not tried |
| Other radios and cars, USB | not tested |
| Microphone, navigation voice, calls, messages, video | not implemented |

Known problems:

- The radio drops the connection after some minutes (longest session: 5 min 25 s). Cause unknown.
- The picture for the car is encoded by the phone's video chip when it has a Samsung MFC (Pixel Fold; patch 0013), else by the CPU. The applications draw with the phone's GPU (`gpu/hybris-shm.cpp`, a Qt Wayland plugin: off-screen drawing through libhybris, each picture read back into shared memory); `GPU=0` goes back to Mesa on the CPU. A touch takes about 15 to 70 ms to show on the screen (Pixel Fold, with the chip).
- An application that is already open on the phone cannot be moved to the car. Close it and start it from the car menu.

## How it works

    application --Wayland--> linauto-compositor --H.264--> linauto-session --TCP--> bridge --Wi-Fi--> radio

- `linauto-compositor` is a second, small Wayland compositor (Smithay) only for the
  car screen, next to the Mir one that Lomiri uses. Applications are started in it,
  so nothing is needed from Mir.
- Ubuntu Touch does not ship the Qt Wayland client plugin, and Android's OpenGL
  driver cannot draw in this compositor. `get-libs.py` gets the plugin and Mesa
  (llvmpipe) from Ubuntu 24.04. They stay in this folder; the system is not changed.
- `bridge/felix-aa-wireless` does the Bluetooth and Wi-Fi handshake with the radio.
  It was written for Android Auto in Waydroid on the Pixel Fold and is used here unchanged.

## Certificates

linauto creates its own certificate and key on the phone (`run/phone.crt`,
`run/phone.key`). No Google certificates or keys are used or included. ZLink5
accepts this. Radios that only accept a certificate issued by Google will refuse it.

## Build

On a PC with Ubuntu 24.04 or newer:

    sudo dpkg --add-architecture arm64
    # on an amd64 PC the arm64 packages come from http://ports.ubuntu.com/ubuntu-ports
    sudo apt install git build-essential crossbuild-essential-arm64 pkg-config \
        libssl-dev:arm64 libpixman-1-dev:arm64 libgbm-dev:arm64 libxkbcommon-dev:arm64 \
        qtbase5-private-dev:arm64 qtwayland5-private-dev:arm64 qtbase5-dev-tools

Rust 1.85 or newer with the arm64 target (`rustup target add aarch64-unknown-linux-gnu`). Then:

    bash build.sh            # linauto + patches -> bin/ and gl/*.so
    python3 get-libs.py      # Ubuntu libraries  -> libs/, qt/, gl/ (about 220 MB)

Copy the folder to the phone, without `build/`:

    rsync -a --exclude build --exclude .git ./ phablet@<phone>:linauto-ut/

## Use

On the phone, as `phablet`, in the folder `linauto-ut`:

    bash 1-check.sh          # report about the phone, only reads
    bash 4-car.sh check      # at home: the whole path with a simulated radio
    bash car.sh test         # at home: menu and applications with a simulated radio
    bash car.sh              # in the PARKED car; Ctrl+C ends

Before the car: pair the phone with the radio by Bluetooth and open ZLink5 on it.

    bash 9-app.sh list             # installed applications
    bash 9-app.sh calculator       # one application in the simulated radio
    bash 9-app.sh calculator car   # one application in the parked car

The applications in the menu are in `menu.txt`, the sizes in `sizes.js`.
`car.sh install` is only for the Pixel Fold port (adds an entry to its `fx` menu).

### Radio stations

The button **All** shows the stations of one country (button with the name of the
country). Search and genres also find stations of the rest of the world. The star
keeps a station in the favourites. The list is renewed once a day or with the
round arrow; favourites get their new address even if the station changed its name,
and are marked "offline?" when the directory cannot open them.

Own stations, and M3U or PLS lists of other sites, go in `stations.txt` ("My lists").

Stations that send the title of the song inside the stream (not HLS) show it, with
the cover of the album. A tap on the picture on the home screen shows it large.

### Sound

The button with three sliders opens the equalizer (5 bands, 7 ready-made sounds and
one of your own). It changes everything the car plays. `eq/parec.c` does it: it
stands in front of PulseAudio's `parec`. Without `eq/parec` there is no equalizer
and the sound passes as before.

## What it does to the phone

- `car.sh` and `4-car.sh` use `sudo` for the bridge. While they run they create the
  NetworkManager connection `felix-aa-headunit`, join the Wi-Fi of the radio and make
  `linauto_media` the default sound output.
- Applications run in the car window **without their AppArmor confinement**. Use only
  applications you trust.
- `linauto-usbd` of linauto is not built: it rebinds the USB gadget and was never tested here.

## Network and privacy

- Stations: [Radio Browser](https://www.radio-browser.info) and the servers of the stations.
- Covers: the title of the song is sent to [Deezer](https://developers.deezer.com)'s public search.
  While a station plays, its title is asked every 20 s.
- Weather: [Open-Meteo](https://open-meteo.com), with the position rounded to 0.1 degree (about 10 km).
- Speed limits: while the car moves, the roads of the area around it (a tile of about 2 km) are asked from public
  [Overpass](https://wiki.openstreetmap.org/wiki/Overpass_API) servers, so these learn roughly where the car is:
  private.coffee, overpass-api.de, maps.mail.ru, kumi.systems, the next one only when one fails. The answers stay
  30 days in `run/limits/`. Speed cameras come from the same servers. Data © OpenStreetMap contributors (ODbL).
- `results-*.tar.gz`, `car-*.tar.gz` and `run/` hold a recording of the car connection: identity
  of the car and the phone, network names and possibly the position. **Do not publish them**, also
  not in an issue.

## Files

| File | Purpose |
|---|---|
| `patches/` | changes to linauto, for commit `29e72d39` (0.5.0) |
| `car.sh`, `menu.sh`, `menu.qml`, `Tile.qml`, `Keyboard.qml` | car menu, strip on the left and keyboard |
| `NowPlaying.qml`, `Weather.qml`, `Position.qml`, `panel.py` | panel on the right; `panel.py` listens on 127.0.0.1 only |
| `radio.qml`, `StationLogo.qml`, `stations.txt` | radio stations |
| `phone.qml`, `ContactsSource.qml`, `CallScreen.qml`, `phone.svg` | phone |
| `FullPlayer.qml` | what plays, on the whole screen |
| `Sound.qml`, `SoundButton.qml`, `eq/parec.c` | equalizer |
| `9-app.sh` | starts an installed application in the car window |
| `4-car.sh`, `bridge/` | connection to the radio |
| `gl/*.c` | small stubs the applications need outside Lomiri |
| `net-probe.py` | logs the mobile data during a session |

D-Bus additions to `org.linauto.Car1`: `ShowPanel`, `ShowKeyboard`, `TypeKey`,
`OpenInBackground` and the signal `AppTouched`.

## License

GPL-3.0-or-later, the same as linauto. See `LICENSE`.

## Position and closing applications (2026-12-19)

- Applications get `QT_PLUGIN_PATH=<kit>/qt/plugins:/usr/lib/aarch64-linux-gnu/qt5/plugins`
  (`9-app.sh`): the kit's Wayland plugins come first, the phone's own plugins (position,
  sensors, multimedia) stay visible. Before, apps such as Pure Maps showed "Position unknown".
- The menu keeps the GPS on for the whole session (`Speed.qml`, one position a second);
  `menu.sh` links the phone's position plugins into the menu's plugin folder.
- Qt does not reconnect when `lomiri-location-service` restarts and reports no error.
  `panel.py` returns the service's D-Bus owner in `/status` (`lls`); `Speed.qml` asks every
  10 s and opens a new position session when it changes (log `RADAR location service restarted`).
  Third-party apps (Pure Maps) must be closed and opened again.
- Close an application: long press on its icon in the strip (`Tile.qml` `held`,
  `menu.qml` `closeApp`, `MENU close` in `menu.sh`). Apps are started with `setsid`;
  closing sends SIGTERM to the process group, SIGKILL after 3 s.
- With the car radio as GPS source (felix-gpsd), `panel.py` shows the radio's satellites
  (`/run/felix-gpsd/status`, used/seen) in the home circle when the radio has a fix.
- `Home.qml` (home screen with the speed circle) and `Speed.qml` (position, speed, speed
  cameras for the whole session) are now part of the kit; `service/` starts the car session
  by itself (`linauto-car` user service running `car.sh serve`, see `service/install.sh`).

## Radio, next turn, speed limits and help (2026-12-19)

- The menu and its applications keep running between car connections. The station that played last starts by itself
  with the car (`autoplay=false` in `radios-linauto.conf` turns it off) and connects again by itself after 5 to 30 s
  when the network was gone.
- When the car goes away, the sound is paused, so it does not go on from the phone's speaker. media-hub plays on even
  when the application that started the stream is closed, so `panel.py` and `menu.sh` pause it over MPRIS.
- While Pure Maps navigates, the home circle shows the next turn (`/nav` in `panel.py`, over Pure Maps' D-Bus
  navigator), with the speed and the road's limit under it. A tap opens Pure Maps.
- Speed limit of the road from OpenStreetMap, next to the speed. Two beeps above the limit can be turned on in the
  settings (off at first). A grey sign is an estimate from the type of road, used when the map has no limit; it never
  beeps. **The estimates are Portugal's general limits, also when you drive in another country.**
- Help and About, in the settings of the home screen. Help opens by itself at the first start.

## LibreMaps (2026-12-23)

- [LibreMaps](https://open-store.io/app/libremaps.juujbyg), a fork of Pure Maps, is in the menu next to it. A long press
  on a button of the home screen chooses which one goes there. `9-app.sh` now prefers an application whose name starts
  with the word: before, "pure-maps" opened LibreMaps as soon as both were installed.
- A tap on the next turn opens the one that navigates (`nav_app` in `panel.py`).
- LibreMaps has its own speed camera warnings: with linauto's on, you may get both.
