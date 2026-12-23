import QtQuick 2.12
import QtQuick.Window 2.12
import Qt.labs.settings 1.0
import "run/menu-data.js" as Data
import "sizes.js" as Size

Window {
    id: w
    visible: true
    width: 1024; height: 552
    color: "#111417"
    title: "menu"
    property var open: []          // open applications, the latest first
    property string starting: ""
    property date now: new Date()
    property bool keys: false      // keyboard shown
    property bool inApp: false
    // panel on the right: weather on top, music below. "wide" applications (the
    // map) hide it when they are touched; the button brings it back
    property bool tucked: false
    readonly property bool panel: store.panel && !tucked
    property bool full: false      // what plays, on the whole screen
    property bool appsPage: false  // all applications (the old home screen)
    property bool tuning: false    // equalizer
    function tune() {              // it is drawn in the home window
        if (inApp) { starting = ""; inApp = false; keys = false; tucked = false; console.log("MENU keyboard 0"); console.log("MENU home") }
        tuning = true
    }
    property var call: null        // a phone call (panel.py)
    property int before: -1        // application open when the call came
    property var names: ({})       // last 9 digits of a number: name
    onCallChanged: {
        if (call && !callShown) {
            before = inApp ? open[0] : -1
            if (inApp) { starting = ""; inApp = false; keys = false; tucked = false; console.log("MENU keyboard 0"); console.log("MENU home") }
            callShown = true
        } else if (!call && callShown) {
            callShown = false
            if (before >= 0) go(before)
        }
    }
    property bool callShown: false
    function nameOf(n) { var d = (n || "").replace(/[^0-9]/g, "").slice(-9); return d.length >= 6 ? names[d] || "" : "" }
    Loader {
        id: book; source: "ContactsSource.qml"
        onStatusChanged: if (status === Loader.Error) console.log("MENU no contacts")
    }
    Connections { target: book.item; ignoreUnknownSignals: true; function onContactsChanged() { fillNames.restart() } }
    Timer { id: fillNames; interval: 800; onTriggered: {
        var m = {}, l = book.item.list()
        l.forEach(function (p) { p.numbers.forEach(function (n) { var d = n.replace(/[^0-9]/g, "").slice(-9); if (d.length >= 6) m[d] = p.name }) })
        w.names = m } }
    property int touch: -1
    property var stations: []
    readonly property int panelWidth: panel && !keys ? Math.round(300 * Size.bars) : 0
    onPanelWidthChanged: console.log("MENU panel " + panelWidth)
    property var playing: null
    readonly property int railWidth: Math.round(88 * Size.bars)
    property int kb: -1
    Settings { id: store; fileName: "menu-linauto.conf"; property bool panel: true }
    Settings { id: radio; fileName: "radios-linauto.conf"; property string favourites: ""; property string lastKey: ""; property bool autoplay: true }     // only read
    Component.onCompleted: {
        console.log("MENU panel " + panelWidth); listen(0)
        try { if (radio.favourites) stations = JSON.parse(radio.favourites) } catch (e) {}
        if (radio.autoplay && radio.lastKey) autoplay.start(); else console.log("AUTOPLAY off: " + (radio.autoplay ? "no station played yet" : "autoplay=false"))
    }
    function tell(what) { var x = new XMLHttpRequest(); x.open("GET", Data.link + "/" + what); x.send() }
    function listen(v) {           // panel.py answers when there is news
        if (!Data.link) return
        var x = new XMLHttpRequest()
        x.onreadystatechange = function () {
            if (x.readyState !== XMLHttpRequest.DONE) return
            var s; try { s = JSON.parse(x.responseText) } catch (e) { again.v = 0; again.restart(); return }
            w.call = s.call || null
            w.playing = s.now; if (!s.now) w.full = false
            if (s.stations && JSON.stringify(s.stations) !== again.list) { again.list = JSON.stringify(s.stations); w.stations = s.stations }
            if (w.touch >= 0 && s.touch !== w.touch && w.inApp && !w.keys && Data.apps[w.open[0]].wide) w.tucked = true
            w.touch = s.touch
            if (w.kb >= 0 && s.kb !== w.kb && w.inApp) w.showKeys(true)
            // a new car connection: the menu kept running, the sound may have stopped with the car
            if (s.car !== undefined) { if (again.car >= 0 && s.car !== again.car && radio.autoplay) autoplay.restart(); again.car = s.car }
            w.kb = s.kb; again.v = s.v; again.restart()
        }
        x.open("GET", Data.link + "/state?v=" + v); x.send()
    }
    Timer { id: again; property int v: 0; property int car: -1; property string list: ""; interval: v ? 30 : 3000; onTriggered: w.listen(v) }
    function togglePanel() {
        if (keys) { showKeys(false); tucked = false; store.panel = true }
        else if (!panel) { store.panel = true; tucked = false }
        else if (inApp && Data.apps[open[0]].wide) tucked = true
        else store.panel = false
    }
    function playStation(key) {    // the radio application stays in the background
        for (var i = 0; i < Data.apps.length; i++) if (Data.apps[i].key === "radio") {
            if (open.indexOf(i) < 0) { var l = open.slice(0, 4); l.push(i); open = l }
            console.log("MENU background radio")
        }
        tell("do?c=" + encodeURIComponent("play:" + key))
    }
    function openKey(k) { for (var i = 0; i < Data.apps.length; i++) if (Data.apps[i].key === k) { go(i); return } }
    function closeApp(i) {         // long press on an open application in the strip: closes it
        var a = Data.apps[i]
        console.log("MENU close " + a.key)
        var front = w.inApp && w.open[0] === i
        open = open.filter(function (x) { return x !== i })
        if (front) { starting = ""; inApp = false; keys = false; tucked = false; console.log("MENU keyboard 0"); console.log("MENU home") }
    }
    function go(i) {
        var a = Data.apps[i]
        console.log("MENU open " + a.key)
        open = [i].concat(open.filter(function (x) { return x !== i })).slice(0, 5)
        full = false; tuning = false
        tucked = false; keys = false; inApp = true; appsPage = false; peek = false; console.log("MENU keyboard 0")
        starting = a.name; wait.restart()
    }
    function showKeys(on) { keys = on; console.log("MENU keyboard " + (on ? Math.round(board.height * Size.keyboard) : 0)) }
    Timer { interval: 5000; running: true; repeat: true; onTriggered: w.now = new Date() }
    Timer { id: wait; interval: 9000; onTriggered: w.starting = "" }
    // the station that played last starts by itself with the car (autoplay=false in radios-linauto.conf: off)
    Timer { id: autoplay; interval: 4000; onTriggered: {
        if (w.call) { console.log("AUTOPLAY skipped: call"); return }
        // media-hub also reports the radio's stream as "music": only the Music application opened in this session counts as music
        var p = w.playing, music = w.open.some(function (i) { return Data.apps[i].key === "music" })
        if (p && p.app !== "radio" && music) { console.log("AUTOPLAY skipped: music " + (p.playing ? "playing" : "played last")); return }
        var k = p && p.app === "radio" && p.key ? p.key : radio.lastKey
        if (!k) { console.log("AUTOPLAY skipped: no station played yet"); return }
        // also when the radio says it plays: after a new car connection its old stream may go nowhere, a new one finds the car
        console.log("AUTOPLAY " + k + (p && p.app === "radio" && p.playing ? " (new stream)" : "")); w.playStation(k) } }

    // the strip hides on the home screen; a swipe from the left edge brings it for a while
    property bool peek: false
    readonly property bool railAway: !w.inApp && !w.appsPage && !w.peek
    Timer { id: peekOff; interval: 6000; onTriggered: w.peek = false }
    Rectangle {                    // strip
        id: rail; z: 3
        x: w.railAway ? -w.railWidth - 4 : 0
        Behavior on x { NumberAnimation { duration: 180 } }
        width: 88; height: parent.height / Size.bars; color: "#1b2026"
        scale: Size.bars; transformOrigin: Item.TopLeft
        Text { anchors.horizontalCenter: parent.horizontalCenter; y: 14; color: "white"; font.pixelSize: 26; text: Qt.formatTime(w.now, "hh:mm") }
        Column {
            anchors.horizontalCenter: parent.horizontalCenter; y: 64; spacing: 14
            Repeater {
                model: w.open
                Tile { width: 72; height: 72; app: Data.apps[modelData]; small: true; onTapped: w.go(modelData); onHeld: w.closeApp(modelData) }
            }
        }
        Rectangle {                // keyboard, only with an application open
            visible: w.inApp
            width: 72; height: 60; radius: 14; color: kb.pressed ? "#e95420" : w.keys ? "#2e7d4f" : "#2c343d"
            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 162
            Grid { anchors.centerIn: parent; columns: 5; spacing: 4; Repeater { model: 10; Rectangle { width: 8; height: 8; radius: 2; color: "white" } } }
            Rectangle { width: 34; height: 6; radius: 2; color: "white"; anchors.horizontalCenter: parent.horizontalCenter; y: 46 }
            MouseArea { id: kb; anchors.fill: parent; onClicked: w.showKeys(!w.keys) }
        }
        Rectangle {                // shows or hides the panel
            width: 72; height: 56; radius: 14; color: pn.pressed ? "#e95420" : w.panelWidth > 0 ? "#2e7d4f" : "#2c343d"
            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 96
            Rectangle { x: 14; y: 13; width: 24; height: 30; radius: 4; color: "white" }
            Rectangle { x: 42; y: 13; width: 16; height: 13; radius: 4; color: "white" }
            Rectangle { x: 42; y: 30; width: 16; height: 13; radius: 4; color: "white" }
            MouseArea { id: pn; anchors.fill: parent; onClicked: w.togglePanel() }
        }
        Rectangle {
            width: 72; height: 72; radius: 36; color: home.pressed ? "#e95420" : "#2c343d"
            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 12
            Grid { anchors.centerIn: parent; columns: 3; spacing: 6; Repeater { model: 9; Rectangle { width: 9; height: 9; radius: 5; color: "white" } } }
            MouseArea { id: home; anchors.fill: parent; onClicked: { if (!w.inApp) { w.full = false; w.tuning = false }
                if (!w.inApp) w.appsPage = false
                w.starting = ""; w.tucked = false; w.keys = false; w.inApp = false; console.log("MENU home") } }
        }
    }
    MouseArea {                    // the left edge on the home screen: swipe right for the strip
        z: 4; visible: w.railAway; x: 0; width: 26; height: parent.height; property real sx: 0
        onPressed: sx = mouse.x
        onPositionChanged: if (mouse.x - sx > 20) { w.peek = true; peekOff.restart() }
    }
    Loader {                       // position, speed, speed cameras: for the whole car session
        id: gpsL; source: "Speed.qml"
        onLoaded: { item.link = Data.link; item.radarOn = Qt.binding(function () { return homeView.radarOn }) }
    }
    Home {
        id: homeView
        gps: gpsL.item
        visible: !w.inApp && !w.appsPage
        x: 0; width: parent.width; height: parent.height
        canBack: w.open.length > 0
        onBack: w.go(w.open[0])
        onGoHome: w.peek = false
        apps: Data.apps; n: w.playing; link: Data.link
        onOpen: w.openKey(key)
        onOrder: w.tell("do?c=" + c)
        onSound: w.tune()
        onShowApps: w.appsPage = true
    }
    Grid {
        id: grid
        visible: w.appsPage
        x: w.railWidth + 20; y: 20; scale: Size.menu; transformOrigin: Item.TopLeft
        columns: Math.max(2, Math.floor((w.width - w.railWidth - w.panelWidth - 20) / Size.menu / 300)); spacing: 24
        Repeater {
            model: Data.apps.length
            Tile { width: 276; height: 214; app: Data.apps[index]; onTapped: w.go(index) }
        }
    }
    Rectangle {
        visible: w.starting !== ""
        x: w.railWidth; width: parent.width - x - w.panelWidth; height: parent.height; color: "#e6111417"
        MouseArea { anchors.fill: parent }
        Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 28; text: "Opening " + w.starting + "…" }
    }
    Item {
        visible: w.panelWidth > 0
        x: parent.width - w.panelWidth; width: 300; height: parent.height / Size.bars
        scale: Size.bars; transformOrigin: Item.TopLeft
        Weather { visible: w.inApp || w.appsPage; x: 10; y: 10; width: 280; height: 276; onTapped: w.openKey("weather") }
        Rectangle {                // speed camera ahead, next to an application
            readonly property var a: homeView.alert
            visible: (w.inApp || w.appsPage) && a !== null; x: 10; y: 10; width: 280; height: 276; radius: 18
            color: a && a.over ? "#7a1a20" : "#1c2228"; border.color: "#e0303a"; border.width: 3
            Rectangle { visible: parent.a && parent.a.max > 0; width: 110; height: 110; radius: 55; anchors.horizontalCenter: parent.horizontalCenter; y: 22
                color: "white"; border.color: "#e0303a"; border.width: 12
                Text { anchors.centerIn: parent; color: "#111"; font.pixelSize: 46; font.bold: true; text: parent.parent.a ? parent.parent.a.max : "" } }
            Text { anchors.horizontalCenter: parent.horizontalCenter; y: 142; color: "white"; font.pixelSize: 48; font.bold: true; text: parent.a ? parent.a.dist + " m" : "" }
            Text { anchors.horizontalCenter: parent.horizontalCenter; y: 204; color: "#c9d1d8"; font.pixelSize: 20
                text: !parent.a ? "" : parent.a.kind === "avg" ? "average speed starts" : parent.a.kind === "avgend" ? "average speed ends" : "speed camera" }
            Text { anchors.horizontalCenter: parent.horizontalCenter; y: 240; color: "#8a949e"; font.pixelSize: 12; text: "© OpenStreetMap" }
        }
        NowPlaying {
            visible: w.inApp || w.appsPage
            x: 10; y: 296; width: 280; height: parent.height - 306
            n: w.playing
            openers: Data.apps.filter(function (a) { return a.key === "radio" || a.key === "music" })
            onOrder: w.tell("do?c=" + c)
            // on the home screen: large; next to an application: opens the one that plays
            onTapped: if (w.inApp || !w.playing) w.openKey(app); else w.full = true
            onSound: w.tune()
            stations: w.stations
            onStation: w.playStation(key)
        }
    }
    CallScreen {
        z: 10
        visible: w.callShown && w.call !== null
        x: w.railWidth; width: parent.width - x; height: parent.height
        c: w.call; who: w.nameOf(w.call ? w.call.number : "")
        onAnswer: w.tell("answer")
        onHangup: w.tell("hangup")
    }
    FullPlayer {
        visible: w.full && w.playing !== null && !w.inApp
        x: w.railWidth; width: parent.width - x; height: parent.height
        n: w.playing
        onOrder: w.tell("do?c=" + c)
        onClose: w.full = false
        onSound: w.tune()
    }
    Sound {
        visible: w.tuning && !w.inApp
        x: w.railWidth; width: parent.width - x; height: parent.height
        link: Data.link
        onClose: w.tuning = false
    }
    Keyboard {
        id: board
        visible: w.keys
        x: w.railWidth; width: (parent.width - x) / Size.keyboard
        height: 244; y: parent.height - height * Size.keyboard
        scale: Size.keyboard; transformOrigin: Item.TopLeft
        onTyped: console.log("MENU key " + code + " " + shift)
        onHide: w.showKeys(false)
    }
}
