import QtQuick 2.12

Rectangle {
    id: t
    property var app
    property bool small: false
    signal tapped()
    signal held()
    radius: small ? 16 : 22
    color: area.pressed ? Qt.lighter(app.color, 1.4) : app.color
    Image {
        id: icon
        source: t.app.icon; asynchronous: true; smooth: true; fillMode: Image.PreserveAspectFit
        width: t.small ? 48 : t.height < 200 ? 76 : 96; height: width; sourceSize.width: 128; sourceSize.height: 128
        anchors.horizontalCenter: parent.horizontalCenter
        y: t.small ? (t.height - height) / 2 : t.height < 200 ? 18 : 34
    }
    Text {
        visible: !t.small || icon.status !== Image.Ready
        anchors.horizontalCenter: parent.horizontalCenter
        y: t.small ? (t.height - height) / 2 : t.height < 200 ? 104 : 146
        color: "white"; font.pixelSize: t.small ? 34 : 32
        text: t.small ? t.app.name.charAt(0) : t.app.name
    }
    MouseArea { id: area; anchors.fill: parent; onClicked: t.tapped(); onPressAndHold: t.held() }
}
