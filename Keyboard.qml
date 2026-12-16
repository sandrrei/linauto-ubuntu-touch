import QtQuick 2.12

// Keyboard on the car screen. typed() carries the evdev code of the key.
Rectangle {
    id: k
    signal typed(int code, bool shift)
    signal hide()
    property bool upper: false
    color: "#171b20"
    // [label, code, width]
    property var rows: [
        [["1", 2], ["2", 3], ["3", 4], ["4", 5], ["5", 6], ["6", 7], ["7", 8], ["8", 9], ["9", 10], ["0", 11], ["delete", 14, 1.5]],
        [["q", 16], ["w", 17], ["e", 18], ["r", 19], ["t", 20], ["y", 21], ["u", 22], ["i", 23], ["o", 24], ["p", 25]],
        [["a", 30], ["s", 31], ["d", 32], ["f", 33], ["g", 34], ["h", 35], ["j", 36], ["k", 37], ["l", 38], ["ç", 39]],
        [["ABC", -1, 1.3], ["z", 44], ["x", 45], ["c", 46], ["v", 47], ["b", 48], ["n", 49], ["m", 50], [",", 51], [".", 52], ["space", 57, 2.2], ["enter", 28, 1.8], ["close", -2, 1.3]]]
    Column {
        anchors { fill: parent; margins: 6 }
        spacing: 6
        Repeater {
            model: k.rows
            Row {
                id: line
                property var keys: modelData
                property real units: keys.reduce(function (n, x) { return n + (x[2] || 1) }, 0)
                spacing: 6
                Repeater {
                    model: line.keys
                    Rectangle {
                        property bool letter: modelData[0].length === 1 && modelData[1] > 11 && modelData[1] < 51
                        width: (k.width - 12 - (line.keys.length - 1) * 6) * (modelData[2] || 1) / line.units
                        height: (k.height - 12 - 18) / 4
                        radius: 9
                        color: area.pressed ? "#e95420" : modelData[1] === 28 ? "#2e7d4f" : modelData[1] === -1 && k.upper ? "#5b6670" : modelData[0].length > 1 ? "#2a3138" : "#3a434c"
                        Text {
                            anchors.centerIn: parent; color: "white"
                            font.pixelSize: modelData[0].length > 1 ? 20 : 28
                            text: letter && k.upper ? modelData[0].toUpperCase() : modelData[0]
                        }
                        MouseArea {
                            id: area; anchors.fill: parent; anchors.margins: -3
                            onClicked: {
                                if (modelData[1] === -1) k.upper = !k.upper
                                else if (modelData[1] === -2) k.hide()
                                else { k.typed(modelData[1], letter && k.upper); if (letter) k.upper = false }
                            }
                        }
                        Timer {    // delete repeats while pressed
                            interval: 140; repeat: true; running: area.pressed && modelData[1] === 14
                            property int n: 0
                            onRunningChanged: n = 0
                            onTriggered: if (++n > 3) k.typed(14, false)
                        }
                    }
                }
            }
        }
    }
}
