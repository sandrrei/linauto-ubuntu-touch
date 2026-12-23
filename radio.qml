import QtQuick 2.12
import QtQuick.Window 2.12
import QtMultimedia 5.6
import Qt.labs.settings 1.0
import "sizes.js" as Size

// Live radio stations, without a browser. List and logos: the public Radio Browser
// directory, one country at a time; search and genres also find the rest of the
// world. Own stations and lists of other sites: stations.txt. Favourites and logos
// are kept on the phone.
Window {
    id: w
    visible: true
    width: 936; height: 552
    color: "#111417"
    title: "Radio"
    // first favourites: name, colour of the button while there is no logo
    property var start: [["RFM", "#d5142b"], ["Comercial", "#e0592a"], ["M80", "#b0203a"], ["Cidade FM", "#3a3f46"],
        ["Renascença", "#00833e"], ["Antena 1", "#1b6ec2"], ["Antena 3", "#e5007d"], ["TSF", "#2a3f8f"],
        ["Smooth FM", "#4b3b8f"], ["Mega Hits", "#e6007e"], ["Observador", "#0a7bbf"], ["Orbital", "#5b8c1a"]]
    property var all: []           // {key, name, urls, logo, clicks}
    property var favs: []          // the same, in the order chosen
    property bool choosing: false
    property string letter: ""
    property var current: null
    property int attempt: 0
    property string note: ""
    property bool keep: false      // the user wants sound: try again by itself until stopped
    property int fails: 0          // rounds of all addresses without sound, for the pause between them
    readonly property bool live: player !== null && player.live
    readonly property var hosts: Qt.application.arguments.filter(function (a) { return a.indexOf("api=") === 0 }).map(function (a) { return a.slice(4) })
        .concat(["https://de1.api.radio-browser.info", "https://de2.api.radio-browser.info", "https://all.api.radio-browser.info"])

    Settings { id: store; fileName: "radios-linauto.conf"; property string favourites: ""; property string directory: ""
        property string known: ""; property int extras: 0; property string lastKey: ""; property bool autoplay: true
        property string country: ""; property string countryName: ""; property string countries: ""; property double updated: 0 }
    readonly property string country: store.country
    property bool home: country === "PT"      // the first favourites above are Portuguese
    property bool picking: false   // choosing the country
    property var countries: []     // {code, name, n}
    property var mine: []          // stations.txt
    property bool updating: false
    property string told: ""       // result of the last update
    property var good: ({})        // per station, the address that played last time
    property string query: ""      // search text
    property var abroad: []        // results from other countries
    property string abroadFor: ""
    // frequent choices: searched in name and genre
    readonly property var chips: [["Most played", ""], ["Latin", "latin"], ["Rock", "rock"], ["80s", "80"], ["90s", "90"], ["Dance", "dance"], ["Fado", "fado"], ["Jazz", "jazz"], ["Classical", "classic"], ["News", "news"], ["My lists", ""]]
    readonly property int mineChip: chips.length - 1
    property int chip: 0

    function plain(n) {
        var p = n.toLowerCase().replace(/[áàâã]/g, "a").replace(/[éê]/g, "e").replace(/í/g, "i").replace(/[óôõ]/g, "o").replace(/ú/g, "u").replace(/ç/g, "c")
        return p.replace(/\bradio\b|\bfm\b|\bonline\b|\blisboa\b|\bmain\b|\brtp\b|\d{2,3}[.,]\d|[^a-z0-9]/g, "") || p
    }
    function color(s) {
        for (var i = 0; i < start.length; i++) if (plain(start[i][0]) === s.key) return start[i][1]
        var h = 0; for (i = 0; i < s.key.length; i++) h = (h * 31 + s.key.charCodeAt(i)) % 360
        return Qt.hsla(h / 360, 0.5, 0.32, 1)
    }
    function get(path, ready, i) { // asks the directory, the next server if one fails
        i = i || 0; if (i >= hosts.length) { ready(null); return }
        var x = new XMLHttpRequest(), done = false, via = link && i === 0      // panel.py asks: shorter answers, kept for a while
        x.onreadystatechange = function () {
            if (x.readyState !== XMLHttpRequest.DONE || done) return
            done = true
            var l = null; if (via && x.status === 200) { try { ready(JSON.parse(x.responseText)) } catch (e) { console.log("RADIO", e); ready(null) } return }
            try { l = JSON.parse(x.responseText) } catch (e) { console.log("RADIO", hosts[i], "status", x.status) }
            if (Array.isArray(l)) ready(l); else get(path, ready, i + 1)
        }
        x.open("GET", via ? link + "/dir?p=" + encodeURIComponent(path) + (forced ? "&fresh=1" : "") + (hosts.length > 3 ? "&h=" + encodeURIComponent(JSON.stringify(hosts.slice(0, 1))) : "") : hosts[i] + "/json/" + path); x.send()
    }
    property bool forced: false    // the Update button: nothing from memory
    function load() {
        if (!country) return
        var c = country, t0 = Date.now(); updating = true; told = ""
        get("stations/bycountrycodeexact/" + c + "?hidebroken=" + (home ? "false" : "true") + "&order=clickcount&reverse=true&limit=" + (home ? 1500 : 500), function (l) {
            if (c !== country) return
            updating = false
            if (!l) { if (!all.length && !favs.length) note = "No internet. Trying again soon."
                told = "No answer from the directory"; console.log("RADIO no directory"); again.restart(); return }
            var t1 = Date.now(); again.stop(); group(l); console.log("RADIO list", c, l.length, "answer", t1 - t0, "ms, sorting", Date.now() - t1, "ms"); store.updated = Date.now(); told = "Updated now"
        })
        loadMine()
    }
    // Once a day by itself (over half a megabyte), or with the Update button
    function due() { return !all.length || !favs.every(function (f) { return f.ids || f.own }) || Date.now() - store.updated > 20 * 3600000 }
    function when() {
        if (updating) return "Updating…"
        if (told) return told
        if (!store.updated) return ""
        var d = new Date(store.updated); return "Updated " + (d.toDateString() === new Date().toDateString() ? "today " + Qt.formatTime(d, "hh:mm") : Qt.formatDate(d, "d MMM"))
    }
    function loadMine() {
        if (!link) return
        var x = new XMLHttpRequest()
        x.onreadystatechange = function () {
            if (x.readyState !== XMLHttpRequest.DONE) return
            var o; try { o = JSON.parse(x.responseText) } catch (e) { return }
            var r = merge(o.stations.map(function (s) { return { name: s.name, url: s.url, favicon: s.logo, tags: s.tags, countrycode: "own" } }), {})
            r.forEach(function (s) { s.own = true; s.land = "" })
            mine = r; if (o.bad.length) console.log("RADIO lists not read:", o.bad.join(" "))
            favs = favs.map(function (f) { var n = f.own ? r.filter(function (s) { return s.key === f.key })[0] : null; return n || f }); save()
            if (r.length) console.log("RADIO own stations", r.length)
        }
        x.open("GET", link + "/own"); x.send()
    }
    function nice(n) { return n.replace(/^The /, "").replace("United Kingdom Of Great Britain And Northern Ireland", "United Kingdom").replace("Bolivarian Republic Of ", "").replace(/ Of /g, " of ").replace(/ And /g, " and ") }
    function askCountry() {              // list of countries
        picking = true; choosing = true; field.text = ""; note = ""
        if (!countries.length && store.countries) try { countries = JSON.parse(store.countries) } catch (e) {}
        if (countries.length) return
        get("countries?hidebroken=true", function (l) {
            if (!l) { note = "No internet"; return }
            countries = l.filter(function (c) { return /^[A-Z]{2}$/.test(c.iso_3166_1) && c.stationcount > 0 })
                .map(function (c) { return { code: c.iso_3166_1, name: nice(c.name), n: c.stationcount } }).sort(function (a, b) { return a.name < b.name ? -1 : 1 })
            store.countries = JSON.stringify(countries)
        })
    }
    function choose(c) {
        picking = false; field.text = ""; field.focus = false
        if (c.code === country) return
        console.log("RADIO country", c.code)
        all = []; letter = ""; chip = 0; store.country = c.code; store.countryName = c.name; load()
    }
    readonly property var lands: { var q = words(query); return countries.filter(function (c) { var n = words(c.name).join(" "); return q.every(function (x) { return n.indexOf(x) >= 0 }) }) }
    Timer { id: again; interval: 15000; onTriggered: w.load() }
    // joins repeated entries of a station: they stay as spare addresses
    function merge(list, by) {
        var r = []
        list = list.filter(function (s) { return !s.hls }).concat(list.filter(function (s) { return s.hls }))   // HLS only as a last resort
        list.forEach(function (s) {
            var name = s.name.replace(/\s+/g, " ").trim(), u = s.url_resolved || s.url
            if (!name || !u) return
            var cc = s.countrycode || "", k = plain(name) + (cc === "PT" ? "" : "@" + cc), g = by[k]      // Portugal without code: keys of older favourites
            if (!g) { g = by[k] = { key: k, name: name, urls: [], logo: "", clicks: 0, tags: "", off: true, text: words(name).join(" "), ids: [], cc: cc, land: cc === country ? "" : cc }; r.push(g) }
            if (s.stationuuid && g.ids.length < 5) g.ids.push(s.stationuuid)
            if (g.urls.indexOf(u) < 0 && g.urls.length < 5) g.urls.push(u)
            if (!g.logo && /^https?:/.test(s.favicon || "")) g.logo = s.favicon
            g.clicks += s.clickcount || 0
            if (g.tags.length < 120) g.tags += " " + (s.tags || "").toLowerCase()
            if (s.lastcheckok !== 0) g.off = false        // "off": the directory could not open it
        })
        r.sort(function (a, b) { return a.off !== b.off ? (a.off ? 1 : -1) : b.clicks - a.clicks })
        return r
    }
    function group(list) {
        var by = {}, r = merge(list, by)
        if (home) {
            if (by.rfm) by.rfm.urls.splice(1, 0, "https://playerservices.streamtheworld.com/api/livestream-redirect/RFM_SC")
            start.forEach(function (d) { if (by[plain(d[0])]) by[plain(d[0])].name = d[0] })
        }
        all = r; store.directory = JSON.stringify(r); note = ""
        if (!store.favourites) favs = home ? start.map(function (d) { return by[plain(d[0])] }).filter(function (g) { return g }) : r.slice(0, 12)
        else favs = favs.map(function (f) { return by[f.key] || f })     // new addresses
        if (home && store.extras < 2) {    // once: Latina and RFM Rock, if they exist
            var add = (store.extras < 1 ? [/^rfmlatin/, /^rfm(onthe)?rock/] : []).concat([/^cidadelatina/, /^latina$/]).map(function (e) { return r.filter(function (g) { return e.test(g.key) && !g.off })[0] })
                .filter(function (g) { return g && !isFav(g) })
            favs = favs.concat(add); store.extras = 2; console.log("RADIO added", add.map(function (g) { return g.name }).join(", "))
        }
        save(); warm.restart(); renew(by)
        console.log("RADIO found", r.length, "favourites", favs.length, "with logo", r.filter(function (g) { return g.logo }).length)
    }
    // Favourites that are not in the list of this country (other countries, or the
    // station has a new name): asks for them by their number in the directory, which
    // never changes. Without a number (older favourites): by their address.
    function renew(by) {
        var rest = favs.filter(function (f) { return !by[f.key] && !f.own }), ids = []
        rest.forEach(function (f) { if (f.ids && f.ids.length) ids = ids.concat(f.ids); else get("stations/byurl?url=" + encodeURIComponent(f.urls[0]), function (l) { if (l) fresh(f.key, l) }) })
        if (ids.length) get("stations/byuuid?uuids=" + ids.join(","), function (l) {
            if (!l) return
            rest.forEach(function (f) { if (f.ids && f.ids.length) fresh(f.key, l.filter(function (s) { return f.ids.indexOf(s.stationuuid) >= 0 })) })
        })
    }
    function fresh(key, l) {
        favs = favs.map(function (f) {
            if (f.key !== key) return f
            var n = JSON.parse(JSON.stringify(f)), u = []
            if (!l.length && !n.ids) { n.ids = []; return n }      // not in the directory under this address
            n.off = !l.some(function (s) { return s.lastcheckok !== 0 })       // also when the directory removed it
            l.forEach(function (s) { var a = s.url_resolved || s.url; if (a && u.indexOf(a) < 0) u.push(a) })
            if (l.length) { n.ids = l.map(function (s) { return s.stationuuid }); n.cc = l[0].countrycode || ""; n.land = n.cc === country ? "" : n.cc; if (!n.logo && /^https?:/.test(l[0].favicon || "")) n.logo = l[0].favicon }
            if (u.length) { if (u.join() !== f.urls.join()) console.log("RADIO new address", f.name, u[0]); n.urls = u }
            if (n.off) console.log("RADIO not answering", f.name)
            return n
        }); save()
    }
    function save() { if (favs.length || store.favourites) store.favourites = JSON.stringify(favs) }
    function same(a, b) { return a.key === b.key || (a.ids || []).some(function (i) { return (b.ids || []).indexOf(i) >= 0 }) }
    function isFav(s) { return favs.some(function (f) { return same(f, s) }) }
    function toggle(s) {
        favs = isFav(s) ? favs.filter(function (f) { return !same(f, s) }) : favs.concat([s])
        store.favourites = JSON.stringify(favs); console.log("RADIO favourite", s.name, isFav(s))
    }
    function words(q) { return q.toLowerCase().split(/\s+/).filter(function (x) { return x }).map(function (x) { return x.replace(/[áàâã]/g, "a").replace(/[éê]/g, "e").replace(/í/g, "i").replace(/[óôõ]/g, "o").replace(/ú/g, "u").replace(/ç/g, "c") }) }
    function find(q) {             // all words, in name or genre; names first
        var ws = words(q)
        function has(t) { return ws.every(function (x) { return t.indexOf(x) >= 0 }) }
        var n = [], g = []
        all.concat(mine).forEach(function (s) { var name = s.text || words(s.name).join(" "); if (has(name)) n.push(s); else if (has(name + " " + (s.tags || ""))) g.push(s) })
        return n.concat(g)
    }
    onQueryChanged: { letter = ""; chip = 0; far.restart() }
    onChipChanged: if (chip) far.restart()
    readonly property string wanted: query.trim() || chips[chip][1]
    Timer { id: far; interval: w.chip ? 50 : 600; onTriggered: {      // the rest of the world, by name and by genre
        var q = w.wanted; if (w.picking || q.length < (w.chip ? 2 : 3)) { w.abroad = []; w.abroadFor = ""; return }
        if (q === w.abroadFor) return
        w.abroad = []; w.abroadFor = q
        var got = [], left = w.chip ? 1 : 2, have = {}        // a large country has more than its list shows
        w.all.forEach(function (s) { (s.ids || []).forEach(function (i) { have[i] = true }) })
        function take(l) {
            if (q !== w.wanted) return
            if (l) got = got.concat(l.filter(function (s) { return !have[s.stationuuid] && !got.some(function (g) { return g.stationuuid === s.stationuuid }) }))
            else w.abroadFor = ""
            left--; if (!left) w.abroad = w.merge(got, {})
        }
        var p = "?hidebroken=true&order=clickcount&reverse=true&limit=80&"
        if (!w.chip) w.get("stations/search" + p + "name=" + encodeURIComponent(q), take)
        w.get("stations/search" + p + "tag=" + encodeURIComponent(q), take) } }
    readonly property var shown: query.trim() ? find(query).concat(abroad) : chip === mineChip ? mine : chip ? find(chips[chip][1]).concat(abroad)
        : letter ? all.filter(function (s) { return letter === "0" ? /^[^a-z]/.test(s.key) : s.key.charAt(0) === letter }) : all

    // First the address that played last time. Without one, all are asked at the
    // same time: a dead address no longer costs 15 seconds.
    property var order: []
    property double asked: 0
    // HLS starts slower: only when there is nothing else
    function hls(u) { return /\.m3u8(\?|$)/i.test(u) }
    // in the order of listeners. The server of Comercial, M80, Cidade... has the same
    // station as HLS and as a plain stream: tries the plain one too, same name
    function addresses(s) {
        var r = []
        s.urls.forEach(function (u) {
            var m = /^https?:\/\/stream-hls\.bauermedia\.pt\/([a-z0-9_-]+)\.aac\//i.exec(u)
            if (m) r.push("https://stream-icy.bauermedia.pt/" + m[1] + ".aac", "https://stream-icy.bauermedia.pt/" + m[1] + ".mp3")
            r.push(u)
        })
        r = r.filter(function (u, i) { return r.indexOf(u) === i })
        return r.filter(function (u) { return !hls(u) }).concat(r.filter(hls))
    }
    function play(s) {
        current = s; attempt = 0; restarts = 0; keep = true; comeback.stop(); asked = Date.now(); drop(); stopTimers(); note = "Connecting…"
        var all = addresses(s), g = good[s.key]
        if (g && !(hls(g) && !hls(all[0])) && all.indexOf(g) >= 0) { order = [g].concat(all.filter(function (u) { return u !== g })); begin(); return }
        if (all.length < 2 && !/\.(pls|m3u)(\?|$)/i.test(all[0])) { order = all; begin(); return }
        order = []
        ask(all, probe, function (list) { if (current === s) { order = list; begin() } })
    }
    // answer: the addresses in order, first those that responded. panel.py does the
    // asking: XMLHttpRequest of Qt 5 does not close an endless stream, not even
    // with abort(), and it would go on using mobile data.
    function ask(all, timer, ready) {
        var direct = all.filter(function (u) { return !hls(u) }), lists = all.filter(hls), over = false
        if (!direct.length || !link) { ready(direct.concat(lists), false); return }
        function end(tell, yes) {
            if (over) return
            over = true; timer.stop(); timer.go = null; timer.cancel = null
            if (tell) ready(yes.map(function (y) { return y[1] }).concat(lists, direct.filter(function (u) { return !yes.some(function (y) { return y[0] === u }) })), yes.length > 0)
        }
        var x = new XMLHttpRequest()
        x.onreadystatechange = function () {
            if (x.readyState !== XMLHttpRequest.DONE) return
            var yes = []; try { yes = JSON.parse(x.responseText).yes || [] } catch (e) {}
            end(true, yes)
        }
        timer.go = function () { end(true, []) }; timer.cancel = function () { end(false) }; timer.restart()
        x.open("GET", link + "/probe?j=" + encodeURIComponent(JSON.stringify(direct))); x.send()
    }
    Timer { id: probe; property var go: null; property var cancel: null; interval: 5500; onTriggered: if (go) go() }

    // While nothing plays, finds the address of the favourites, one at a time, so
    // that the first tap is fast already.
    Timer { id: ahead; property var go: null; property var cancel: null; interval: 5500; onTriggered: if (go) go() }
    Timer { id: warm; property var seen: ({}); interval: 400; onTriggered: {
        if (w.current) { interval = 5000; restart(); return }
        var s = w.favs.filter(function (f) { return !warm.seen[f.key] && !(w.good[f.key] && !w.hls(w.good[f.key]) && w.addresses(f).indexOf(w.good[f.key]) >= 0) && w.addresses(f).length > 1 })[0]
        if (!s) { if (Object.keys(seen).length) console.log("RADIO addresses ready", Object.keys(w.good).length); return }
        seen[s.key] = true; interval = 400
        w.ask(w.addresses(s), ahead, function (list, ok) {
            if (ok && w.addresses(s).indexOf(list[0]) >= 0) w.remember(s.key, list[0])
            warm.restart()
        })
    } }
    function remember(key, url) { if (hls(url)) return; var g = good; g[key] = url; good = g; store.known = JSON.stringify(g) }
    property int restarts: 0
    function stopTimers() { patience.stop(); retry.stop(); opening.stop(); if (probe.cancel) probe.cancel(); if (ahead.cancel) { ahead.cancel(); warm.interval = 5000; warm.restart() } }
    function begin() {
        if (attempt >= order.length) {
            drop(); console.log("RADIO failed", current.name)
            // while driving the network comes back: try again by itself, more slowly each round
            if (keep) { fails++; comeback.interval = Math.min(30000, 5000 * fails); note = "No network, trying again in " + Math.round(comeback.interval / 1000) + " s"; comeback.restart() }
            else note = "No answer. Check the network or try again."
            return
        }
        note = "Connecting…"; console.log("RADIO trying", current.name, order[attempt], Date.now() - asked, "ms")
        // lets go of the previous address before opening the new one
        retry.stop(); opening.interval = player ? 200 : 30; drop(); opening.url = order[attempt]; opening.restart(); patience.interval = 10000; patience.restart()
    }
    function next() { patience.stop(); if (current) { attempt++; begin() } }
    function quiet() { stopTimers(); drop(); keep = false; fails = 0; comeback.stop(); current = null; note = "" }
    function step(d) {             // next or previous favourite
        if (!favs.length) return
        var i = -1; for (var k = 0; k < favs.length; k++) if (current && favs[k].key === current.key) i = k
        play(favs[(i + d + favs.length) % favs.length])
    }

    // ---- panel of the menu (panel.py): tells what plays and takes orders
    readonly property string link: { var a = Qt.application.arguments.filter(function (x) { return x.indexOf("panel=") === 0 }); return a.length ? a[0].slice(6) : "" }
    property var last: null        // for the play button after a stop
    onCurrentChanged: { if (current) last = current; tell() }
    onNoteChanged: tell()
    onLiveChanged: tell()
    function tell() { if (link) news.restart() }
    Timer { id: news; interval: 80; onTriggered: {
        var s = w.current || w.last, x = new XMLHttpRequest()
        x.open("GET", w.link + "/radio?j=" + encodeURIComponent(JSON.stringify(s ? { key: s.key, title: s.name, sub: w.current ? (w.note || "Live") : "Stopped", art: s.logo, url: w.current && w.live ? w.order[w.attempt] : "", playing: w.current !== null, skip: w.favs.length > 1 } : null))); x.send() } }
    onFavsChanged: if (link) share.restart()
    Timer { id: share; interval: 300; onTriggered: {       // the list in the panel
        var x = new XMLHttpRequest(); x.open("GET", w.link + "/stations?j=" + encodeURIComponent(JSON.stringify(w.favs.map(function (f) { return { key: f.key, name: f.name, logo: f.logo } })))); x.send() } }
    function listen(v) {
        var x = new XMLHttpRequest()
        x.onreadystatechange = function () {
            if (x.readyState !== XMLHttpRequest.DONE) return
            var r; try { r = JSON.parse(x.responseText) } catch (e) { hear.v = -1; hear.interval = 3000; hear.restart(); return }
            r.c.forEach(function (c) { console.log("RADIO order", c)
                if (c.indexOf("play:") === 0) { var t = w.favs.concat(w.all, w.mine).filter(function (s) { return s.key === c.slice(5) })[0]; if (t) w.play(t); else { pend.key = c.slice(5); pend.n = 0; pend.restart() } } else if (c === "pause") w.quiet(); else if (c === "play") { if (!w.current && w.last) w.play(w.last) } else if (c === "next") w.step(1); else if (c === "prev") w.step(-1) })
            hear.v = r.v; hear.interval = 30; hear.restart()
        }
        x.open("GET", link + "/cmd?v=" + v); x.send()
    }
    Timer { id: hear; property int v: -1; interval: 30; onTriggered: w.listen(v) }

    // A new player for every attempt: media-hub does not cope well with changing
    // or emptying the address of an existing one.
    property var player: null
    Component {
        id: maker
        Audio {
            property string station
            property bool live: false
            property bool asked: false
            property bool hungry: true      // the buffer is filling
            property int nudges: 0
            property double need: 0.04      // buffer needed to (re)start; grows after a gap
            property double since: 0        // silent since
            property int lastPos: 0
            property int stuck: 0
            property int moved: 0           // how often the position was seen moving
            autoPlay: false
            // media-hub pauses while the buffer fills and does not go on by itself.
            // Pauses from elsewhere (a phone call) are left alone.
            function nudge(why) {
                if (w.player !== this || !asked) return
                if (live && playbackState === Audio.PlayingState) { hungry = false; since = 0; return }
                if (live && !hungry) return
                // Before there is sound, "playing" proves nothing: if media-hub pauses
                // before our play(), the state is never corrected. Insists until it plays.
                nudges++; if (nudges < 6) console.log("RADIO play again", why, "buffer", bufferProgress, Date.now() - w.asked, "ms")
                // play() alone does not reach media-hub while the client says "playing"
                if (!live && position === 0 && playbackState === Audio.PlayingState && nudges % 3 === 1) pause()
                play()
            }
            onBufferProgressChanged: {
                if (w.player !== this) return
                if (bufferProgress < 0.9 && !hungry) { hungry = true
                    if (live && playbackState !== Audio.PlayingState) { need = Math.min(0.5, need * 3); since = 0; console.log("RADIO gap in the sound, buffer needed", need.toFixed(2)) } }
                if (!live) {
                    patience.interval = bufferProgress >= 0.99 ? 5000 : 10000; patience.restart()
                    w.note = "Loading… " + Math.round(bufferProgress * 100) + "%"
                }
                if (bufferProgress >= 0.99) nudge("full")
            }
            onError: if (w.player === this && error !== Audio.NoError) { console.log("RADIO error", error, errorString); retry.restart() }
            onStatusChanged: if (w.player === this) console.log("RADIO status", status, "position", position)
            onPositionChanged: started()
            function started() { if (w.player !== this || live || position <= 300) return
                live = true; patience.stop(); w.note = "Live"
                console.log("RADIO playing", station, "after", Date.now() - w.asked, "ms")
                if (w.current) { w.remember(w.current.key, w.order[w.attempt]); store.lastKey = w.current.key }
                w.fails = 0 }
        }
    }
    function drop() { var p = player; player = null; if (p) { p.stop(); p.destroy(500) } }
    Timer { id: opening; property string url; interval: 200; onTriggered: {
        w.player = maker.createObject(w, { station: w.current.name, source: url }); w.player.asked = true; w.player.play(); watch.ticks = 0 } }
    Timer { id: watch; property int ticks: 0; interval: 250; repeat: true; running: w.player !== null
        onTriggered: {
            var p = w.player; if (!p) return
            ticks++
            if (!p.live) p.started()
            if (!p.live || p.playbackState !== Audio.PlayingState) {
                if (!p.since) p.since = Date.now()
                // asks to play twice a second, as soon as there is a minimum of buffer
                if (ticks % 2 === 0 && (p.bufferProgress >= p.need || Date.now() - p.since > 4000)) p.nudge("waiting")
            } else p.hungry = false
            if (p.live && p.asked && (p.hungry || p.playbackState === Audio.PlayingState) && ticks % 4 === 0) {
                // says it plays but the sound does not move: connect again
                if (p.position !== p.lastPos) p.moved++
                p.stuck = p.position === p.lastPos && p.moved > 3 ? p.stuck + 1 : 0; p.lastPos = p.position
                if (p.stuck === 3) w.note = "No network, waiting…"
                else if (p.stuck === 0 && w.note !== "Live") w.note = "Live"
                if (p.stuck >= 8) { console.log("RADIO stuck for 8 s, connecting again"); w.restarts++; if (w.restarts % 3 === 0) w.attempt = (w.attempt + 1) % w.order.length; w.begin() }
            }
        } }
    Timer { id: retry; interval: 300; onTriggered: w.next() }
    Timer { id: comeback; interval: 5000; onTriggered: if (w.keep && w.current) { console.log("RADIO trying again", w.current.name, "round", w.fails); w.play(w.current) } }
    // an order for a station that is not loaded yet (own list, directory): waits for it up to 30 s
    Timer { id: pend; property string key; property int n: 0; interval: 2000; repeat: true
        onTriggered: { var t = w.favs.concat(w.all, w.mine).filter(function (s) { return s.key === pend.key })[0]
            if (t) { stop(); w.play(t) } else if (++n > 15) { stop(); console.log("RADIO station not found", key) } } }
    Timer { id: patience; interval: 10000; onTriggered: { console.log("RADIO timeout", w.player ? "buffer " + w.player.bufferProgress + " playback " + w.player.playbackState + " status " + w.player.status : ""); w.next() } }
    Component.onCompleted: {
        try { if (store.directory) all = JSON.parse(store.directory) } catch (e) {}
        try { if (store.favourites) favs = JSON.parse(store.favourites) } catch (e) {}
        try { if (store.known) good = JSON.parse(store.known) } catch (e) {}
        // older versions knew only Portugal; a new installation starts with the
        // country of the phone's language, or asks
        if (!store.country) {
            var m = /_([A-Z]{2})/.exec(Qt.locale().name), l = Qt.application.arguments.filter(function (a) { return a.indexOf("country=") === 0 })[0]
            if (store.favourites || store.directory) { store.country = "PT"; store.countryName = "Portugal" }
            else if (l || (m && Qt.locale().name !== "C" && !/^en_US/.test(Qt.locale().name))) { store.country = l ? l.slice(8) : m[1]; store.countryName = l ? store.country : Qt.locale().nativeCountryName }
            else askCountry()
        }
        if (due()) load(); else loadMine()
        if (link) listen(-1)
    }

    function search() {
        choosing = true; field.forceActiveFocus()
        if (link) { var x = new XMLHttpRequest(); x.open("GET", link + "/kb"); x.send() }     // opens the keyboard of the car screen
    }

    Item {
    id: ui
    width: w.width / Size.stations; height: w.height / Size.stations; scale: Size.stations; transformOrigin: Item.TopLeft

    // ---- top bar
    Rectangle {
        id: bar
        width: parent.width; height: 104; color: "#1b2026"
        StationLogo { id: nowLogo; visible: w.current !== null; x: 20; width: 80; height: 80; anchors.verticalCenter: parent.verticalCenter; station: w.current }
        Column {
            x: w.current ? 120 : 28; anchors.verticalCenter: parent.verticalCenter; width: buttons.x - x - 16
            Text { color: "white"; font.pixelSize: 38; width: parent.width; elide: Text.ElideRight; text: w.picking ? "Choose a country" : w.current ? w.current.name : w.choosing ? "All stations" : "Radio" }
            Text { color: w.live ? "#6fdc8c" : "#c3cad1"; font.pixelSize: 24; width: parent.width; elide: Text.ElideRight
                text: w.note || (w.picking ? (w.countries.length ? w.lands.length + " countries" : "Loading…") : w.choosing ? w.shown.length + " stations. " + (w.chip || w.query.trim() ? "Tap the star to keep one." : w.when()) : w.favs.length ? "Your favourites" : "No favourites yet: tap All") }
        }
        Row {
            id: buttons
            anchors.right: parent.right; anchors.rightMargin: 20; anchors.verticalCenter: parent.verticalCenter; spacing: 14
            Rectangle {
                visible: w.current !== null && !(w.link && w.width < 800); width: 96; height: 76; radius: 16; color: stop.pressed ? "#e95420" : "#2c343d"
                Rectangle { width: 28; height: 28; radius: 4; color: "white"; anchors.centerIn: parent }
                MouseArea { id: stop; anchors.fill: parent; onClicked: w.quiet() }
            }
            Rectangle {
                width: 76; height: 76; radius: 16; color: look.pressed ? "#e95420" : "#2c343d"
                Canvas { anchors.centerIn: parent; width: 40; height: 40; onPaint: { var c = getContext("2d"); c.strokeStyle = "white"; c.lineWidth = 5; c.beginPath(); c.arc(16, 16, 11, 0, 7); c.stroke(); c.beginPath(); c.moveTo(24, 24); c.lineTo(36, 36); c.stroke() } }
                MouseArea { id: look; anchors.fill: parent; onClicked: w.search() }
            }
            Rectangle {
                visible: w.choosing && !w.picking && !(w.current && ui.width < 900); width: 76; height: 76; radius: 16; color: upd.pressed ? "#e95420" : "#2c343d"
                Canvas { anchors.centerIn: parent; width: 44; height: 44; opacity: w.updating ? 0.4 : 1
                    onPaint: { var c = getContext("2d"); c.strokeStyle = "white"; c.fillStyle = "white"; c.lineWidth = 5; c.beginPath(); c.arc(22, 22, 15, -0.5, 4.6); c.stroke(); c.beginPath(); c.moveTo(21, 0); c.lineTo(34, 8); c.lineTo(21, 16); c.closePath(); c.fill() } }
                MouseArea { id: upd; anchors.fill: parent; enabled: !w.updating; onClicked: { w.forced = true; w.load(); w.forced = false } }
            }
            Rectangle {
                width: ui.width < 800 ? 122 : 150; height: 76; radius: 16; color: pick.pressed ? "#e95420" : w.choosing ? "#2e7d4f" : "#2c343d"
                Text { anchors.centerIn: parent; color: "white"; font.pixelSize: ui.width < 800 ? 22 : 26; text: w.choosing ? "Favourites" : "All" }
                MouseArea { id: pick; anchors.fill: parent; onClicked: { w.choosing = w.picking ? false : !w.choosing; w.picking = false; w.letter = ""; w.chip = 0; field.text = ""; field.focus = false } }
            }
        }
    }

    // ---- favourites
    GridView {
        id: grid
        visible: !w.choosing
        anchors { left: parent.left; right: parent.right; top: bar.bottom; bottom: parent.bottom; leftMargin: 16; topMargin: 12 }
        clip: true
        cellWidth: Math.floor(width / Math.max(3, Math.floor(width / 190))); cellHeight: 130
        model: w.favs.length
        delegate: Item {
            width: grid.cellWidth; height: grid.cellHeight
            property var s: w.favs[index]
            StationLogo {
                anchors { fill: parent; rightMargin: 16; bottomMargin: 12 }
                station: s; big: true
                selected: w.current !== null && s !== undefined && w.current.key === s.key
                onTapped: w.play(s)
            }
            Rectangle {            // the directory could not open it
                visible: s !== undefined && s.off === true; x: 8; y: 8; width: off.implicitWidth + 16; height: 30; radius: 8; color: "#b3261e"
                Text { id: off; anchors.centerIn: parent; color: "white"; font.pixelSize: 18; text: "offline?" }
            }
        }
    }

    // ---- all stations
    Item {
        visible: w.choosing
        anchors { left: parent.left; right: parent.right; top: bar.bottom; bottom: parent.bottom }
        Rectangle {                // search
            id: box
            visible: field.activeFocus || field.text !== ""
            x: 16; y: 8; width: parent.width - 32; height: visible ? 56 : 0; radius: 12; color: "#232a31"; border.width: 2; border.color: field.activeFocus ? "#e95420" : "#3a434c"
            Text { anchors.verticalCenter: parent.verticalCenter; x: 18; color: "#7d8891"; font.pixelSize: 26; text: w.picking ? "Name of the country" : "Name or genre, all countries"; visible: field.text === "" }
            TextInput { id: field; x: 18; width: parent.width - 90; anchors.verticalCenter: parent.verticalCenter; color: "white"; font.pixelSize: 28; clip: true; onTextChanged: w.query = text }
            MouseArea { anchors.fill: parent; onClicked: w.search() }
            Item { width: 64; height: parent.height; anchors.right: parent.right
                Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 34; text: "×" }
                MouseArea { anchors.fill: parent; onClicked: { field.text = ""; field.focus = false } } }
        }
        Flickable {                // genres and first letter of the name
            id: letters
            visible: !box.visible && !w.picking; height: visible ? 62 : 0; y: box.visible ? box.y + box.height + 8 : 0
            width: parent.width; contentWidth: lrow.width + 32; clip: true
            Row {
                id: lrow; x: 16; y: 8; spacing: 8
                Rectangle {        // country
                    width: land.implicitWidth + 32; height: 48; radius: 12; color: cty.pressed ? "#e95420" : "#2e5a7d"
                    Text { id: land; anchors.centerIn: parent; color: "white"; font.pixelSize: 22; text: (store.countryName || store.country || "Country") + "  ▾" }
                    MouseArea { id: cty; anchors.fill: parent; onClicked: w.askCountry() }
                }
                Repeater {
                    model: w.chips
                    Rectangle {
                        visible: index !== w.mineChip || w.mine.length > 0
                        width: ct.implicitWidth + 32; height: 48; radius: 12; color: w.letter === "" && w.chip === index ? "#e95420" : "#2c343d"
                        Text { id: ct; anchors.centerIn: parent; color: "white"; font.pixelSize: 22; text: modelData[0] }
                        MouseArea { anchors.fill: parent; onClicked: { w.letter = ""; w.chip = index; list.positionViewAtBeginning() } }
                    }
                }
                Repeater {
                    model: ["0"].concat("abcdefghijklmnopqrstuvwxyz".split(""))
                    Rectangle {
                        width: 50; height: 48; radius: 12
                        color: w.letter === modelData ? "#e95420" : "#232a31"
                        Text { anchors.centerIn: parent; color: "white"; font.pixelSize: modelData === "0" ? 18 : 24; text: modelData === "0" ? "0-9" : modelData.toUpperCase() }
                        MouseArea { anchors.fill: parent; onClicked: { w.chip = 0; w.letter = modelData; list.positionViewAtBeginning() } }
                    }
                }
            }
        }
        GridView {
            id: list
            visible: !w.picking
            anchors { left: parent.left; right: parent.right; top: letters.bottom; bottom: parent.bottom; leftMargin: 16 }
            clip: true
            cellWidth: Math.floor(width / (width < 800 ? 1 : 2)); cellHeight: 94
            model: w.shown.length
            delegate: Item {
                width: list.cellWidth; height: list.cellHeight
                property var s: w.shown[index]
                property bool fav: s !== undefined && w.isFav(s)
                Rectangle {
                    anchors { fill: parent; rightMargin: 14; bottomMargin: 10 }
                    radius: 14; color: row.pressed ? "#38424c" : w.current && s && w.current.key === s.key ? "#2e4a3a" : "#1e242a"
                    StationLogo { id: small; x: 8; anchors.verticalCenter: parent.verticalCenter; width: 68; height: 68; station: s }
                    Text { anchors { left: small.right; leftMargin: 14; right: star.left; verticalCenter: parent.verticalCenter }
                        color: "white"; font.pixelSize: 24; maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight; lineHeight: 0.9; text: s ? s.name + (s.land ? "  (" + s.land + ")" : "") + (s.off ? "  · may be offline" : "") : "" }
                    MouseArea { id: row; anchors.fill: parent; onClicked: w.play(s) }
                    Item {
                        id: star
                        width: 84; height: parent.height; anchors.right: parent.right
                        Text { anchors.centerIn: parent; font.pixelSize: 46; color: fav ? "#ffc83d" : "#66707a"; text: fav ? "★" : "☆" }
                        MouseArea { anchors.fill: parent; onClicked: w.toggle(s) }
                    }
                }
            }
        }
        GridView {                 // countries
            id: world
            visible: w.picking
            anchors { left: parent.left; right: parent.right; top: letters.bottom; bottom: parent.bottom; leftMargin: 16; topMargin: 8 }
            clip: true; cellWidth: Math.floor(width / Math.max(2, Math.floor(width / 330))); cellHeight: 78; model: w.picking ? w.lands.length : 0
            delegate: Item {
                width: world.cellWidth; height: world.cellHeight
                property var c: w.lands[index]
                Rectangle {
                    anchors { fill: parent; rightMargin: 12; bottomMargin: 10 } radius: 14; color: cm.pressed ? "#38424c" : c && c.code === w.country ? "#2e4a3a" : "#1e242a"
                    Text { anchors { left: parent.left; leftMargin: 18; right: cn.left; rightMargin: 8; verticalCenter: parent.verticalCenter } color: "white"; font.pixelSize: 24; elide: Text.ElideRight; text: c ? c.name : "" }
                    Text { id: cn; anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter } color: "#7d8891"; font.pixelSize: 20; text: c ? c.n : "" }
                    MouseArea { id: cm; anchors.fill: parent; onClicked: w.choose(c) }
                }
            }
        }
    }
    }
}
