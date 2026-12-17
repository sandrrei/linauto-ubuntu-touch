import QtQuick 2.12

// Equalizer for everything the car plays (eq/parec.c). Ready-made sounds and one
// to set by hand; a changed slider always becomes "Custom".
Rectangle {
    id: t
    color: "#111417"
    property string link: ""
    property string name: "Flat"
    property var gains: [0, 0, 0, 0, 0]
    property var custom: [0, 0, 0, 0, 0]
    property bool known: false     // settings were read
    readonly property var sounds: [["Flat", [0, 0, 0, 0, 0]], ["Bass", [8, 4, 0, 0, 1]], ["Rock", [5, 2, -2, 2, 5]], ["Pop", [-1, 2, 4, 2, -1]],
        ["Latin", [5, 1, -1, 3, 4]], ["Jazz", [3, 1, -1, 1, 3]], ["Voice", [-6, -1, 4, 3, -2]], ["Custom", null]]
    signal close()
    onVisibleChanged: if (visible) read()
    function ask(q) {
        if (!link) return
        var x = new XMLHttpRequest()
        x.onreadystatechange = function () {
            if (x.readyState !== XMLHttpRequest.DONE) return
            var s; try { s = JSON.parse(x.responseText) } catch (e) { return }
            if (!q) { t.name = s.name; t.gains = s.gains; t.custom = s.custom; t.known = true }
        }
        x.open("GET", link + "/eq" + q); x.send()
    }
    function read() { ask("") }
    function choose(i) { name = sounds[i][0]; gains = sounds[i][1] || custom; send.restart() }
    function set(i, v) {
        v = Math.max(-12, Math.min(12, Math.round(v)))
        if (v === gains[i]) return
        var g = gains.slice(); g[i] = v; gains = g; custom = g; name = "Custom"; send.restart()
    }
    Timer { id: send; interval: 150; onTriggered: { console.log("SOUND", t.name, t.gains.join(" ")); t.ask("?j=" + encodeURIComponent(JSON.stringify({ name: t.name, gains: t.gains, custom: t.custom }))) } }
    MouseArea { anchors.fill: parent }

    Text { x: 28; y: 22; color: "white"; font.pixelSize: 36; text: "Sound" }
    Rectangle {
        anchors { right: parent.right; top: parent.top; margins: 18 } width: 110; height: 60; radius: 16; color: ok.pressed ? "#e95420" : "#2c343d"
        Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 26; text: "Close" }
        MouseArea { id: ok; anchors.fill: parent; onClicked: t.close() }
    }
    Grid {
        id: names
        x: 24; y: 96; columns: 4; spacing: 12
        property int cell: (t.width - 48 - 36) / 4
        Repeater { model: t.sounds.length
            Rectangle { width: names.cell; height: 64; radius: 16; color: pr.pressed || t.name === t.sounds[index][0] ? "#e95420" : "#232a31"
                Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 26; text: t.sounds[index][0] }
                MouseArea { id: pr; anchors.fill: parent; enabled: t.known; onClicked: t.choose(index) } } }
    }
    Row {
        id: sliders
        anchors { left: parent.left; right: parent.right; top: names.bottom; bottom: parent.bottom; leftMargin: 24; rightMargin: 24; topMargin: 18; bottomMargin: 14 }
        Repeater { model: ["80 Hz", "250 Hz", "1 kHz", "4 kHz", "10 kHz"]
            Item {
                id: band
                property int at: index
                property real g: t.gains[index]
                width: sliders.width / 5; height: sliders.height
                Text { anchors.horizontalCenter: parent.horizontalCenter; color: "white"; font.pixelSize: 24; text: (band.g > 0 ? "+" : "") + band.g }
                Item {
                    id: line; anchors { top: parent.top; bottom: parent.bottom; topMargin: 48; bottomMargin: 52; horizontalCenter: parent.horizontalCenter } width: 60
                    property real mid: height / 2
                    property real k: (1 - band.g / 12) * height / 2
                    Rectangle { width: 10; height: parent.height; radius: 5; color: "#2c343d"; anchors.horizontalCenter: parent.horizontalCenter }
                    Rectangle { width: 10; y: Math.min(line.k, line.mid); height: Math.abs(line.k - line.mid); color: "#e95420"; anchors.horizontalCenter: parent.horizontalCenter }
                    Rectangle { width: 34; height: 3; y: line.mid - 1; color: "#56616b"; anchors.horizontalCenter: parent.horizontalCenter }
                    Rectangle { width: 56; height: 30; radius: 10; y: line.k - 15; color: "white"; anchors.horizontalCenter: parent.horizontalCenter }
                }
                Text { anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom } color: "#c3cad1"; font.pixelSize: 22; text: modelData }
                MouseArea { anchors.fill: parent; enabled: t.known; preventStealing: true
                    function put(y) { t.set(band.at, 12 - 24 * (y - line.y) / line.height) }
                    onPressed: put(mouse.y); onPositionChanged: put(mouse.y) }
            }
        }
    }
}
