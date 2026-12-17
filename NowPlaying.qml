import QtQuick 2.12

// Music card with two pages, changed with a swipe: what is playing, and the list
// of favourite stations.
Rectangle {
    id: t
    radius: 20; color: "#1b2026"; clip: true
    property var n: null           // {app, key, title, sub, art, playing, skip}
    property var openers: []       // buttons while nothing plays: {key, name, color}
    property var stations: []      // {key, name, logo}
    signal order(string c)
    signal tapped(string app)
    signal station(string key)
    signal sound()                 // equalizer

    readonly property bool hasCover: n !== null && /^https?:/.test(n.cover || "")
    ListView {
        id: pages
        anchors { fill: parent; bottomMargin: 26 }
        orientation: ListView.Horizontal; snapMode: ListView.SnapOneItem; highlightRangeMode: ListView.StrictlyEnforceRange
        highlightMoveDuration: 200; boundsBehavior: Flickable.StopAtBounds; cacheBuffer: 2000
        model: 2
        delegate: Loader { width: pages.width; height: pages.height; sourceComponent: index ? list : playing }
    }
    Row {                          // which page
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 9 } spacing: 12
        Repeater { model: 2; Rectangle { width: 10; height: 10; radius: 5; color: pages.currentIndex === index ? "white" : "#56616b" } }
        }

    Component {
        id: playing
        Item {
            Item {
                visible: t.n !== null; anchors.fill: parent
                Rectangle {
                    id: cover; y: 16; width: 140; height: 140; radius: 18; anchors.horizontalCenter: parent.horizontalCenter
                    color: img.status === Image.Ready ? "#f6f7f8" : "#e95420"; clip: true
                    Image { id: img; anchors { fill: parent; margins: t.n && t.n.app === "radio" && !t.hasCover ? 10 : 0 } asynchronous: true; smooth: true; fillMode: Image.PreserveAspectFit
                        source: t.hasCover ? t.n.cover : t.n && /^(file|https?|image):/.test(t.n.art || "") ? t.n.art : "" }
                    Image { visible: img.status !== Image.Ready; anchors.centerIn: parent; width: 88; height: 88; sourceSize.width: 88; sourceSize.height: 88; source: "radio.svg" }
                }
                Text { id: title; anchors { left: parent.left; right: parent.right; margins: 14 } y: 166; horizontalAlignment: Text.AlignHCenter; color: "white"; font.pixelSize: 28; maximumLineCount: t.n && t.n.song ? 1 : 2; wrapMode: Text.Wrap; elide: Text.ElideRight; lineHeight: 0.9; text: t.n ? t.n.title : "" }
                Text { anchors { left: parent.left; right: parent.right; margins: 14; top: title.bottom; topMargin: 4 } horizontalAlignment: Text.AlignHCenter; color: t.n && t.n.playing ? "#6fdc8c" : "#c3cad1"; font.pixelSize: 22; maximumLineCount: 3; wrapMode: Text.Wrap; elide: Text.ElideRight; text: t.n ? t.n.song || t.n.sub : "" }
                MouseArea { width: parent.width; height: parent.height - 116; onClicked: t.tapped(t.n.app) }
                SoundButton { anchors { right: parent.right; top: parent.top; margins: 10 } width: 52; height: 52; onTapped: t.sound() }
                Row {
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 10 }
                    spacing: 14
                    Repeater {
                        model: 3   // fixed: building the buttons anew during a touch lost it
                        Rectangle {
                            property bool mid: index === 1
                            property string what: index === 0 ? "prev" : index === 2 ? "next" : t.n && t.n.playing ? "pause" : "play"
                            opacity: mid || (t.n && t.n.skip) ? 1 : 0.3
                            width: mid ? 92 : 76; height: 92; radius: 24; color: b.pressed ? "#e95420" : mid ? "#3a434c" : "#2a3138"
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
                        }
                    }
                }
            }
            Column {
                visible: t.n === null; anchors.centerIn: parent; spacing: 14
                Text { anchors.horizontalCenter: parent.horizontalCenter; color: "#c3cad1"; font.pixelSize: 24; text: "Nothing playing" }
                Repeater {
                    model: t.openers
                    Rectangle {
                        width: t.width - 48; height: 72; radius: 18; color: o.pressed ? Qt.lighter(modelData.color, 1.4) : modelData.color
                        Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 28; text: modelData.name }
                        MouseArea { id: o; anchors.fill: parent; onClicked: t.tapped(modelData.key) }
                    }
                }
            }
        }
    }
    Component {
        id: list
        Item {
            Text { x: 18; y: 12; color: "#c3cad1"; font.pixelSize: 22; text: "Stations" }
            Text { visible: t.stations.length === 0; anchors { fill: parent; margins: 24 } verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                color: "#c3cad1"; font.pixelSize: 24; text: "Open Radio once to fill this list" }
            ListView {
                anchors { fill: parent; topMargin: 46; leftMargin: 8; rightMargin: 8 }
                clip: true; spacing: 6; model: t.stations.length
                delegate: Rectangle {
                    property var s: t.stations[index]
                    property bool on: t.n !== null && t.n.app === "radio" && s !== undefined && t.n.key === s.key
                    width: parent ? parent.width : 0; height: 64; radius: 12; color: a.pressed ? "#e95420" : on ? "#2e4a3a" : "#262d34"
                    Rectangle { x: 6; width: 52; height: 52; radius: 8; anchors.verticalCenter: parent.verticalCenter; color: pic.status === Image.Ready ? "#f6f7f8" : "#e95420"
                        Image { id: pic; anchors { fill: parent; margins: 4 } asynchronous: true; smooth: true; fillMode: Image.PreserveAspectFit; sourceSize.width: 96
                            property string kept: s ? Qt.resolvedUrl("run/logos/" + s.key.replace(/[^a-z0-9]/g, "_").slice(0, 60) + ".png") : ""
                            property bool online: false
                            source: online && s ? s.logo : kept
                            onStatusChanged: if (status === Image.Error && !online && s && s.logo) online = true }
                        Image { visible: pic.status !== Image.Ready; anchors.centerIn: parent; width: 34; height: 34; sourceSize.width: 34; sourceSize.height: 34; source: "radio.svg" }
                    }
                    Text { anchors { left: parent.left; leftMargin: 70; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter } color: "white"; font.pixelSize: 24; maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight; lineHeight: 0.85; text: s ? s.name : "" }
                    MouseArea { id: a; anchors.fill: parent; onClicked: t.station(s.key) }
                }
            }
        }
    }
}
