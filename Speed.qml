import QtQuick 2.12
import QtPositioning 5.6

// Position, speed and speed cameras for the car screen. Loaded apart (no
// position service: no speed and no cameras). The cameras come from
// OpenStreetMap through panel.py (/cameras: the ones within 40 km).
Item {
    id: sp
    property real kmh: -1          // -1: unknown
    property bool fix: false
    property bool on: true
    property string link: ""
    property bool radarOn: true
    property real lat: 0
    property real lon: 0
    property real heading: -1      // degrees, -1: unknown
    property var cams: []
    property int camsTotal: -1     // all of the country; -1: not asked yet
    property var alert: null       // {dist, max, kind, over}
    property int limit: 0          // speed limit of the road (OpenStreetMap), 0: unknown
    property bool limitEstimated: false   // the limit comes from the road type, not from a maxspeed of the map
    readonly property bool over: limit > 0 && kmh > limit + 3
    property int sats: -1          // satellites in use, -1: unknown (panel.py /status)
    property real limitLat: 999
    property real limitLon: 999
    property real limitAt: 0
    property string why: ""        // for the log: why there is no warning
    property real fetchedLat: 999
    property real fetchedLon: 999
    property real lastLat: 999
    property real lastLon: 999

    function rad(x) { return x * Math.PI / 180 }
    function dist(a1, o1, a2, o2) {
        var dA = rad(a2 - a1), dO = rad(o2 - o1)
        var h = Math.sin(dA / 2) * Math.sin(dA / 2) + Math.cos(rad(a1)) * Math.cos(rad(a2)) * Math.sin(dO / 2) * Math.sin(dO / 2)
        return 12742000 * Math.asin(Math.min(1, Math.sqrt(h)))
    }
    function bearing(a1, o1, a2, o2) {
        var y = Math.sin(rad(o2 - o1)) * Math.cos(rad(a2))
        var x = Math.cos(rad(a1)) * Math.sin(rad(a2)) - Math.sin(rad(a1)) * Math.cos(rad(a2)) * Math.cos(rad(o2 - o1))
        return (Math.atan2(y, x) * 180 / Math.PI + 360) % 360
    }
    function diff(a, b) { var d = Math.abs(a - b) % 360; return d > 180 ? 360 - d : d }
    function get(path, done) {
        if (!link) return
        var x = new XMLHttpRequest()
        x.onreadystatechange = function () { if (x.readyState === XMLHttpRequest.DONE && x.status === 200) { try { done(JSON.parse(x.responseText)) } catch (e) {} } }
        x.open("GET", link + path); x.send()
    }
    function beep(n, hi) { get("/beep?n=" + n + (hi ? "&hi=1" : ""), function () {}) }

    // the camera ahead, on the way the car goes
    property string warned: ""     // camera already announced
    property bool near: false      // second beep given
    property real lastOver: 0
    function check() {
        why = !radarOn ? "off" : !fix ? "no fix" : cams.length === 0 ? "no cameras" : heading < 0 ? "no heading" : kmh < 15 ? "slow" : ""
        if (why) { alert = null; return }
        // Warn about 60 s before, at least 1 km: a radar facing the car measures
        // well before it is reached. A camera that looks back measures after
        // it: the warning stays until 200 m past it.
        var reach = Math.min(3000, Math.max(1000, kmh / 3.6 * 60))
        var best = null, bd = reach, bBehind = false
        for (var i = 0; i < cams.length; i++) {
            var c = cams[i]
            if (Math.abs(c.a - lat) > 0.025 || Math.abs(c.o - lon) > 0.033) continue
            var d = dist(lat, lon, c.a, c.o)
            if (d >= bd) continue
            var behind = d > 40 && diff(bearing(lat, lon, c.a, c.o), heading) > 90
            if (behind) { if (d > 200 || warned !== c.a + "," + c.o) continue }                  // just passed: still warned
            else if (d > 40 && diff(bearing(lat, lon, c.a, c.o), heading) > (d < 300 ? 45 : 30)) continue     // not ahead
            if (c.d >= 0 && diff(c.d, heading) > 60) continue                           // for the other way
            best = c; bd = d; bBehind = behind
        }
        if (!best) { alert = null; why = "none ahead"; return }
        var key = best.a + "," + best.o
        var lim = best.m > 0 ? best.m : 0
        var over = lim > 0 && kmh > lim + 3
        alert = { dist: bBehind ? 0 : Math.round(bd / 10) * 10, max: lim, kind: best.k, over: over, reach: reach, passed: bBehind }
        if (warned !== key) { warned = key; near = false; beep(1, false) }
        else if (!near && !bBehind && bd < 300) { near = true; beep(2, false) }
        if (over && Date.now() - lastOver > 3000) { lastOver = Date.now(); beep(1, true) }
    }
    // every 10 s in the log (menu log, "RADAR"): to see why a camera gave no warning
    function nearest() {
        var bd = 1e9, bb = -1, bc = null
        for (var i = 0; i < cams.length; i++) { var d = dist(lat, lon, cams[i].a, cams[i].o); if (d < bd) { bd = d; bc = cams[i] } }
        return bc ? Math.round(bd) + " m, " + Math.round(diff(bearing(lat, lon, bc.a, bc.o), heading)) + "° off, limit " + bc.m + ", dir " + bc.d : "none"
    }
    Timer { interval: 10000; running: sp.on; repeat: true
        onTriggered: console.log("RADAR fix " + sp.fix + " " + Math.round(sp.kmh) + " km/h heading " + Math.round(sp.heading) + " cams " + sp.cams.length + "/" + sp.camsTotal
                                 + " road limit " + sp.limit + " sats " + sp.sats + (sp.alert ? " ALERT " + sp.alert.dist + " m" : " no alert: " + sp.why) + " nearest " + (sp.fix ? sp.nearest() : "-")) }
    // speed limit of the road: asked when moving, every 15 s or after 150 m
    function askLimit() {
        if (!fix || kmh < 5) return
        if (Date.now() - limitAt < 15000 && dist(limitLat, limitLon, lat, lon) < 150) return
        limitAt = Date.now(); limitLat = lat; limitLon = lon
        get("/limit?lat=" + lat.toFixed(5) + "&lon=" + lon.toFixed(5) + "&h=" + Math.round(heading), function (r) { sp.limit = r.limit || 0; sp.limitEstimated = !!r.estimated })
    }
    Timer { interval: 10000; running: sp.on; repeat: true; triggeredOnStart: true; onTriggered: sp.get("/status", function (r) { sp.sats = r.sats === undefined ? -1 : r.sats; sp.service(r.lls || "") }) }

    function fetch() {
        get("/cameras?lat=" + lat.toFixed(4) + "&lon=" + lon.toFixed(4), function (r) {
            sp.cams = r.cams || []; sp.camsTotal = r.count || 0; sp.fetchedLat = sp.lat; sp.fetchedLon = sp.lon })
    }
    Timer { interval: 600000; running: sp.on && sp.camsTotal === 0; repeat: true; onTriggered: sp.fetch() }   // the list was not ready yet

    // one position (also used by the test on the PC)
    function update(ok, la, lo, speed, dir) {
        fix = ok; kmh = speed
        if (!fix) { alert = null; return }
        lat = la; lon = lo
        if (dir >= 0 && kmh >= 8) heading = dir
        else if (lastLat < 900 && dist(lastLat, lastLon, lat, lon) > 15) heading = bearing(lastLat, lastLon, lat, lon)
        if (lastLat > 900 || dist(lastLat, lastLon, lat, lon) > 15) { lastLat = lat; lastLon = lon }
        if (fetchedLat > 900 || dist(fetchedLat, fetchedLon, lat, lon) > 15000) fetch()
        check(); askLimit()
    }
    // Qt does not reconnect when lomiri-location-service restarts (boot, felix-gps-source,
    // new library): the source lives in a Loader and a new one opens a new session.
    property double lastNews: Date.now()   // last message of the position service (ms)
    property int renews: 0
    property int posCount: 0
    property double lastRenew: 0
    // Qt gives no error when lomiri-location-service restarts: panel.py tells us its D-Bus owner
    property string lls: ""
    function service(o) {
        if (o && lls && o !== lls) { console.log("RADAR location service restarted (" + lls + " -> " + o + ")"); renewT.restart() }
        if (o) lls = o
    }
    Component {
        id: gpsC
        PositionSource {
            active: sp.on; updateInterval: 1000
            onPositionChanged: { var p = position; sp.lastNews = Date.now()
                // delay check: age of the fix when it reaches us, and its speed (every 5th position)
                if (++sp.posCount % 5 === 0 && p.timestamp) console.log("SPEEDAGE " + (Date.now() - p.timestamp.getTime()) + " ms " + (p.speedValid ? Math.round(p.speed * 3.6) : -1) + " km/h")
                sp.update(p.latitudeValid && p.longitudeValid && (!p.horizontalAccuracyValid || p.horizontalAccuracy < 100),
                          p.coordinate.latitude, p.coordinate.longitude, p.speedValid ? Math.max(0, p.speed * 3.6) : -1,
                          p.directionValid ? p.direction : -1) }
            onSourceErrorChanged: if (sourceError !== PositionSource.NoError) { console.log("RADAR position error " + sourceError); if (Date.now() - sp.lastRenew > 30000) renewT.restart() }
        }
    }
    Loader { id: gpsL; sourceComponent: gpsC }
    Timer { id: renewT; interval: 3000; onTriggered: { sp.renews++; sp.lastRenew = Date.now(); console.log("RADAR new position session " + sp.renews); gpsL.active = false; gpsL.active = true; sp.lastNews = Date.now() } }
    // Stopped, the location service may send no new position for a while: that is not
    // a lost fix. Speed 0 after 5 s without news, no fix only after 60 s.
    Timer { interval: 5000; running: true; repeat: true
        onTriggered: { var quiet = Date.now() - sp.lastNews
            if (quiet > 60000) { sp.fix = false; sp.kmh = -1; sp.alert = null }
            else if (quiet > 5000 && sp.kmh >= 0) { sp.kmh = 0; sp.alert = null } } }
}
