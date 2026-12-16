import QtQuick 2.12
import Qt.labs.settings 1.0

// Weather card. Data: Open-Meteo (no key). It only gets the position rounded
// to about 10 km.
Rectangle {
    id: t
    radius: 20; color: area.pressed ? "#2a323a" : "#1b2026"
    signal tapped()
    property var d: null
    property string note: "Waiting for location…"
    readonly property string host: { var a = Qt.application.arguments.filter(function (x) { return x.indexOf("weather=") === 0 }); return a.length ? a[0].slice(8) : "https://api.open-meteo.com" }
    Settings { id: store; fileName: "menu-linauto.conf"; category: "weather"; property string place: ""; property string last: ""; property double at: 0 }
    function sky(c, day) {
        if (c === 0) return [day ? "Sunny" : "Clear night", day ? "sun" : "moon"]
        if (c <= 2) return ["Partly cloudy", day ? "sun-cloud" : "cloud"]
        if (c === 3) return ["Cloudy", "cloud"]
        if (c <= 48) return ["Fog", "fog"]
        if (c <= 57) return ["Drizzle", "rain"]
        if (c <= 67) return ["Rain", "rain"]
        if (c <= 77) return ["Snow", "snow"]
        if (c <= 82) return ["Showers", "rain"]
        if (c <= 86) return ["Snow", "snow"]
        return ["Thunderstorm", "storm"]
    }
    function show(txt) { try { var j = JSON.parse(txt); if (j.current && j.hourly) { d = j; return true } } catch (e) {} return false }
    function load() {
        if (!store.place) return
        var x = new XMLHttpRequest()
        x.onreadystatechange = function () {
            if (x.readyState !== XMLHttpRequest.DONE) return
            if (t.show(x.responseText)) { store.last = x.responseText; store.at = Date.now(); t.note = ""; console.log("WEATHER received") }
            else { console.log("WEATHER no data, status", x.status); t.note = "No weather data"; soon.restart() }
        }
        x.open("GET", host + "/v1/forecast?" + store.place + "&current=temperature_2m,weather_code,is_day,wind_speed_10m&hourly=temperature_2m,weather_code,is_day&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max&timezone=auto&forecast_days=1&forecast_hours=7")
        x.send()
    }
    Timer { id: soon; interval: 60000; onTriggered: t.load() }
    Timer { interval: 900000; running: true; repeat: true; onTriggered: t.load() }
    Loader { id: where; source: "Position.qml"; onStatusChanged: if (status === Loader.Error) { console.log("WEATHER no position service"); t.note = "No location" }
        Connections { target: where.item; ignoreUnknownSignals: true
            function onFound(lat, lon) { var p = "latitude=" + lat.toFixed(1) + "&longitude=" + lon.toFixed(1)
                if (p !== store.place || Date.now() - store.at > 600000) { store.place = p; t.load() } } } }
    Component.onCompleted: { if (store.last && Date.now() - store.at < 3 * 3600000) show(store.last); load() }

    Text { visible: t.d === null; anchors { fill: parent; margins: 20 } wrapMode: Text.Wrap; verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignHCenter
        color: "#c3cad1"; font.pixelSize: 24; text: t.note }
    Item {
        visible: t.d !== null; anchors.fill: parent
        readonly property var c: t.d ? t.d.current : null
        readonly property var s: c ? t.sky(c.weather_code, c.is_day) : ["", ""]
        Image { x: 12; y: 10; width: 92; height: 92; sourceSize.width: 92; sourceSize.height: 92; source: parent.s[1] ? "weather/" + parent.s[1] + ".svg" : "" }
        Text { x: 112; y: 12; color: "white"; font.pixelSize: 62; text: parent.c ? Math.round(parent.c.temperature_2m) + "°" : "" }
        Text { x: 20; y: 100; width: parent.width - 40; elide: Text.ElideRight; color: "white"; font.pixelSize: 26; text: parent.s[0] }
        Text { x: 20; y: 134; width: parent.width - 40; elide: Text.ElideRight; color: "#c3cad1"; font.pixelSize: 20
            text: t.d && t.d.daily ? Math.round(t.d.daily.temperature_2m_max[0]) + "° / " + Math.round(t.d.daily.temperature_2m_min[0]) + "°   Rain " + (t.d.daily.precipitation_probability_max[0] || 0) + "%" : "" }
        Row {
            x: 12; y: 168; spacing: 0
            Repeater {
                model: t.d ? [2, 4, 6].filter(function (i) { return t.d.hourly.time.length > i }) : []
                Column {
                    width: (t.width - 24) / 3
                    Text { anchors.horizontalCenter: parent.horizontalCenter; color: "#c3cad1"; font.pixelSize: 18; text: t.d.hourly.time[modelData].slice(11, 16) }
                    Image { anchors.horizontalCenter: parent.horizontalCenter; width: 38; height: 38; sourceSize.width: 38; sourceSize.height: 38
                        source: "weather/" + t.sky(t.d.hourly.weather_code[modelData], t.d.hourly.is_day[modelData])[1] + ".svg" }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; color: "white"; font.pixelSize: 20; text: Math.round(t.d.hourly.temperature_2m[modelData]) + "°" }
                }
            }
        }
    }
    MouseArea { id: area; anchors.fill: parent; onClicked: t.tapped() }
}
