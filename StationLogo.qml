import QtQuick 2.12

// Logo of a station: the copy kept on the phone, else from the internet (and
// kept then). Without a usable logo the name is shown.
Rectangle {
    id: t
    property var station: null
    property bool big: false
    property bool selected: false
    signal tapped()
    readonly property string file: station ? Qt.resolvedUrl("run/logos/" + station.key.replace(/[^a-z0-9]/g, "_").slice(0, 60) + ".png") : ""
    property bool online: false
    property bool ready: img.status === Image.Ready && img.implicitWidth > 15
    onFileChanged: online = false
    radius: big ? 18 : 12
    color: area.pressed ? "#ffd9c9" : ready ? "#f6f7f8" : station ? w.color(station) : "#2c343d"
    border.width: selected ? 6 : 0; border.color: "#e95420"
    Image {
        id: img
        asynchronous: true; smooth: true; mipmap: t.big; cache: true
        sourceSize.width: t.big ? 260 : 96      // some sites have logos of thousands of points
        fillMode: Image.PreserveAspectFit
        anchors { fill: parent; margins: t.big ? 10 : 5; bottomMargin: t.big ? 38 : 5 }
        visible: t.ready
        source: !t.station ? "" : t.online ? t.station.logo : t.file
        onStatusChanged: {
            if (status === Image.Error && !t.online && t.station && t.station.logo) t.online = true
        }
    }
    // keeps a small copy for the next start and for times without network
    Item {                         // hidden: one point, behind everything
        z: -1; width: 1; height: 1; clip: true; anchors.centerIn: parent
        Image { id: copy; onStatusChanged: if (status === Image.Ready) keep.restart(); source: t.big && t.online && t.ready ? img.source : ""; fillMode: Image.PreserveAspectFit
            property real k: Math.min(1, 260 / Math.max(1, implicitWidth, implicitHeight))
            width: implicitWidth * k; height: implicitHeight * k; mipmap: true }
    }
    Timer { id: keep; interval: 600; onTriggered: if (copy.status === Image.Ready && copy.width > 8) {
        var to = t.file.toString().replace("file://", "")
        copy.grabToImage(function (r) { console.log("LOGO saved", t.station ? t.station.name : "", r.saveToFile(to)) }) } }
    Text {
        visible: t.big && t.ready
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 7; leftMargin: 8; rightMargin: 8 }
        horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
        color: "#20262c"; font.pixelSize: 24; text: t.station ? t.station.name : ""
    }
    Text {
        visible: !t.ready
        anchors { fill: parent; margins: 8 }
        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
        wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
        color: "white"; font.bold: true; font.pixelSize: t.big ? 28 : 24
        text: !t.station ? "" : t.big ? t.station.name : t.station.name.replace(/^r[aá]dio /i, "").slice(0, 2)
    }
    MouseArea { id: area; anchors.fill: parent; enabled: t.big; onClicked: t.tapped() }
}
