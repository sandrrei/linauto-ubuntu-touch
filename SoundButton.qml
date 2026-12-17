import QtQuick 2.12

// Opens the equalizer: three sliders.
Rectangle {
    id: t
    property bool on: false
    signal tapped()
    width: 64; height: 64; radius: 16; color: a.pressed ? "#e95420" : on ? "#2e7d4f" : "#cc2c343d"
    Row {
        anchors.centerIn: parent; spacing: t.width * 0.1
        Repeater { model: [0.6, 0.15, 0.4]
            Item { width: t.width * 0.12; height: t.height * 0.56
                Rectangle { width: 4; height: parent.height; radius: 2; color: "#9aa5af"; anchors.horizontalCenter: parent.horizontalCenter }
                Rectangle { width: parent.width; height: t.height * 0.13; radius: 2; color: "white"; y: parent.height * modelData } } }
    }
    MouseArea { id: a; anchors.fill: parent; anchors.margins: -6; onClicked: t.tapped() }
}
