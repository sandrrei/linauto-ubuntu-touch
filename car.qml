import QtQuick 2.12
import QtQuick.Window 2.12

Window {
    id: w
    visible: true
    width: 800; height: 480
    color: "#101418"
    title: "linauto on Ubuntu Touch"
    property int taps: 0
    property date now: new Date()
    Timer { interval: 5000; running: true; repeat: true; onTriggered: w.now = new Date() }
    Text { x: 24; y: 16; color: "white"; font.pixelSize: 40; text: Qt.formatTime(w.now, "hh:mm") }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.22
        color: "white"; font.pixelSize: 36; text: "Ubuntu Touch"
    }
    Rectangle {
        anchors.centerIn: parent
        width: 360; height: 130; radius: 16
        color: area.pressed ? "#e95420" : "#2c3a47"
        Text {
            anchors.centerIn: parent; color: "white"; font.pixelSize: 30
            text: w.taps ? "Toques: " + w.taps : "Toca aqui"
        }
        MouseArea {
            id: area; anchors.fill: parent
            onClicked: { w.taps++; console.log("TAP", w.taps) }
        }
    }
}
