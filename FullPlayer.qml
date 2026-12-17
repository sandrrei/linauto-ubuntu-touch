import QtQuick 2.12

// What plays, on the whole screen: picture of the song (or logo of the station),
// song, artist and station.
Rectangle {
    id: t
    property var n: null           // see NowPlaying.qml; song and cover come from panel.py
    signal order(string c)
    signal tapped(string app)
    signal sound()
    signal close()
    color: "#0c0f11"
    readonly property bool radio: n !== null && n.app === "radio"
    readonly property string song: n && n.song ? n.song : ""
    readonly property int cut: song.indexOf(" - ")
    readonly property string top1: !n ? "" : !radio ? n.title : song ? (cut > 0 ? song.slice(cut + 3) : song) : n.title
    readonly property string top2: !n ? "" : !radio ? n.sub : song ? (cut > 0 ? song.slice(0, cut) : "") : n.sub
    readonly property bool covered: n !== null && /^https?:/.test(n.cover || "")
    MouseArea { anchors.fill: parent; onClicked: t.close() }
    Rectangle {
        id: art
        readonly property int gap: Math.round(t.height * 0.07)
        anchors { left: parent.left; leftMargin: gap; verticalCenter: parent.verticalCenter }
        width: Math.min(parent.width * 0.48, parent.height - 2 * gap); height: width
        radius: 24; clip: true; color: pic.status !== Image.Ready ? "#e95420" : t.radio && !t.covered ? "#f6f7f8" : "#1b2026"
        Image { id: pic; anchors { fill: parent; margins: t.radio && !t.covered ? art.width * 0.1 : 0 } asynchronous: true; smooth: true; fillMode: Image.PreserveAspectFit
            source: !t.n ? "" : t.covered ? t.n.cover : /^(file|https?|image):/.test(t.n.art || "") ? t.n.art : "" }
        Image { visible: pic.status !== Image.Ready; anchors.centerIn: parent; width: art.width * 0.6; height: width; sourceSize.width: 320; sourceSize.height: 320; source: "radio.svg" }
    }
    Item {
        anchors { left: art.right; leftMargin: 34; right: parent.right; rightMargin: 28; top: art.top; bottom: art.bottom }
        Row {
            anchors.right: parent.right; spacing: 14
            SoundButton { onTapped: t.sound() }
            Rectangle { width: 64; height: 64; radius: 16; color: x.pressed ? "#e95420" : "#2c343d"
                Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 40; text: "×" }
                MouseArea { id: x; anchors.fill: parent; onClicked: t.close() } }
        }
        Column {
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; verticalCenterOffset: -14 } spacing: 10
            Text { width: parent.width; color: "white"; font.pixelSize: 40; font.bold: true; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight; lineHeight: 0.95; text: t.top1 }
            Text { width: parent.width; visible: text !== ""; color: "#dfe4e8"; font.pixelSize: 30; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; text: t.top2 }
            Text { width: parent.width; visible: t.radio && t.song !== ""; color: t.n && t.n.playing ? "#6fdc8c" : "#c3cad1"; font.pixelSize: 24; elide: Text.ElideRight; text: t.n ? t.n.title + "  ·  " + t.n.sub : "" }
        }
        Row {
            anchors.bottom: parent.bottom; spacing: 18
            Repeater { model: 3
                Rectangle {
                    property bool mid: index === 1
                    property string what: index === 0 ? "prev" : index === 2 ? "next" : t.n && t.n.playing ? "pause" : "play"
                    opacity: mid || (t.n && t.n.skip) ? 1 : 0.3
                    width: mid ? 124 : 100; height: 92; radius: 26; color: b.pressed ? "#e95420" : mid ? "#3a434c" : "#2a3138"
                    Canvas {
                        anchors.centerIn: parent; width: 40; height: 40; property string k: parent.what
                        onKChanged: requestPaint()
                        onPaint: { var c = getContext("2d"); c.reset(); c.fillStyle = "white"
                            if (k === "pause") { c.fillRect(7, 4, 9, 32); c.fillRect(24, 4, 9, 32); return }
                            if (k === "prev") { c.translate(40, 0); c.scale(-1, 1) }
                            c.beginPath(); c.moveTo(6, 4); c.lineTo(k === "play" ? 36 : 28, 20); c.lineTo(6, 36); c.closePath(); c.fill()
                            if (k !== "play") c.fillRect(29, 4, 6, 32) }
                    }
                    MouseArea { id: b; anchors.fill: parent; anchors.margins: -4; onClicked: t.order(parent.what) }
                } }
        }
    }
}
