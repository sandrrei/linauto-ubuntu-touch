#!/usr/bin/env python3
"""Connects the menu on the car screen to the music that is playing. Runs inside menu.sh.
Serves only this phone (127.0.0.1) and only those who know the key of this session.
  python3 panel.py file-for-the-address"""
import calendar, ctypes, gzip, http.client, json, os, re, secrets, subprocess, sys, threading, time, unicodedata, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, quote, unquote, urlparse

KEY = secrets.token_urlsafe(16)
cv = threading.Condition()
state = {"v": 1, "kb": 0, "touch": 0, "radio": None, "player": None, "stations": None, "song": None, "call": None}
cmds = []            # orders for the radio application: (time, order)
served = 0           # how many of them it has
polls = [0, 0.0]     # radio application: requests waiting, time of the last one
P = "org.mpris.MediaPlayer2"


def change(**k):
    with cv:
        if any(state.get(n) != x for n, x in k.items()):
            state.update(k); state["v"] += 1; cv.notify_all()


def now():
    """What to show: what plays now, else what played last."""
    r, p, s = state["radio"], state["player"], state["song"]
    if r and s and s["url"] == r.get("url") and r.get("playing"): r = dict(r, song=s["text"], cover=s["cover"])
    for x in (r, p):
        if x and x.get("playing"): return x
    return r or p


def answers(u):
    """The address to use if this station answers, else "". Closes the connection at once."""
    if not u.startswith(("http://", "https://")): return ""
    try:
        with urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent": "Mozilla/5.0"}), timeout=4) as r:
            t = (r.headers.get("Content-Type") or "").lower()
            if re.search(r"scpls|mpegurl", t):      # playlist: the address is inside
                m = re.search(r"^(?:File\d+=)?(https?://\S+)", r.read(4000).decode("latin-1"), re.M | re.I)
                return m.group(1) if m else ""
            return u if re.match(r"audio|application/(ogg|octet)", t) else ""
    except http.client.BadStatusLine as e: return u if "ICY 200" in str(e) else ""    # old servers
    except Exception: return ""


def probe(urls):
    """Those that answer, in order. The first of the list has most listeners, the others may be
    variants of the station: if they answer earlier, the ones before them get 1.5 s more."""
    c = threading.Condition(); got = {}; t0 = time.time()
    def one(i, u):
        x = answers(u)
        with c: got[i] = x; c.notify_all()
    for i, u in enumerate(urls): threading.Thread(target=one, args=(i, u), daemon=True).start()
    with c:
        limit = t0 + 4.5
        while len(got) < len(urls) and time.time() < limit:
            first = next(i for i in range(len(urls)) if i not in got or got[i])
            if got.get(first): break
            if any(got.values()): limit = min(limit, time.time() + 1.5) if limit == t0 + 4.5 else limit
            c.wait(max(0.01, limit - time.time()))
        return [[urls[i], got[i]] for i in sorted(got) if got[i]]


# ---- name of the song, like RDS: stations send it inside the stream ("ICY" metadata)
def song_of(title, station=""):
    """Clean text of a StreamTitle, "" if it is not a song."""
    t = re.sub(r"\s+", " ", title).strip(" -")
    m = re.search(r'text="([^"]*)"', t)            # "Artist - text="Song" song_spot=..."
    if m: t = (t.split("text=")[0].strip(" -") + " - " + m.group(1)).strip(" -")
    if re.search(r"adw_ad|adcontext|^https?://|\.(mp3|aac|m4a)$", t, re.I) or not re.search(r"\w", t): return ""
    f = lambda x: re.sub(r"[^a-z0-9]", "", plain(x))
    return "" if f(t) in ("", "unknown", "live", f(station)) else t[:160]


def plain(t): return "".join(c for c in unicodedata.normalize("NFD", t.lower()) if not unicodedata.combining(c))


def stream_title(u):
    """Title the station sends now; None if it sends none at all. Reads up to the first one and closes."""
    q = urllib.request.Request(u, headers={"User-Agent": "Mozilla/5.0", "Icy-MetaData": "1"})
    with urllib.request.urlopen(q, timeout=6) as r:
        n = int(r.headers.get("icy-metaint") or 0)
        if not 0 < n <= 65536: return None
        for i in range(2):
            if len(r.read(n)) < n: return ""
            b = r.read(1); b = r.read(b[0] * 16) if b and b[0] else b""
            if b:
                try: t = b.decode()
                except UnicodeDecodeError: t = b.decode("latin-1")
                m = re.search(r"StreamTitle='(.*?)';(?:\s*\w+='|\s*\0|\s*$)", t, re.S)
                return m.group(1) if m else ""
    return ""


covers = {}
def cover(text):
    """Picture of the album from Deezer's public search, "" if it is not surely this song."""
    if text not in covers:
        if len(covers) > 200: covers.clear()
        covers[text] = ""
        words = lambda t: set(re.findall(r"\w{2,}", plain(t)))
        q = re.sub(r"[(\[].*?[)\]]|\b(feat|ft)\b.*?(?= - |$)", " ", text)
        try:
            with urllib.request.urlopen("https://api.deezer.com/search?limit=5&q=" + quote(re.sub(r"\s+", " ", q.replace(" - ", " "))), timeout=6) as r: l = json.load(r).get("data", [])
            for x in l:
                if words(x["artist"]["name"]) & words(text) and words(x["title_short"]) & words(text):
                    covers[text] = x["album"].get("cover_big") or ""; break
        except Exception as e: covers.pop(text); print("cover:", str(e)[:120], flush=True); return ""
    return covers[text]


def songs():
    """While a station plays: asks for the title every 20 s (one block of the stream, 10 to 60 KB)."""
    seen = None; wait = 0
    while True:
        time.sleep(1); r = state["radio"]; u = r.get("url") if r and r.get("playing") else None
        if not u or not u.startswith(("http://", "https://")) or re.search(r"\.m3u8(\?|$)", u): seen = None; continue
        if u != seen: seen = u; wait = time.time() + 3      # the sound first
        if time.time() < wait: continue
        wait = time.time() + 20
        try:
            t = stream_title(u)
            if t is None: wait = time.time() + 86400; print("song: this station sends no titles", flush=True); continue
            t = song_of(t, r.get("title", ""))
        except Exception as e: wait = time.time() + 60; print("song:", str(e)[:120], flush=True); continue
        old = state["song"]
        if old and old["url"] == u and old["text"] == t: continue
        change(song={"url": u, "text": t, "cover": ""}); print(time.strftime("%T"), "song:", t, flush=True)
        if t: change(song={"url": u, "text": t, "cover": cover(t)})


# ---- directory of the stations: only what the radio application uses, compressed on the way
HOSTS = ["https://de1.api.radio-browser.info", "https://de2.api.radio-browser.info", "https://all.api.radio-browser.info"]
asked = {}           # path: (time, answer)
def directory(path, hosts, fresh):
    if not fresh and path in asked and time.time() - asked[path][0] < 1800: return asked[path][1]
    for h in hosts or HOSTS:
        t0 = time.time()
        try:
            q = urllib.request.Request(h + "/json/" + path, headers={"User-Agent": "linauto-ubuntu-touch", "Accept-Encoding": "gzip"})
            with urllib.request.urlopen(q, timeout=12) as r:
                b = r.read(30000000); n = len(b)
                if r.headers.get("Content-Encoding") == "gzip": b = gzip.decompress(b)
            l = json.loads(b)
            if not isinstance(l, list): continue
        except Exception as e: print("directory:", h, str(e)[:120], flush=True); continue
        if not path.startswith("countries"):
            l = [{"stationuuid": x.get("stationuuid"), "name": x.get("name") or "", "url": x.get("url_resolved") or x.get("url") or "", "favicon": x.get("favicon") or "", "tags": (x.get("tags") or "")[:120],
                  "countrycode": x.get("countrycode") or "", "clickcount": x.get("clickcount") or 0, "hls": x.get("hls"), "lastcheckok": x.get("lastcheckok")} for x in l]
        print("directory: %s %d entries, %d KB, %d ms" % (path.split("?")[0], len(l), n // 1024, (time.time() - t0) * 1000), flush=True)
        if len(asked) > 40: asked.clear()
        asked[path] = (time.time(), l); return l
    return None


# ---- own stations and lists (stations.txt)
def get(u):
    """Text of a list; a live stream given by mistake is not read."""
    with urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent": "Mozilla/5.0"}), timeout=10) as r:
        if re.match(r"audio/(?!.*(mpegurl|scpls))|video/", (r.headers.get("Content-Type") or "").lower()): return None
        return r.read(3000000).decode("utf-8", "replace")


def parse(text, base=""):
    """Stations of an M3U or PLS list."""
    out = []; name = logo = tags = ""
    if re.match(r"\s*\[playlist\]", text, re.I):
        e = dict(re.findall(r"^\s*(\w+?)\s*=\s*(.*?)\s*$", text, re.M)); e = {k.lower(): v for k, v in e.items()}
        return [{"name": e.get("title" + k[4:]) or v, "url": v, "logo": "", "tags": ""} for k, v in e.items() if re.match(r"file\d+$", k) and v.startswith("http")]
    if "#EXT-X-" in text: return []            # one station (HLS), not a list
    for l in text.lstrip("\ufeff").splitlines():
        l = l.strip()
        if l.startswith("#EXTINF"):
            a = dict(re.findall(r'([\w-]+)="([^"]*)"', l)); name = re.sub(r'^#EXTINF:[^,"]*(?:"[^"]*"[^,"]*)*,', "", l).strip() or a.get("tvg-name", "")
            logo = a.get("tvg-logo", ""); tags = a.get("group-title", "")
        elif l.startswith(("http://", "https://")):
            out.append({"name": name or l.split("/")[2], "url": l, "logo": logo, "tags": tags}); name = logo = tags = ""
    return out


def own(file="stations.txt"):
    """stations.txt: "Name | address" for one station, only an address for a whole list."""
    out = []; bad = []
    try: lines = open(file, encoding="utf-8").read().splitlines()
    except OSError: return {"stations": [], "bad": []}
    for l in lines:
        l = l.strip()
        if not l or l[0] == "#": continue
        p = [x.strip() for x in l.split("|")]
        if len(p) > 1 and p[1].startswith(("http://", "https://")): out.append({"name": p[0], "url": p[1], "logo": p[2] if len(p) > 2 else "", "tags": ""})
        elif p[0].startswith(("http://", "https://")):
            try: t = get(p[0]); x = parse(t) if t else []
            except Exception as e: x = []; print("list:", p[0], str(e)[:120], flush=True)
            out += x
            if not x: bad.append(p[0])
        else: bad.append(l)
    return {"stations": out[:3000], "bad": bad}


# ---- equalizer (eq/parec.c reads the file)
EQ = os.environ.get("LINAUTO_EQ") or "eq.conf"
def sound(new=None):
    try: x = json.load(open(EQ))
    except (OSError, ValueError): x = {}
    ok = lambda g: isinstance(g, list) and len(g) == 5 and all(isinstance(v, (int, float)) and abs(v) <= 12 for v in g)
    x = {"name": str(x.get("name", "Flat"))[:20], "gains": x["gains"] if ok(x.get("gains")) else [0] * 5, "custom": x["custom"] if ok(x.get("custom")) else [0] * 5}
    if new and ok(new.get("gains")) and ok(new.get("custom")):
        x = {"name": str(new["name"])[:20], "gains": new["gains"], "custom": new["custom"]}
        with open(EQ + ".new", "w") as f: json.dump(x, f)
        os.replace(EQ + ".new", EQ)
    return x


# ---- phone: recent calls (history-service) and calls through oFono
def recent_calls(limit=40):
    import sqlite3
    f = os.path.expanduser("~/.local/share/history-service/history.sqlite")
    try:
        c = sqlite3.connect("file:%s?mode=ro" % f, uri=True, timeout=2)
        cols = [r[1] for r in c.execute("pragma table_info(voice_events)")]
        who = next((x for x in ("remoteParticipant", "participantId", "threadId") if x in cols), None)
        if not who: return {"error": "no call history"}
        rows = c.execute("select %s, timestamp, senderId, %s from voice_events order by timestamp desc limit ?" % (who, "missed" if "missed" in cols else "0"), (limit,)).fetchall()
    except Exception as e:
        return {"error": "call history: %s" % str(e)[:80]}
    out = []
    for number, ts, sender, missed in rows:
        try: t = calendar.timegm(time.strptime(str(ts)[:19], "%Y-%m-%dT%H:%M:%S")) if "T" in str(ts) else float(ts)   # UTC
        except Exception: t = 0
        out.append({"number": number or "", "time": t, "kind": "missed" if missed else ("out" if sender == "self" else "in")})
    return {"calls": out}


def ofono(path, iface):
    import dbus
    return dbus.Interface(dbus.SystemBus().get_object("org.ofono", path), iface)


def modems():
    """Modems that can call now: SIM in and network registered. {path, name, ims}"""
    out = []
    for path, p in ofono("/", "org.ofono.Manager").GetModems():
        ifs = [str(i) for i in p.get("Interfaces", [])]
        if not p.get("Online") or "org.ofono.VoiceCallManager" not in ifs: continue
        try:
            if not ofono(path, "org.ofono.SimManager").GetProperties().get("Present"): continue
            n = ofono(path, "org.ofono.NetworkRegistration").GetProperties()
            if n.get("Status") not in ("registered", "roaming"): continue
        except Exception: continue
        out.append({"path": str(path), "name": str(n.get("Name") or path), "ims": "org.ofono.IpMultimediaSystem" in ifs})
    return out


def default_sim():
    for schema in ("com.lomiri.phone", "com.ubuntu.phone"):
        try:
            v = subprocess.run(["gsettings", "get", schema, "default-sim-for-calls"], capture_output=True, text=True, timeout=3).stdout.strip().strip("'")
            if v: return v
        except Exception: pass
    return ""


def call(number, modem=""):
    if not re.fullmatch(r"\+?[0-9*#]{3,20}", number): return {"ok": False, "error": "not a number"}
    try:
        ms = modems()
        if not ms: return {"ok": False, "error": "no mobile network"}
        pick = [m for m in ms if m["path"] == modem] or (ms if len(ms) == 1 else [])
        if not pick:                    # SIM and eSIM both on: the screen asks, the default for calls first
            d = default_sim()
            return {"ok": False, "choose": sorted(({**m, "default": m["path"] == d} for m in ms), key=lambda m: not m["default"])}
        ofono(pick[0]["path"], "org.ofono.VoiceCallManager").Dial(number, "default")
        print(time.strftime("%T"), "phone: call started on", pick[0]["path"], flush=True)
        return {"ok": True}
    except Exception as e:
        return {"ok": False, "error": str(e).split(":")[-1].strip()[:80]}


def calls():
    """Follows the phone's calls (once a second) for the call screen in the car."""
    seen = None
    while True:
        time.sleep(1)
        c = None
        try:
            for path, p in ofono("/", "org.ofono.Manager").GetModems():
                if "org.ofono.VoiceCallManager" not in [str(i) for i in p.get("Interfaces", [])]: continue
                for cp, cpr in ofono(path, "org.ofono.VoiceCallManager").GetCalls():
                    x = {"path": str(cp), "number": str(cpr.get("LineIdentification", "")), "state": str(cpr.get("State", ""))}
                    if not c or x["state"] in ("incoming", "active"): c = x
        except Exception as e:
            if seen != "error": print("phone: oFono:", str(e)[:120], flush=True); seen = "error"
            continue
        if c != state["call"]:
            change(call=c); print(time.strftime("%T"), "phone:", c["state"] if c else "no call", flush=True)
        seen = None


def call_do(what):
    c = state["call"]
    if not c: return {"ok": False}
    try:
        ofono(c["path"], "org.ofono.VoiceCall").Answer() if what == "answer" else ofono(c["path"], "org.ofono.VoiceCall").Hangup()
        return {"ok": True}
    except Exception as e:
        return {"ok": False, "error": str(e).split(":")[-1].strip()[:80]}


class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def do_GET(self):
        u = urlparse(self.path); part = u.path.strip("/").split("/"); q = {k: v[0] for k, v in parse_qs(u.query).items()}
        if len(part) != 2 or not secrets.compare_digest(part[0], KEY): return self.reply(403, {})
        what = part[1]; v = int(q.get("v", 0))
        if what == "state":            # waits until there is news
            with cv:
                cv.wait_for(lambda: state["v"] != v, 20)
                return self.reply(200, {"v": state["v"], "kb": state["kb"], "touch": state["touch"], "now": now(), "stations": state["stations"], "call": state["call"]})
        if what == "radio":            # the radio application tells what plays
            x = json.loads(q["j"]); change(radio=dict(x, app="radio") if x else None)
        elif what == "probe":
            return self.reply(200, {"yes": probe([str(u) for u in json.loads(q["j"])][:12])})
        elif what == "dir": return self.reply(200, directory(q["p"], json.loads(q.get("h", "[]")), "fresh" in q))
        elif what == "own": return self.reply(200, own())
        elif what == "calls": return self.reply(200, recent_calls())
        elif what == "call": return self.reply(200, call(q.get("n", ""), q.get("m", "")))
        elif what in ("answer", "hangup"): return self.reply(200, call_do(what))
        elif what == "eq": return self.reply(200, sound(json.loads(q["j"]) if "j" in q else None))
        elif what == "kb":
            change(kb=state["kb"] + 1)
        elif what == "stations":       # favourites, for the list in the panel
            change(stations=json.loads(q["j"]))
        elif what == "cmd":            # the radio application waits for orders
            global served
            with cv:
                # just started: an order that started it is still valid
                if v < 0: v = served if cmds and time.time() - cmds[-1][0] < 25 else len(cmds)
                polls[0] += 1
                cv.wait_for(lambda: len(cmds) > v, 20)
                polls[0] -= 1; polls[1] = time.time(); served = len(cmds); out = [c for t, c in cmds[v:]]
            return self.reply(200, {"v": served, "c": out})
        elif what == "do":
            n = now()
            if q["c"].startswith("play:") or (n and n["app"] == "radio"):
                with cv: cmds.append((time.time(), q["c"])); cv.notify_all()
            elif n: threading.Thread(target=order, args=(q["c"],), daemon=True).start()
        self.reply(200, {})
    def reply(self, code, x):
        b = json.dumps(x).encode()
        try:
            self.send_response(code); self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
        except OSError: pass


def bus():
    """The phone's usual bus (the one of the menu belongs to the car screen)."""
    import dbus, dbus.bus
    a = os.environ.get("PANEL_BUS") or "unix:path=/run/user/%d/bus" % os.getuid()
    return dbus.bus.BusConnection(a)


def players(b):
    import dbus
    d = dbus.Interface(b.get_object("org.freedesktop.DBus", "/org/freedesktop/DBus"), "org.freedesktop.DBus")
    return [n for n in d.ListNames() if n.startswith(P + ".")]


current = [None]
def order(c):
    import dbus
    try:
        o = bus().get_object(current[0], "/org/mpris/MediaPlayer2", introspect=False)
        m = {"play": "Play", "pause": "Pause", "next": "Next", "prev": "Previous"}.get(c)
        if m: getattr(dbus.Interface(o, P + ".Player"), m)(timeout=4)
    except Exception as e: print("order", c, "failed:", e, flush=True)


def watch():
    """Follows the Music application (and others) through the usual MPRIS interface."""
    last = None; b = None; parent = os.getppid()
    while True:
        if os.getppid() != parent: os._exit(0)      # the menu closed
        if state["radio"] and not polls[0] and polls[1] and time.time() - polls[1] > 5: change(radio=None)   # radio application closed
        try:
            import dbus
            b = b or bus(); seen = None; names = players(b); log = []
            for n in names:
                try:
                    g = dbus.Interface(b.get_object(n, "/org/mpris/MediaPlayer2", introspect=False), "org.freedesktop.DBus.Properties").GetAll(P + ".Player", timeout=4)
                except Exception as e: log.append("%s: %s" % (n, str(e)[:120])); continue
                m = g.get("Metadata", {}); s = str(g.get("PlaybackStatus", "")); log.append("%s %s" % (n, s))
                t = str(m.get("xesam:title", "")); t = "" if t.startswith("<") else t; a = m.get("xesam:artist", "")
                a = ", ".join(map(str, a)) if not isinstance(a, str) else str(a)
                # the radio application uses media-hub too, but it reports by itself
                if s in ("Playing", "Paused") and (t or s == "Playing") and not (state["radio"] and state["radio"].get("playing")):
                    x = {"app": "music", "title": t or "Music", "sub": a, "art": str(m.get("mpris:artUrl", "")), "playing": s == "Playing", "skip": True}
                    if not seen or x["playing"]: seen = x; current[0] = n
            change(player=seen)
            if log != last: print(time.strftime("%T"), "players:", log, flush=True); last = log
        except Exception as e:
            b = None
            if str(e) != last: print(time.strftime("%T"), "players:", e, flush=True); last = str(e)
        time.sleep(1.5)


def touches():
    """The compositor says when the active application was touched."""
    try:
        p = subprocess.Popen(["gdbus", "monitor", "--session", "--dest", "org.linauto.Car", "--object-path", "/org/linauto/Car"],
                             stdout=subprocess.PIPE, text=True, preexec_fn=lambda: ctypes.CDLL(None).prctl(1, 15))   # ends with us
        for l in p.stdout:
            if "AppTouched" in l: change(touch=state["touch"] + 1)
    except OSError as e: print("touches:", e, flush=True)


s = ThreadingHTTPServer(("127.0.0.1", 0), H); s.daemon_threads = True
f = sys.argv[1]; fd = os.open(f + ".new", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
os.write(fd, ("http://127.0.0.1:%d/%s" % (s.server_port, KEY)).encode()); os.close(fd); os.replace(f + ".new", f)
threading.Thread(target=watch, daemon=True).start()
threading.Thread(target=songs, daemon=True).start()
threading.Thread(target=calls, daemon=True).start()
if len(sys.argv) > 2: threading.Thread(target=touches, daemon=True).start()
s.serve_forever()
