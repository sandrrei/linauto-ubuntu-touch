import QtQuick 2.12
import QtQuick.Window 2.12
import "sizes.js" as Size

// Phone on the car screen: recent calls, contacts and a keypad. A tap chooses,
// a second tap on the green bar calls: no call by a slip of the finger. The
// call itself runs on the phone (oFono, through panel.py); its sound and the
// answer/decline screen come from the car's own Bluetooth hands-free.
Window {
    id: w
    visible: true
    width: 936; height: 552
    color: "#111417"
    title: "Phone"
    readonly property string link: { var a = Qt.application.arguments.filter(function (x) { return x.indexOf("panel=") === 0 }); return a.length ? a[0].slice(6) : "" }
    property int tab: 0                 // 0 recent, 1 contacts, 2 keypad
    property var people: []             // {name, numbers, fav}
    property var recent: []             // {number, time, kind: in/out/missed}
    property string query: ""
    property string letter: ""
    property string dialed: ""
    property var chosen: null           // {name, number}
    property string note: ""
    property bool calling: false

    function ask(path, ready) {
        if (!link) { if (ready) ready(null); return }
        var x = new XMLHttpRequest()
        x.onreadystatechange = function () {
            if (x.readyState !== XMLHttpRequest.DONE) return
            var o = null; try { o = JSON.parse(x.responseText) } catch (e) {}
            if (ready) ready(o)
        }
        x.open("GET", link + path); x.send()
    }
    function digits(n) { return (n || "").replace(/[^0-9+]/g, "") }
    function tail(n) { var d = digits(n).replace(/^\+/, ""); return d.slice(-9) }
    function nameOf(number) {
        var t = tail(number); if (t.length < 6) return ""
        for (var i = 0; i < people.length; i++) for (var k = 0; k < people[i].numbers.length; k++) if (tail(people[i].numbers[k]) === t) return people[i].name
        return ""
    }
    function plain(s) { return s.toLowerCase().replace(/[áàâã]/g, "a").replace(/[éê]/g, "e").replace(/í/g, "i").replace(/[óôõ]/g, "o").replace(/ú/g, "u").replace(/ç/g, "c") }
    readonly property var shown: {
        var q = plain(query.trim()), l = letter
        return people.filter(function (p) {
            var n = plain(p.name)
            if (q) return n.indexOf(q) >= 0 || p.numbers.some(function (x) { return digits(x).indexOf(q) >= 0 })
            if (l) return l === "#" ? !/^[a-z]/.test(n) : n.charAt(0) === l
            return true
        })
    }
    function choose(name, number) { chosen = { name: name, number: number }; note = "" }
    property var sims: []              // two SIMs and no default: which one
    function call(modem) {
        if (!chosen) return
        var c = chosen; calling = true; note = "Calling " + (c.name || c.number) + "…"
        console.log("PHONE call")
        ask("/call?n=" + encodeURIComponent(digits(c.number)) + (modem ? "&m=" + encodeURIComponent(modem) : ""), function (o) {
            calling = false
            if (o && o.choose) { sims = o.choose; note = "Which SIM?"; return }
            note = o && o.ok ? "Call started: talk on the car" : "Could not call" + (o && o.error ? ": " + o.error : "")
            if (o && o.ok) { chosen = null; dialed = ""; again.start() }
        })
    }
    Timer { id: again; interval: 8000; onTriggered: loadRecent() }
    function loadRecent() { ask("/calls", function (o) { if (o && o.calls) recent = o.calls; else if (o && o.error) note = o.error }) }
    function search() {
        tab = 1; field.forceActiveFocus(); field.text = ""; letter = ""
        if (link) ask("/kb")              // opens the keyboard of the car screen
    }
    Loader {
        id: src
        source: "ContactsSource.qml"
        onStatusChanged: if (status === Loader.Error) { w.note = "Contacts cannot be read here"; console.log("PHONE no QtContacts") }
    }
    Connections { target: src.item; ignoreUnknownSignals: true; function onContactsChanged() { fill.restart() } }
    Timer { id: fill; interval: 600; onTriggered: { w.people = src.item.list(); console.log("PHONE contacts " + w.people.length) } }
    Component.onCompleted: {
        loadRecent()
        if (Qt.application.arguments.indexOf("demo") >= 0) {      // for the PC
            people = [{ name: "Ana Silva", numbers: ["+351 910 000 001"], fav: true }, { name: "Bruno Costa", numbers: ["+351 910 000 002", "210 000 003"], fav: false },
                      { name: "Carla Dias", numbers: ["910 000 004"], fav: false }, { name: "Mãe", numbers: ["+351 910 000 005"], fav: true }]
            recent = [{ number: "+351910000001", time: Date.now() / 1000 - 600, kind: "missed" }, { number: "910000004", time: Date.now() / 1000 - 7200, kind: "out" },
                      { number: "+351210000006", time: Date.now() / 1000 - 90000, kind: "in" }]
        }
    }

    Item {
        width: w.width / Size.phone; height: w.height / Size.phone; scale: Size.phone; transformOrigin: Item.TopLeft
        // tabs
        Row {
            id: tabs; x: 20; y: 16; spacing: 14
            Repeater { model: ["Recent", "Contacts", "Keypad"]
                Rectangle { width: 230; height: 90; radius: 22; color: w.tab === index ? "#2e7d4f" : tb.pressed ? "#38424c" : "#232a31"
                    Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 38; text: modelData }
                    MouseArea { id: tb; anchors.fill: parent; onClicked: { w.tab = index; w.chosen = null; if (index === 0) w.loadRecent() } } } }
            Rectangle { width: 90; height: 90; radius: 22; color: sb.pressed ? "#e95420" : "#232a31"
                Canvas { anchors.centerIn: parent; width: 48; height: 48
                    onPaint: { var c = getContext("2d"); c.strokeStyle = "white"; c.lineWidth = 6; c.beginPath(); c.arc(20, 20, 14, 0, 6.3); c.stroke(); c.beginPath(); c.moveTo(31, 31); c.lineTo(45, 45); c.stroke() } }
                MouseArea { id: sb; anchors.fill: parent; onClicked: w.search() } }
        }
        Text { anchors { right: parent.right; rightMargin: 24; verticalCenter: tabs.verticalCenter } color: "#c3cad1"; font.pixelSize: 28
            text: w.note || (w.tab === 1 ? w.shown.length + " contacts" : "") }

        // ---- recent calls
        ListView {
            id: rec
            visible: w.tab === 0
            anchors { left: parent.left; right: parent.right; top: tabs.bottom; bottom: bar.top; margins: 20 }
            clip: true; spacing: 10; model: w.recent
            delegate: Rectangle {
                width: rec.width; height: 104; radius: 18; color: rm.pressed || (w.chosen && w.chosen.number === modelData.number) ? "#2e4a3a" : "#1e242a"
                property string who: w.nameOf(modelData.number)
                Text { x: 26; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 44; color: modelData.kind === "missed" ? "#ff6b6b" : "#9fd3ae"
                    text: modelData.kind === "in" ? "↙" : modelData.kind === "missed" ? "✕" : "↗" }
                Column { x: 100; anchors.verticalCenter: parent.verticalCenter
                    Text { color: modelData.kind === "missed" ? "#ff8a8a" : "white"; font.pixelSize: 40; text: who || modelData.number }
                    Text { color: "#9aa5af"; font.pixelSize: 28; text: (who ? modelData.number + "  ·  " : "") + Qt.formatDateTime(new Date(modelData.time * 1000), "d MMM  hh:mm") } }
                MouseArea { id: rm; anchors.fill: parent; onClicked: w.choose(parent.who, modelData.number) }
            }
            Text { anchors.centerIn: parent; visible: !w.recent.length; color: "#9aa5af"; font.pixelSize: 34; text: "No recent calls" }
        }

        // ---- contacts
        Item {
            visible: w.tab === 1
            anchors { left: parent.left; right: parent.right; top: tabs.bottom; bottom: bar.top; margins: 20 }
            Rectangle { id: box; width: parent.width; height: w.query || field.activeFocus ? 80 : 0; visible: height > 0; radius: 16; color: "#232a31"; border.color: "#e95420"; border.width: 2
                TextInput { id: field; x: 20; width: parent.width - 100; anchors.verticalCenter: parent.verticalCenter; color: "white"; font.pixelSize: 38; clip: true; onTextChanged: w.query = text }
                Text { anchors { right: parent.right; rightMargin: 24; verticalCenter: parent.verticalCenter } color: "white"; font.pixelSize: 40; text: "×"
                    MouseArea { anchors.fill: parent; anchors.margins: -20; onClicked: { field.text = ""; field.focus = false } } } }
            Flow {
                id: abc; visible: !box.visible; width: parent.width; spacing: 6
                Repeater { model: ["", "a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "l", "m", "n", "o", "p", "r", "s", "t", "v", "#"]
                    Rectangle { width: modelData ? 64 : 110; height: 64; radius: 12; color: w.letter === modelData ? "#e95420" : lm.pressed ? "#38424c" : "#232a31"
                        Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 30; text: modelData ? modelData.toUpperCase() : "All" }
                        MouseArea { id: lm; anchors.fill: parent; onClicked: w.letter = modelData } } }
            }
            GridView {
                id: grid
                anchors { left: parent.left; right: parent.right; top: box.visible ? box.bottom : abc.bottom; bottom: parent.bottom; topMargin: 12 }
                clip: true; cellWidth: width / 2; cellHeight: 104; model: w.shown
                delegate: Item { width: grid.cellWidth; height: grid.cellHeight
                    Rectangle { anchors { fill: parent; rightMargin: 12; bottomMargin: 10 } radius: 18
                        color: cm.pressed || (w.chosen && w.chosen.name === modelData.name) ? "#2e4a3a" : "#1e242a"
                        Rectangle { x: 14; anchors.verticalCenter: parent.verticalCenter; width: 66; height: 66; radius: 33; color: Qt.hsla((modelData.name.charCodeAt(0) * 37 % 360) / 360, 0.45, 0.4, 1)
                            Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 32; text: modelData.name.charAt(0).toUpperCase() } }
                        Text { x: 96; width: parent.width - 110; anchors.verticalCenter: parent.verticalCenter; color: "white"; font.pixelSize: 36; elide: Text.ElideRight
                            text: (modelData.fav ? "★ " : "") + modelData.name }
                        MouseArea { id: cm; anchors.fill: parent
                            onClicked: { if (modelData.numbers.length === 1) w.choose(modelData.name, modelData.numbers[0]); else { pick.who = modelData; pick.visible = true } } } } }
            }
        }

        // ---- keypad
        Item {
            visible: w.tab === 2
            anchors { left: parent.left; right: parent.right; top: tabs.bottom; bottom: bar.top; margins: 20 }
            Text { id: num; anchors.horizontalCenter: parent.horizontalCenter; color: "white"; font.pixelSize: 64; text: w.dialed || " " }
            Grid {
                anchors { horizontalCenter: parent.horizontalCenter; top: num.bottom; topMargin: 10 } columns: 4; spacing: 12
                Repeater { model: ["1", "2", "3", "⌫", "4", "5", "6", "+", "7", "8", "9", "*", "", "0", "#", ""]
                    Rectangle { width: 170; height: 96; radius: 20; visible: modelData !== ""; color: km.pressed ? "#e95420" : "#232a31"
                        Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 50; text: modelData }
                        MouseArea { id: km; anchors.fill: parent; onClicked: {
                            w.dialed = modelData === "⌫" ? w.dialed.slice(0, -1) : (w.dialed + modelData).slice(0, 20)
                            if (w.dialed.length >= 3) w.choose(w.nameOf(w.dialed), w.dialed); else w.chosen = null } } } }
            }
        }

        // ---- choose among several numbers
        Rectangle {
            id: pick
            property var who: null
            visible: false; z: 5; anchors.fill: parent; color: "#e6111417"
            MouseArea { anchors.fill: parent; onClicked: pick.visible = false }
            Column { anchors.centerIn: parent; spacing: 14
                Text { color: "white"; font.pixelSize: 44; text: pick.who ? pick.who.name : "" }
                Repeater { model: pick.who ? pick.who.numbers : []
                    Rectangle { width: 640; height: 96; radius: 20; color: nm.pressed ? "#2e7d4f" : "#232a31"
                        Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 40; text: modelData }
                        MouseArea { id: nm; anchors.fill: parent; onClicked: { w.choose(pick.who.name, modelData); pick.visible = false } } } } }
        }

        // ---- which SIM: with the card and the eSIM both on, every call asks
        Rectangle {
            visible: w.sims.length > 0; z: 6; anchors.fill: parent; color: "#ee111417"
            MouseArea { anchors.fill: parent; onClicked: w.sims = [] }
            Column { anchors.centerIn: parent; spacing: 16
                Text { anchors.horizontalCenter: parent.horizontalCenter; color: "white"; font.pixelSize: 44; text: "Call with" }
                Repeater { model: w.sims
                    Rectangle { width: 640; height: 110; radius: 24; color: sm.pressed ? "#3fa66b" : "#2e8b57"
                        Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 44; text: modelData.name + (modelData.default ? "  (default)" : "") }
                        MouseArea { id: sm; anchors.fill: parent; onClicked: { var m = modelData.path; w.sims = []; w.call(m) } } } } }
        }

        // ---- call bar: the second tap calls
        Rectangle {
            id: bar
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 20 }
            height: w.chosen ? 120 : 0; visible: height > 0; radius: 24; color: "#1b2a22"
            Rectangle { id: go; anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: no.left; rightMargin: 14 } radius: 24
                color: w.calling ? "#4b5b52" : gm.pressed ? "#3fa66b" : "#2e8b57"
                Text { anchors.centerIn: parent; width: parent.width - 40; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; color: "white"; font.pixelSize: 46
                    text: w.chosen ? "Call " + (w.chosen.name ? w.chosen.name + "  " + w.chosen.number : w.chosen.number) : "" }
                MouseArea { id: gm; anchors.fill: parent; enabled: !w.calling; onClicked: w.call("") } }
            Rectangle { id: no; width: 200; anchors { right: parent.right; top: parent.top; bottom: parent.bottom } radius: 24; color: xm.pressed ? "#7a2b2b" : "#3a2626"
                Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 40; text: "Cancel" }
                MouseArea { id: xm; anchors.fill: parent; onClicked: w.chosen = null } }
        }
    }
}
