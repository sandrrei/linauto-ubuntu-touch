import QtQuick 2.12
import Qt.labs.settings 1.0

// Home screen in the car: a big circle in the middle (clock, what plays, speed),
// the main buttons left and right, state at the top, music at the bottom.
// The circle stays on one view, or changes by itself (settings).
Rectangle {
    id: h
    property var apps: []          // {key, name, color, icon}
    property var n: null           // what plays (see NowPlaying.qml)
    property string link: ""
    signal open(string key)
    signal order(string c)
    signal sound()
    signal showApps()
    signal back()                  // to the last application
    signal goHome()
    property bool canBack: false
    property var gps: null         // Speed.qml, from the menu: position, speed, speed cameras
    readonly property bool radarOn: cfg.radar
    readonly property var alert: gps && gps.alert && cfg.radar ? gps.alert : null

    Settings { id: cfg; fileName: "menu-linauto.conf"; category: "home"; property string circle: "auto"; property string theme: "fold"; property string slots: ""; property bool radar: true; property bool welcomed: false; property bool limitBeep: false }
    Settings { id: wx; fileName: "menu-linauto.conf"; category: "weather"; property string last: "" }
    readonly property var weather: { try { return JSON.parse(wx.last).current } catch (e) { return null } }
    property date now: new Date()
    Timer { interval: 1000; running: h.visible; repeat: true; onTriggered: { h.now = new Date(); if (h.now.getSeconds() % 30 === 0) wx.last = wx.last } }

    // ---- light or dark
    // fold: like the phone (System Settings > Background & Appearance); auto: by the time of day
    readonly property bool byTime: weather && weather.is_day !== undefined ? weather.is_day === 1 : now.getHours() >= 8 && now.getHours() < 19
    readonly property bool day: cfg.theme === "light" || (cfg.theme === "auto" && byTime)
                                || (cfg.theme === "fold" && (net && net.dark !== null && net.dark !== undefined ? !net.dark : byTime))
    readonly property color bg: day ? "#e6eaee" : "#0f1215"
    readonly property color card: day ? "#ffffff" : "#1c2228"
    readonly property color line: day ? "#c9d1d8" : "#2c343d"
    readonly property color ink: day ? "#1b2026" : "#ffffff"
    readonly property color soft: day ? "#56616b" : "#aab4bd"
    readonly property color accent: "#e95420"
    color: bg

    // ---- the circle
    readonly property var views: ["activity", "clock", "playing", "speed"]
    property int view: Math.max(0, views.indexOf(cfg.circle))
    readonly property bool driving: h.gps !== null && h.gps.kmh >= 8
    // auto: the speed while driving; stopped, it turns between activity, clock and what plays
    property int turn: 0
    Timer { interval: 12000; running: h.visible && cfg.circle === "auto"; repeat: true; onTriggered: h.turn++ }
    readonly property var turning: n && n.playing ? [0, 1, 2] : [0, 1]
    readonly property int shown: alert ? 4 : nav ? 5 : cfg.circle !== "auto" ? view : driving ? 3 : turning[turn % turning.length]   // 4: speed camera ahead, 5: next turn of Pure Maps

    // ---- over the speed limit of the road: two high beeps, again every 15 s (off by default; not near a speed camera, its own warning beeps)
    Timer { id: overBeep; property double last: 0; interval: 1000; repeat: true; running: cfg.limitBeep && h.gps !== null
        onTriggered: { if (!h.gps.over || h.alert || h.gps.limitEstimated) { last = 0; return }
            if (Date.now() - last < 15000) return
            last = Date.now(); h.gps.beep(2, true) } }

    // ---- next turn while Pure Maps navigates (its D-Bus navigator, through panel.py)
    property var nav: null
    Timer { interval: 1000; running: h.visible && h.link !== ""; repeat: true; triggeredOnStart: true
        onTriggered: { var x = new XMLHttpRequest()
            x.onreadystatechange = function () { if (x.readyState !== XMLHttpRequest.DONE) return
                var r = null; try { r = JSON.parse(x.responseText) } catch (e) {}
                h.nav = r && r.icon !== undefined ? r : null }
            x.open("GET", h.link + "/nav"); x.send() } }
    readonly property string songKey: n ? (n.song || n.title || "") : ""
    function pick(i) { view = (i + views.length) % views.length; if (cfg.circle !== "auto") cfg.circle = views[view] }

    // ---- mobile signal (panel.py)
    property var net: null
    function status() {
        if (!link) return
        var x = new XMLHttpRequest()
        x.onreadystatechange = function () { if (x.readyState === XMLHttpRequest.DONE) { try { h.net = JSON.parse(x.responseText) } catch (e) {} } }
        x.open("GET", link + "/status"); x.send()
    }
    Timer { interval: 30000; running: h.visible; repeat: true; triggeredOnStart: true; onTriggered: h.status() }

    // ---- calls and messages of this month (panel.py)
    property var act: null
    Timer { interval: 60000; running: h.visible; repeat: true; triggeredOnStart: true
        onTriggered: { if (!h.link) return; var x = new XMLHttpRequest()
            x.onreadystatechange = function () { if (x.readyState === XMLHttpRequest.DONE) { try { h.act = JSON.parse(x.responseText) } catch (e) {} } }
            x.open("GET", h.link + "/activity"); x.send() } }
    function total(k) { var t = 0; if (act && act.days) for (var i = 0; i < act.days.length; i++) t += k === "calls" ? act.days[i]["in"] + act.days[i].out + act.days[i].missed : act.days[i][k]; return t }
    readonly property var today: act && act.days ? act.days[act.today] : null
    readonly property var facts: [
        [today ? today["in"] + today.out : 0, "calls today"],
        [today ? today.missed : 0, "missed today"],
        [today ? today.sms : 0, "messages today"],
        [act ? act.unread || 0 : 0, "unread messages"],
        [total("calls"), "calls this month"],
        [total("sms"), "messages this month"]]
    property int fact: 0
    Timer { interval: 4000; running: h.visible && h.shown === 0; repeat: true; onTriggered: h.fact = (h.fact + 1) % h.facts.length }

    function app(k) { for (var i = 0; i < apps.length; i++) if (apps[i].key === k) return apps[i]; return null }
    // the buttons; a long press picks another application for that button (kept in "slots")
    readonly property var firstKeys: ["radio", "pure-maps", "music", "phone"]
    readonly property var chosen: { try { return JSON.parse(cfg.slots) } catch (e) { return [] } }
    function slotKey(i) { return chosen[i] || firstKeys[i] }
    function label(k) { var a = app(k); return k === "pure-maps" ? "Maps" : a ? a.name : k }
    property int picking: -1
    property string info: ""       // "help" or "about": page over the home screen
    Component.onCompleted: if (!cfg.welcomed && Qt.application.arguments.indexOf("nowelcome") < 0) info = "help"      // first start: how it works (not in car.sh test)
    readonly property string helpText: "<b>Home screen</b><br>"
        + "Tap a big button to open its application. Long press a button to choose which application goes there. "
        + "<b>Apps</b> shows all of them.<br><br>"
        + "<b>The strip on the left</b><br>"
        + "It shows the open applications: tap one to go back to it, <b>long press one to close it</b>. "
        + "On the home screen it hides: swipe right from the left edge to bring it back. "
        + "Below: keyboard (with an application open), side panel, and home.<br><br>"
        + "<b>Side panel</b><br>"
        + "Weather on top, what plays below. A touch on the map hides it; the panel button brings it back.<br><br>"
        + "<b>Circle</b><br>"
        + "Tap it to change what it shows: calls and messages, clock, music, speed. "
        + "In <i>Auto</i> it shows the speed while driving. Settings: \u2699 \u2192 Circle.<br><br>"
        + "<b>Music and radio</b><br>"
        + "At the bottom: tap the title to pause or play, \u2039 \u203a for the previous or next station or song. "
        + "The station that played last starts by itself with the car, and connects again by itself when the network comes back.<br><br>"
        + "<b>Navigation</b><br>"
        + "While Pure Maps or LibreMaps navigates, the circle shows the next turn and its distance; tap the circle to open the map.<br><br>"
        + "<b>Speed limit</b><br>"
        + "When the road's limit is known (OpenStreetMap), it shows next to your speed, which turns red above the limit. "
        + "Two beeps when you go over it: \u2699 \u2192 Speed limit \u2192 Beep (off at first). "
        + "A grey sign is an estimate from the type of road (motorway 120, expressway 100, residential street 50), used when the map has no limit: it never beeps.<br><br>"
        + "<b>Speed cameras</b><br>"
        + "Warnings from OpenStreetMap data, on or off in \u2699. They need the position (GPS).<br><br>"
        + "<b>Position</b><br>"
        + "From the phone, or from the car radio when it shares its GPS (on the phone: fx \u2192 GPS).<br><br>"
        + "<b>Calls</b><br>"
        + "Incoming calls show on the car screen; the Phone application has your contacts and recent calls."
    readonly property string aboutText: "<b>linauto for Ubuntu Touch</b><br>"
        + "Android Auto from an Ubuntu Touch phone, without Android: the applications of the phone on the car's screen.<br><br>"
        + "A port of <b>linauto</b> by masterxq (github.com/masterxq/linauto) by Sandro Rei, built with the help of AI.<br>"
        + "Code: github.com/sandrrei/linauto-ubuntu-touch<br><br>"
        + "<b>License</b><br>GPL-3.0-or-later, like linauto.<br><br>"
        + "<b>Data</b><br>"
        + "Radio stations: Radio Browser (radio-browser.info) and the stations' own servers.<br>"
        + "Weather: Open-Meteo (open-meteo.com), position rounded to about 10 km.<br>"
        + "Speed cameras and speed limits: \u00a9 OpenStreetMap contributors (ODbL).<br><br>"
        + "Tested on a Google Pixel Fold with a car radio running ZLink5 (AC8227L)."
    function choose(i, k) { var c = []; for (var j = 0; j < 4; j++) c.push(slotKey(j)); c[i] = k; cfg.slots = JSON.stringify(c); picking = -1 }
    readonly property int d: Math.min(height - 180, width * 0.38)           // circle

    // top: state, time, weather
    Row {
        x: 22; y: 18; spacing: 16
        Row { spacing: 3; anchors.verticalCenter: parent.verticalCenter
            Repeater { model: 4; Rectangle { anchors.bottom: parent.bottom; width: 7; height: 8 + index * 6; radius: 2
                color: h.net && h.net.signal > index * 25 ? h.ink : h.line } } }
        Text { anchors.verticalCenter: parent.verticalCenter; color: h.soft; font.pixelSize: 18; text: h.net ? (h.net.tech || "").toUpperCase() : "" }
        Item {                     // satellite, and how many are in use
            width: 30 + sn.width; height: 30; anchors.verticalCenter: parent.verticalCenter
            Canvas { width: 28; height: 28
                property color k: h.gps && h.gps.fix ? h.ink : h.soft; onKChanged: requestPaint()
                onPaint: { var g = getContext("2d"); g.reset(); g.fillStyle = k; g.strokeStyle = k; g.lineWidth = 2.5
                    g.save(); g.translate(14, 14); g.rotate(-Math.PI / 4)
                    g.fillRect(-4, -5, 8, 10); g.fillRect(-13, -3, 7, 6); g.fillRect(6, -3, 7, 6)
                    g.beginPath(); g.moveTo(0, 5); g.lineTo(0, 9); g.stroke(); g.restore()
                    g.beginPath(); g.arc(7, 21, 6, Math.PI, 1.5 * Math.PI); g.stroke() } }
            Rectangle {            // no position: a red cross on the satellite
                visible: !(h.gps && h.gps.fix); x: 14; y: 12; width: 18; height: 18; radius: 9; color: "#e0303a"
                Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 13; font.bold: true; text: "✕" } }
            Text { id: sn; x: 30; anchors.bottom: parent.bottom; font.pixelSize: 15; font.bold: true; color: h.ink
                visible: h.gps && h.gps.fix; text: h.gps && h.gps.sats >= 0 ? h.gps.sats : "" }
        }
    }
    Text { visible: h.shown !== 1; anchors.horizontalCenter: parent.horizontalCenter; y: 6; color: h.ink; font.pixelSize: 40; font.bold: true; text: Qt.formatTime(h.now, "hh:mm") }   // not twice
    Row {
        anchors { right: parent.right; rightMargin: 22; top: parent.top; topMargin: 10 } spacing: 6
        Image { width: 40; height: 40; sourceSize.width: 40; sourceSize.height: 40; visible: h.weather !== null
            source: h.weather ? "weather/" + (h.weather.weather_code === 0 ? (h.weather.is_day ? "sun" : "moon") : h.weather.weather_code <= 2 ? "sun-cloud" : h.weather.weather_code <= 48 ? "cloud" : h.weather.weather_code <= 67 ? "rain" : h.weather.weather_code <= 86 ? "snow" : "storm") + ".svg" : "" }
        Text { anchors.verticalCenter: parent.verticalCenter; color: h.ink; font.pixelSize: 30; text: h.weather ? Math.round(h.weather.temperature_2m) + "°" : "" }
        Item { width: 10; height: 1 }
        Rectangle {                // back to the last application
            visible: h.canBack; width: 52; height: 52; radius: 16; color: bk.pressed ? h.accent : h.card; border.color: h.line
            Canvas { anchors.fill: parent; property color k: h.ink; onKChanged: requestPaint()
                onPaint: { var g = getContext("2d"); g.reset(); g.strokeStyle = k; g.lineWidth = 4; g.lineCap = "round"; g.lineJoin = "round"
                    g.beginPath(); g.moveTo(22, 15); g.lineTo(13, 24); g.lineTo(22, 33); g.moveTo(13, 24); g.lineTo(32, 24)
                    g.arc(32, 31, 7, -Math.PI / 2, Math.PI / 2); g.lineTo(26, 38); g.stroke() } }
            MouseArea { id: bk; anchors.fill: parent; onClicked: h.back() } }
        MouseArea { width: 0; height: 0 }
    }

    // left and right buttons
    Repeater {
        model: 5
        Rectangle {
            readonly property bool isLeft: index < 3
            readonly property var k: index < 4 ? [h.slotKey(index), h.label(h.slotKey(index))] : ["", "Apps"]
            readonly property var a: h.app(k[0])
            visible: k[0] === "" || a !== null || h.picking >= 0
            width: (h.width - h.d) / 2 - 44; height: (h.d - 24) / 3
            x: isLeft ? 30 : h.width - width - 22
            y: (h.height - h.d) / 2 + 4 + (isLeft ? index : index - 3 + 0.5) * (height + 12)
            radius: height / 2; color: bm.pressed ? Qt.darker(h.card, 1.2) : h.card; border.color: h.line; border.width: 1
            Rectangle { id: dot; width: parent.height - 16; height: width; radius: width / 2; x: parent.isLeft ? parent.width - width - 8 : 8; anchors.verticalCenter: parent.verticalCenter
                color: a ? a.color : "#56616b"
                Image { anchors.centerIn: parent; width: parent.width * 0.6; height: width; sourceSize.width: 96; sourceSize.height: 96; source: a && a.icon ? a.icon : ""; visible: status === Image.Ready }
                Grid { visible: !a; anchors.centerIn: parent; columns: 3; spacing: 4; Repeater { model: 9; Rectangle { width: 8; height: 8; radius: 4; color: "white" } } } }
            Text { anchors.verticalCenter: parent.verticalCenter; x: parent.isLeft ? 26 : dot.width + 26; color: h.ink; font.pixelSize: 28; font.bold: true; text: k[1].toUpperCase() }
            Rectangle { width: 46; height: 4; radius: 2; color: h.accent; anchors.bottom: parent.bottom; anchors.bottomMargin: 12; x: parent.isLeft ? 26 : dot.width + 26 }
            MouseArea { id: bm; anchors.fill: parent; onClicked: k[0] ? h.open(k[0]) : h.showApps(); onPressAndHold: if (index < 4) h.picking = index }
        }
    }

    // the circle
    Item {
        id: c
        width: h.d; height: h.d; anchors.horizontalCenter: parent.horizontalCenter; y: (h.height - h.d) / 2 - 6
        Rectangle { anchors.fill: parent; radius: width / 2; color: h.card; border.color: h.line; border.width: 2 }
        Canvas {                   // ring with marks; the coloured part: seconds, or the speed
            id: ring; anchors.fill: parent
            property real part: h.shown === 5 ? Math.max(0.02, (h.nav.progress || 0) / 100) : h.shown === 4 ? Math.max(0.02, 1 - h.alert.dist / (h.alert.reach || 1000)) : h.shown === 3 ? Math.min(1, (h.gps ? Math.max(0, h.gps.kmh) : 0) / 180) : h.shown === 0 ? 0 : h.now.getSeconds() / 60
            onPartChanged: requestPaint()
            property color hot: (h.alert && h.alert.over) || (h.shown === 3 && h.gps && h.gps.over) ? "#e0303a" : h.accent; onHotChanged: requestPaint()
            Connections { target: h; function onDayChanged() { ring.requestPaint() } }
            onPaint: {
                var g = getContext("2d"), r = width / 2; g.reset(); g.lineWidth = 12; g.lineCap = "round"
                g.strokeStyle = h.line; g.beginPath(); g.arc(r, r, r - 14, 0.75 * Math.PI, 2.25 * Math.PI); g.stroke()
                if (part > 0) { g.strokeStyle = hot; g.beginPath(); g.arc(r, r, r - 14, 0.75 * Math.PI, (0.75 + 1.5 * part) * Math.PI); g.stroke() }
                g.strokeStyle = h.soft; g.lineWidth = 3
                for (var i = 0; i <= 12; i++) { var a = (0.75 + 1.5 * i / 12) * Math.PI; g.beginPath(); g.moveTo(r + Math.cos(a) * (r - 30), r + Math.sin(a) * (r - 30)); g.lineTo(r + Math.cos(a) * (r - 40), r + Math.sin(a) * (r - 40)); g.stroke() }
            }
        }
        // calls and messages: a bubble per day of the month, turning slowly
        Item { anchors.fill: parent; visible: h.shown === 0
            Item { id: wheel; anchors.fill: parent
                RotationAnimator on rotation { from: 0; to: 360; duration: 120000; loops: Animation.Infinite; running: h.visible && h.shown === 0 }
                Canvas { id: bubbles; anchors.fill: parent
                    property var a: h.act; onAChanged: requestPaint()
                    Connections { target: h; function onDayChanged() { bubbles.requestPaint() } }
                    onPaint: { var g = getContext("2d"), r = width / 2; g.reset()
                        var days = a && a.days ? a.days : [], n = days.length || 30
                        for (var i = 0; i < n; i++) {
                            var ang = -Math.PI / 2 + 2 * Math.PI * i / n, x = Math.cos(ang), y = Math.sin(ang), d = days[i]
                            var calls = d ? d["in"] + d.out + d.missed : 0, sms = d ? d.sms : 0, past = a && i <= a.today
                            g.fillStyle = h.line; g.beginPath(); g.arc(r + x * r * 0.8, r + y * r * 0.8, 2.5, 0, 6.3); g.fill()
                            if (calls) { g.fillStyle = d.missed ? "#e0405e" : h.accent; g.globalAlpha = 0.85
                                g.beginPath(); g.arc(r + x * r * 0.68, r + y * r * 0.68, Math.min(r * 0.075, 4 + Math.sqrt(calls) * 3.5), 0, 6.3); g.fill() }
                            if (sms) { g.fillStyle = "#19b6a5"; g.globalAlpha = 0.85
                                g.beginPath(); g.arc(r + x * r * 0.52, r + y * r * 0.52, Math.min(r * 0.06, 3 + Math.sqrt(sms) * 3), 0, 6.3); g.fill() }
                            g.globalAlpha = 1
                            if (a && i === a.today) { g.strokeStyle = h.ink; g.lineWidth = 2; g.beginPath(); g.arc(r + x * r * 0.8, r + y * r * 0.8, 7, 0, 6.3); g.stroke() }
                            else if (!past) { g.fillStyle = h.card; g.beginPath(); g.arc(r + x * r * 0.8, r + y * r * 0.8, 1.5, 0, 6.3); g.fill() }
                        } } } }
            Column { anchors.centerIn: parent; spacing: 0
                Text { anchors.horizontalCenter: parent.horizontalCenter; color: h.ink; font.pixelSize: 64; font.bold: true; text: h.facts[h.fact][0] }
                Text { anchors.horizontalCenter: parent.horizontalCenter; color: h.soft; font.pixelSize: 19; text: h.facts[h.fact][1] } }
        }
        // clock
        Item { anchors.fill: parent; visible: h.shown === 1
            Canvas { id: hands; anchors.fill: parent
                property date t: h.now; onTChanged: requestPaint()
                onPaint: { var g = getContext("2d"), r = width / 2; g.reset(); g.lineCap = "round"
                    var hr = (t.getHours() % 12 + t.getMinutes() / 60) / 12 * 2 * Math.PI - Math.PI / 2, mi = t.getMinutes() / 60 * 2 * Math.PI - Math.PI / 2
                    g.strokeStyle = h.ink; g.lineWidth = 9; g.beginPath(); g.moveTo(r, r); g.lineTo(r + Math.cos(hr) * r * 0.42, r + Math.sin(hr) * r * 0.42); g.stroke()
                    g.strokeStyle = h.accent; g.lineWidth = 6; g.beginPath(); g.moveTo(r, r); g.lineTo(r + Math.cos(mi) * r * 0.62, r + Math.sin(mi) * r * 0.62); g.stroke()
                    g.fillStyle = h.ink; g.beginPath(); g.arc(r, r, 9, 0, 6.3); g.fill() } }
            Text { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.66; color: h.soft; font.pixelSize: 20; text: Qt.formatDate(h.now, "ddd d MMM") }
        }
        // what plays
        Item { anchors.fill: parent; visible: h.shown === 2
            readonly property string pic: !h.n ? "" : /^https?:/.test(h.n.cover || "") ? h.n.cover : /^(file|https?|image):/.test(h.n.art || "") ? h.n.art : ""
            Rectangle { id: sq; width: parent.width * 0.5; height: width; radius: 18; anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.15
                color: pic.status === Image.Ready ? "#ffffff" : h.accent; clip: true
                Image { id: pic; anchors.fill: parent; anchors.margins: h.n && h.n.cover ? 0 : 10; fillMode: Image.PreserveAspectFit; asynchronous: true; source: parent.parent.pic; sourceSize.width: 400 }
                Image { visible: pic.status !== Image.Ready; anchors.centerIn: parent; width: parent.width * 0.6; height: width; sourceSize.width: 200; sourceSize.height: 200; source: "radio.svg" } }
            Text { anchors { top: sq.bottom; topMargin: 10; horizontalCenter: parent.horizontalCenter } width: parent.width * 0.7; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                color: h.ink; font.pixelSize: 22; font.bold: true; text: h.n ? (h.n.song || h.n.title || "") : "" }
        }
        // speed
        Item { anchors.fill: parent; visible: h.shown === 3
            Rectangle {            // the limit of this road (OpenStreetMap), when known
                visible: h.gps && h.gps.limit > 0; width: parent.width * 0.17; height: width; radius: width / 2
                anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.13
                color: "white"; border.color: h.gps && h.gps.limitEstimated ? "#9aa3ab" : "#e0303a"; border.width: width * 0.12
                Text { anchors.centerIn: parent; color: "#111"; font.pixelSize: parent.width * 0.42; font.bold: true; text: h.gps ? h.gps.limit : "" } }
            Text { anchors.centerIn: parent; anchors.verticalCenterOffset: -2; color: h.gps && h.gps.over ? "#e0303a" : h.ink; font.pixelSize: 96; font.bold: true
                text: h.gps && h.gps.kmh >= 0 ? Math.round(h.gps.kmh) : "–" }
            Text { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.68; color: h.soft; font.pixelSize: 24; text: "km/h" }
        }
        // speed camera ahead (OpenStreetMap)
        Item { anchors.fill: parent; visible: h.shown === 4
            readonly property var a: h.alert || ({dist: 0, max: 0, kind: "fixed", over: false})
            Rectangle { id: sign; width: parent.width * 0.3; height: width; radius: width / 2; anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.14
                color: "white"; border.color: "#e0303a"; border.width: width * 0.11; visible: parent.a.max > 0
                Text { anchors.centerIn: parent; color: "#111"; font.pixelSize: parent.width * 0.42; font.bold: true; text: parent.parent.a.max } }
            Canvas { width: parent.width * 0.3; height: width * 0.8; anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.16; visible: parent.a.max === 0
                property color k: h.ink; onKChanged: requestPaint()
                onPaint: { var g = getContext("2d"), W = width, H = height; g.reset(); g.fillStyle = k
                    g.fillRect(W * 0.1, H * 0.25, W * 0.6, H * 0.5); g.beginPath(); g.arc(W * 0.4, H * 0.5, H * 0.17, 0, 6.3); g.fillStyle = "#e0303a"; g.fill()
                    g.fillStyle = k; g.fillRect(W * 0.7, H * 0.38, W * 0.2, H * 0.24); g.fillRect(W * 0.35, H * 0.75, W * 0.1, H * 0.25) } }
            Text { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.47; color: parent.a.over ? "#e0303a" : h.ink; font.pixelSize: parent.height * 0.17; font.bold: true
                text: parent.a.passed ? "✓" : parent.a.dist + " m" }
            Text { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.67; color: h.soft; font.pixelSize: 19
                text: parent.a.passed ? "just passed: keep the speed" : parent.a.kind === "avg" ? "average speed starts" : parent.a.kind === "avgend" ? "average speed ends" : "speed camera" }
            Text { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.75; color: parent.a.over ? "#e0303a" : h.soft; font.pixelSize: 19; font.bold: parent.a.over
                text: h.gps && h.gps.kmh >= 0 ? Math.round(h.gps.kmh) + " km/h" : "" }
            Text { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.84; color: h.line; font.pixelSize: 12; text: "© OpenStreetMap" }
        }
        // next turn (Pure Maps)
        Item { anchors.fill: parent; visible: h.shown === 5
            readonly property var v: h.nav || ({})
            Rectangle { id: turnBox; width: parent.width * 0.3; height: width; radius: 18; color: "#1c2228"
                anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.12
                Image { id: turnIcon; anchors.fill: parent; anchors.margins: parent.width * 0.1; fillMode: Image.PreserveAspectFit; smooth: true
                    sourceSize.width: 200; sourceSize.height: 200; source: parent.parent.v.iconUrl || "" }
                Text { visible: turnIcon.status !== Image.Ready && (parent.parent.v.icon || "") !== ""; anchors.centerIn: parent; color: "white"; font.pixelSize: parent.width * 0.4; font.bold: true
                    text: { var i = parent.parent.v.icon || ""; return /left/.test(i) ? "\u2190" : /right/.test(i) ? "\u2192" : /arrive/.test(i) ? "\u2691" : /round/.test(i) ? "\u21bb" : "\u2191" } } }
            Text { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.44; color: h.ink; font.pixelSize: parent.height * 0.15; font.bold: true
                text: (parent.v.manDist && parent.v.manDist !== "-" ? parent.v.manDist : "") + (parent.v.roundaboutExit > 0 ? "  \u00b7  exit " + parent.v.roundaboutExit : "") }
            Text { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.62; width: parent.width * 0.7; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                color: h.ink; font.pixelSize: 21; text: parent.v.street || parent.v.narrative || "" }
            Text { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.72; color: h.soft; font.pixelSize: 18
                text: (parent.v.destDist && parent.v.destDist !== "-" ? parent.v.destDist : "") + (parent.v.destEta && parent.v.destEta !== "-" ? "  \u00b7  " + parent.v.destEta : "") }
            Row { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.79; spacing: 12
                visible: h.gps !== null && h.gps.fix
                Rectangle {        // the limit of this road (OpenStreetMap), when known
                    visible: h.gps && h.gps.limit > 0; width: 44; height: 44; radius: 22; anchors.verticalCenter: parent.verticalCenter
                    color: "white"; border.color: h.gps && h.gps.limitEstimated ? "#9aa3ab" : "#e0303a"; border.width: 5
                    Text { anchors.centerIn: parent; color: "#111"; font.pixelSize: 18; font.bold: true; text: h.gps ? h.gps.limit : "" } }
                Text { anchors.verticalCenter: parent.verticalCenter; color: h.gps && h.gps.over ? "#e0303a" : h.ink; font.pixelSize: 28; font.bold: true
                    text: h.gps && h.gps.kmh >= 0 ? Math.round(h.gps.kmh) + " km/h" : "" } }
        }
        MouseArea {                // swipe: another view; tap on the music: its application
            anchors.fill: parent; property real sx: 0
            onPressed: sx = mouse.x
            onReleased: { var dx = mouse.x - sx
                if (h.shown === 4) return
                if (h.shown === 5) { h.open(h.nav.app || "pure-maps"); return }
                if (Math.abs(dx) > 40) { if (cfg.circle === "auto") cfg.circle = h.views[h.shown]; h.pick(h.views.indexOf(cfg.circle) + (dx < 0 ? 1 : -1)) }
                else if (h.shown === 2 && h.n) h.open(h.n.app)
                else if (h.shown === 0) h.fact = (h.fact + 1) % h.facts.length }
        }
    }
    Row { anchors { horizontalCenter: parent.horizontalCenter; top: c.bottom; topMargin: -26 } spacing: 10
        Repeater { model: h.views.length; Rectangle { width: 10; height: 10; radius: 5; color: h.shown === index ? h.accent : h.line } } }

    // bottom: sound, music, light and settings
    Rectangle {                    // home
        id: hm; x: 22; anchors { bottom: parent.bottom; bottomMargin: 14 } width: 62; height: 62; radius: 18; color: hmm.pressed ? h.accent : h.card; border.color: h.line
        Canvas { anchors.fill: parent; property color k: h.ink; onKChanged: requestPaint()
            onPaint: { var g = getContext("2d"); g.reset(); g.strokeStyle = k; g.lineWidth = 4; g.lineCap = "round"; g.lineJoin = "round"
                g.beginPath(); g.moveTo(15, 30); g.lineTo(31, 16); g.lineTo(47, 30); g.moveTo(20, 26); g.lineTo(20, 45); g.lineTo(42, 45); g.lineTo(42, 26); g.stroke() } }
        MouseArea { id: hmm; anchors.fill: parent; onClicked: { menu.visible = false; h.picking = -1; h.turn = 0; h.goHome() } } }
    Rectangle { id: eq; x: 96; anchors { bottom: parent.bottom; bottomMargin: 14 } width: 62; height: 62; radius: 18; color: em.pressed ? h.accent : h.card; border.color: h.line
        Row { anchors.centerIn: parent; spacing: 6; Repeater { model: [0.6, 0.15, 0.4]; Item { width: 8; height: 30
            Rectangle { width: 3; height: parent.height; color: h.soft; anchors.horizontalCenter: parent.horizontalCenter }
            Rectangle { width: 8; height: 5; radius: 2; color: h.ink; y: parent.height * modelData } } } }
        MouseArea { id: em; anchors.fill: parent; onClicked: h.sound() } }
    Item {
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 10 } width: h.width * 0.5; height: 68
        Text { anchors.horizontalCenter: parent.horizontalCenter; width: parent.width - 150; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
            color: h.ink; font.pixelSize: 22; font.bold: true; text: h.n ? (h.n.song || h.n.title) : "Nothing playing" }
        Text { anchors.horizontalCenter: parent.horizontalCenter; y: 30; width: parent.width - 150; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
            color: h.n && h.n.playing ? h.accent : h.soft; font.pixelSize: 18; text: h.n ? (h.n.song ? h.n.title : h.n.sub || "") : "" }
        Repeater { model: [["prev", 0], ["next", 1]]
            Rectangle { width: 56; height: 56; radius: 28; anchors.verticalCenter: parent.verticalCenter; x: modelData[1] ? parent.width - width : 0
                color: am.pressed ? h.accent : h.card; border.color: h.line; opacity: h.n && h.n.skip ? 1 : 0.4
                Text { anchors.centerIn: parent; color: h.ink; font.pixelSize: 26; text: modelData[1] ? "›" : "‹" }
                MouseArea { id: am; anchors.fill: parent; onClicked: h.order(modelData[0]) } } }
        MouseArea { x: 70; width: parent.width - 140; height: parent.height; onClicked: if (h.n) h.order(h.n.playing ? "pause" : "play") }
    }
    Row { anchors { right: parent.right; rightMargin: 22; bottom: parent.bottom; bottomMargin: 14 } spacing: 12
        Rectangle { width: 62; height: 62; radius: 18; color: tm.pressed ? h.accent : h.card; border.color: h.line
            Text { anchors.centerIn: parent; color: h.ink; font.pixelSize: 20; font.bold: true; text: cfg.theme === "fold" ? "UT" : cfg.theme === "auto" ? "AUTO" : h.day ? "☀" : "☾" }
            MouseArea { id: tm; anchors.fill: parent; onClicked: cfg.theme = ({fold: "auto", auto: "light", light: "dark", dark: "fold"})[cfg.theme] || "fold" } }
        Rectangle { width: 62; height: 62; radius: 18; color: sm.pressed || menu.visible ? h.accent : h.card; border.color: h.line
            Text { anchors.centerIn: parent; color: h.ink; font.pixelSize: 34; text: "⚙" }
            MouseArea { id: sm; anchors.fill: parent; onClicked: menu.visible = !menu.visible } }
    }
    // settings
    Rectangle {
        id: menu; visible: false; z: 5
        anchors { right: parent.right; rightMargin: 22; bottom: parent.bottom; bottomMargin: 90 } width: col.width + 40; height: col.height + 30
        radius: 20; color: h.card; border.color: h.line
        Row { id: col; x: 20; y: 14; spacing: 24
        Column { spacing: 8
            Text { color: h.ink; font.pixelSize: 22; font.bold: true; text: "Circle" }
            Flow { width: 320; spacing: 8
                Repeater { model: [["auto", "Auto"], ["activity", "Calls, messages"], ["clock", "Clock"], ["playing", "Music"], ["speed", "Speed"]]
                    Rectangle { width: modelData[0] === "activity" ? 312 : 150; height: 52; radius: 14; color: cfg.circle === modelData[0] ? h.accent : h.bg
                        Text { anchors.centerIn: parent; color: cfg.circle === modelData[0] ? "white" : h.ink; font.pixelSize: 20; text: modelData[1] }
                        MouseArea { anchors.fill: parent; onClicked: cfg.circle = modelData[0] } } } }
        }
        Column { spacing: 8
            Text { color: h.ink; font.pixelSize: 22; font.bold: true; text: "Speed cameras" + (h.gps && h.gps.camsTotal > 0 ? "  (" + h.gps.camsTotal + ")" : "") }
            Flow { width: 320; spacing: 8
                Repeater { model: [[true, "Warn me"], [false, "Off"]]
                    Rectangle { width: 150; height: 52; radius: 14; color: cfg.radar === modelData[0] ? h.accent : h.bg
                        Text { anchors.centerIn: parent; color: cfg.radar === modelData[0] ? "white" : h.ink; font.pixelSize: 20; text: modelData[1] }
                        MouseArea { anchors.fill: parent; onClicked: cfg.radar = modelData[0] } } } }
            Text { color: h.ink; font.pixelSize: 22; font.bold: true; text: "Speed limit" }
            Flow { width: 320; spacing: 8
                Repeater { model: [[true, "Beep"], [false, "Off"]]
                    Rectangle { width: 150; height: 52; radius: 14; color: cfg.limitBeep === modelData[0] ? h.accent : h.bg
                        Text { anchors.centerIn: parent; color: cfg.limitBeep === modelData[0] ? "white" : h.ink; font.pixelSize: 20; text: modelData[1] }
                        MouseArea { anchors.fill: parent; onClicked: cfg.limitBeep = modelData[0] } } } }
            Text { color: h.ink; font.pixelSize: 22; font.bold: true; text: "Light" }
            Flow { width: 320; spacing: 8
                Repeater { model: [["fold", "Like the phone"], ["auto", "By the time"], ["light", "Light"], ["dark", "Dark"]]
                    Rectangle { width: 150; height: 52; radius: 14; color: cfg.theme === modelData[0] ? h.accent : h.bg
                        Text { anchors.centerIn: parent; color: cfg.theme === modelData[0] ? "white" : h.ink; font.pixelSize: 20; text: modelData[1] }
                        MouseArea { anchors.fill: parent; onClicked: cfg.theme = modelData[0] } } } }
        }
        Column { spacing: 8
            Text { color: h.ink; font.pixelSize: 22; font.bold: true; text: "Info" }
            Repeater { model: [["help", "Help"], ["about", "About"]]
                Rectangle { width: 150; height: 52; radius: 14; color: im.pressed ? h.accent : h.bg
                    Text { anchors.centerIn: parent; color: h.ink; font.pixelSize: 20; text: modelData[1] }
                    MouseArea { id: im; anchors.fill: parent; onClicked: { menu.visible = false; h.info = modelData[0] } } } }
        }
        }
    }
    // help and about
    Rectangle {
        visible: h.info !== ""; z: 7; anchors.fill: parent; color: "#99000000"
        MouseArea { anchors.fill: parent }
        Rectangle { anchors.centerIn: parent; width: parent.width * 0.8; height: parent.height - 40; radius: 20; color: h.card; border.color: h.line
            Text { x: 24; y: 18; color: h.ink; font.pixelSize: 26; font.bold: true
                text: h.info === "about" ? "About" : cfg.welcomed ? "Help" : "Welcome: how it works" }
            Rectangle { anchors { right: parent.right; rightMargin: 14; top: parent.top; topMargin: 10 } width: 110; height: 52; radius: 14; color: cm.pressed ? h.accent : h.bg
                Text { anchors.centerIn: parent; color: h.ink; font.pixelSize: 20; text: "Close" }
                MouseArea { id: cm; anchors.fill: parent; onClicked: { cfg.welcomed = true; h.info = "" } } }
            Flickable { id: infoView; x: 24; y: 76; width: parent.width - 48; height: parent.height - 92; contentHeight: infoText.height; clip: true
                Text { id: infoText; width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.StyledText; color: h.ink; font.pixelSize: 20; lineHeight: 1.15
                    text: h.info === "about" ? h.aboutText : h.helpText } }
            Connections { target: h; function onInfoChanged() { infoView.contentY = 0 } }
        }
    }
    // long press on a button: which application goes there
    Rectangle {
        visible: h.picking >= 0; z: 6; anchors.fill: parent; color: "#99000000"
        MouseArea { anchors.fill: parent; onClicked: h.picking = -1 }
        Rectangle { anchors.centerIn: parent; width: parent.width * 0.7; height: Math.min(parent.height - 40, pk.height + 90); radius: 20; color: h.card; border.color: h.line
            Text { x: 24; y: 18; color: h.ink; font.pixelSize: 24; font.bold: true; text: "Application for this button" }
            Flickable { x: 20; y: 64; width: parent.width - 40; height: parent.height - 80; contentHeight: pk.height; clip: true
                Flow { id: pk; width: parent.width; spacing: 10
                    Repeater { model: h.apps
                        Rectangle { width: (pk.width - 20) / 3; height: 64; radius: 14; color: h.picking >= 0 && h.slotKey(h.picking) === modelData.key ? h.accent : h.bg
                            Rectangle { x: 8; anchors.verticalCenter: parent.verticalCenter; width: 48; height: 48; radius: 24; color: modelData.color
                                Image { anchors.centerIn: parent; width: 30; height: 30; sourceSize.width: 60; sourceSize.height: 60; source: modelData.icon || "" } }
                            Text { x: 66; width: parent.width - 72; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; color: h.ink; font.pixelSize: 20; text: modelData.name }
                            MouseArea { anchors.fill: parent; onClicked: h.choose(h.picking, modelData.key) } } } } } }
    }
}
