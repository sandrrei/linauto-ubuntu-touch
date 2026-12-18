import QtQuick 2.12

// A phone call on the car screen: who, what happens, and big buttons.
// c: {path, number, state} from panel.py (oFono): incoming, waiting, dialing,
// alerting, active, held.
Rectangle {
    id: t
    property var c: null
    property string who: ""
    property double since: 0       // when the call was answered
    property date now: new Date()
    signal answer()
    signal hangup()
    color: "#0e1512"
    readonly property bool ringing: c !== null && (c.state === "incoming" || c.state === "waiting")
    onCChanged: if (c && c.state === "active" && !since) since = Date.now(); else if (!c) since = 0
    Timer { interval: 1000; running: t.visible; repeat: true; onTriggered: t.now = new Date() }
    function clock() { var s = Math.max(0, Math.floor((t.now.getTime() - t.since) / 1000)); return Math.floor(s / 60) + ":" + ("0" + s % 60).slice(-2) }
    MouseArea { anchors.fill: parent }
    Column {
        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: parent.height * 0.12 } spacing: 10
        Text { anchors.horizontalCenter: parent.horizontalCenter; color: "#9fd3ae"; font.pixelSize: 26
            text: !t.c ? "" : t.ringing ? "Incoming call" : t.c.state === "active" ? t.clock() : t.c.state === "held" ? "On hold" : "Calling…" }
        Text { anchors.horizontalCenter: parent.horizontalCenter; width: t.width - 60; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
            color: "white"; font.pixelSize: 52; font.bold: true; text: t.who || (t.c ? t.c.number || "Unknown number" : "") }
        Text { anchors.horizontalCenter: parent.horizontalCenter; visible: t.who !== ""; color: "#c3cad1"; font.pixelSize: 28; text: t.c ? t.c.number : "" }
    }
    Row {
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: parent.height * 0.12 } spacing: 60
        Rectangle { visible: t.ringing; width: 220; height: 110; radius: 55; color: am.pressed ? "#3fa66b" : "#2e8b57"
            Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 34; text: "Answer" }
            MouseArea { id: am; anchors.fill: parent; onClicked: t.answer() } }
        Rectangle { width: 220; height: 110; radius: 55; color: hm.pressed ? "#e0453f" : "#c0392b"
            Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 34; text: t.ringing ? "Decline" : "Hang up" }
            MouseArea { id: hm; anchors.fill: parent; onClicked: t.hangup() } }
    }
}
