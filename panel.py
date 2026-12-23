#!/usr/bin/env python3
"""Connects the menu on the car screen to the music that is playing. Runs inside menu.sh.
Serves only this phone (127.0.0.1) and only those who know the key of this session.
  python3 panel.py file-for-the-address"""
import calendar, ctypes, gzip, http.client, json, os, re, secrets, subprocess, sys, threading, time, unicodedata, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, quote, unquote, urlparse

KEY = secrets.token_urlsafe(16)
cv = threading.Condition()
state = {"v": 1, "kb": 0, "touch": 0, "car": 0, "radio": None, "player": None, "stations": None, "song": None, "call": None}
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


def fold_dark():
    """True when the phone uses the dark theme (System Settings, Background & Appearance)."""
    for f in ("~/.config/lomiri-ui-toolkit/theme.ini", "~/.config/ubuntu-ui-toolkit/theme.ini"):
        try:
            t = open(os.path.expanduser(f)).read()
            return "Dark" in t
        except Exception: pass
    return None


def status():
    """Mobile signal and the phone's theme for the home screen."""
    out = {"signal": 0, "tech": "", "dark": fold_dark()}
    try:
        st = satellites()
        if st: out.update(sats=st[0] or st[1], satsSeen=st[1])
    except Exception: pass
    try: out["lls"] = location_owner()
    except Exception: pass
    try:
        r = radio_gps()
        if r: out.update(sats=r[0], satsSeen=r[1], satsFrom="radio")
    except Exception: pass
    try:
        for m in modems():
            n = ofono(m["path"], "org.ofono.NetworkRegistration").GetProperties()
            out.update(signal=int(n.get("Strength", 0)), tech=str(n.get("Technology", "")), name=m["name"]); break
    except Exception: pass
    return out


def activity():
    """Calls and messages per day of this month, for the circle on the home screen."""
    import sqlite3
    f = os.path.expanduser("~/.local/share/history-service/history.sqlite")
    t = time.localtime(); start = time.mktime((t.tm_year, t.tm_mon, 1, 0, 0, 0, 0, 0, -1))
    days = [{"in": 0, "out": 0, "missed": 0, "sms": 0} for _ in range(31)]
    unread = 0
    def day(ts):
        try: u = calendar.timegm(time.strptime(str(ts)[:19], "%Y-%m-%dT%H:%M:%S")) if "T" in str(ts) else float(ts)
        except Exception: return None
        return time.localtime(u).tm_mday - 1 if u >= start else None
    try:
        c = sqlite3.connect("file:%s?mode=ro" % f, uri=True, timeout=2)
        since = time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(start))
        vc = [r[1] for r in c.execute("pragma table_info(voice_events)")]
        for ts, sender, missed in c.execute("select timestamp, senderId, %s from voice_events where timestamp >= ?" % ("missed" if "missed" in vc else "0"), (since,)):
            d = day(ts)
            if d is not None: days[d]["missed" if missed else "out" if sender == "self" else "in"] += 1
        tc = [r[1] for r in c.execute("pragma table_info(text_events)")]
        for ts, new in c.execute("select timestamp, %s from text_events where timestamp >= ?" % ("newEvent" if "newEvent" in tc else "0"), (since,)):
            d = day(ts)
            if d is not None: days[d]["sms"] += 1
        if "newEvent" in tc: unread = c.execute("select count(*) from text_events where newEvent = 1").fetchone()[0]
    except Exception as e:
        return {"error": str(e)[:80], "days": days[:monthlen(t)], "today": t.tm_mday - 1, "unread": 0}
    return {"days": days[:monthlen(t)], "today": t.tm_mday - 1, "unread": unread}


def monthlen(t):
    return calendar.monthrange(t.tm_year, t.tm_mon)[1]


def call_do(what):
    c = state["call"]
    if not c: return {"ok": False}
    try:
        ofono(c["path"], "org.ofono.VoiceCall").Answer() if what == "answer" else ofono(c["path"], "org.ofono.VoiceCall").Hangup()
        return {"ok": True}
    except Exception as e:
        return {"ok": False, "error": str(e).split(":")[-1].strip()[:80]}


# ---- speed cameras: fixed ones and average speed sections from OpenStreetMap (ODbL)
CAMS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "cameras.json")
cams = {"list": [], "at": 0, "count": 0}
# public Overpass servers, the one that answered best first (2026-12-19: overpass-api.de timed out,
# kumi.systems answered with "osm3s_osm_base: No such file or directory")
OVERPASS = ("https://overpass.private.coffee/api/interpreter", "https://overpass-api.de/api/interpreter",
            "https://maps.mail.ru/osm/tools/overpass/api/interpreter", "https://overpass.kumi.systems/api/interpreter")
DIRS = {"N": 0, "NNE": 22, "NE": 45, "ENE": 67, "E": 90, "ESE": 112, "SE": 135, "SSE": 157,
        "S": 180, "SSW": 202, "SW": 225, "WSW": 247, "W": 270, "WNW": 292, "NW": 315, "NNW": 337}


def num(v):
    m = re.match(r"\s*(\d+)", str(v or ""))
    return int(m.group(1)) if m else 0


def direction(v):
    v = str(v or "").strip().upper()
    if v in DIRS: return DIRS[v]
    m = re.match(r"^(\d+(\.\d+)?)$", v)
    return round(float(m.group(1))) % 360 if m else -1


def cams_parse(data):
    """Overpass JSON -> [{a: lat, o: lon, m: limit, d: direction or -1, k: fixed|avg|avgend}]"""
    nodes = {e["id"]: e for e in data.get("elements", []) if e["type"] == "node"}
    out, seen = [], set()
    def add(n, m, d, k):
        if not n or "lat" not in n: return
        key = (round(n["lat"], 4), round(n["lon"], 4), k)
        if key in seen: return
        seen.add(key); out.append({"a": round(n["lat"], 6), "o": round(n["lon"], 6), "m": m, "d": d, "k": k})
    for e in data.get("elements", []):
        t = e.get("tags", {})
        if e["type"] == "node" and t.get("highway") == "speed_camera":
            add(e, num(t.get("maxspeed")), direction(t.get("direction")), "fixed")
    for e in data.get("elements", []):
        t = e.get("tags", {})
        if e["type"] != "relation" or t.get("type") != "enforcement": continue
        m = num(t.get("maxspeed"))
        role = lambda r: [nodes.get(x["ref"]) for x in e.get("members", []) if x["type"] == "node" and x.get("role") == r]
        if t.get("enforcement") == "average_speed":
            for n in role("from"): add(n, m, -1, "avg")
            for n in role("to"): add(n, m, -1, "avgend")
        elif t.get("enforcement") == "maxspeed":
            dev = role("device")
            for n in dev or role("from"):
                add(n, m or num(n.get("tags", {}).get("maxspeed")) if n else m, direction((n or {}).get("tags", {}).get("direction")), "fixed")
    return out


def cams_load():
    try:
        x = json.load(open(CAMS)); cams.update(list=x["list"], at=x["at"], count=len(x["list"]))
    except Exception: pass


def cams_fetch():
    """Once a week, when there is a network; the file stays for the days without one."""
    cams_load()
    while True:
        if time.time() - cams["at"] > 7 * 86400:
            q = ('[out:json][timeout:180];area["ISO3166-1"="PT"][admin_level=2]->.a;'
                 '(node(area.a)[highway=speed_camera];relation(area.a)[type=enforcement][enforcement~"^(maxspeed|average_speed)$"];);'
                 'out body;>;out body qt;')
            for url in OVERPASS:
                try:
                    r = urllib.request.urlopen(urllib.request.Request(url, data=("data=" + quote(q)).encode(), headers={"User-Agent": "linauto-ubuntu-touch"}), timeout=200)
                    lst = cams_parse(json.load(r))
                    if lst:
                        cams.update(list=lst, at=time.time(), count=len(lst))
                        json.dump({"at": cams["at"], "list": lst}, open(CAMS + ".new", "w")); os.replace(CAMS + ".new", CAMS)
                        print(time.strftime("%T"), "speed cameras:", len(lst), flush=True)
                        break
                except Exception as e:
                    print(time.strftime("%T"), "speed cameras:", url, str(e)[:80], flush=True)
        time.sleep(3600)


def cams_near(lat, lon, km=40):
    import math
    dla = km / 111.0; dlo = km / (111.0 * max(0.2, math.cos(math.radians(lat))))
    near = [c for c in cams["list"] if abs(c["a"] - lat) < dla and abs(c["o"] - lon) < dlo]
    return {"cams": near, "count": cams["count"], "at": cams["at"]}


# ---- speed limit of the road where the car is (OpenStreetMap, asked online)
limits = {"cache": {}, "failed": {}, "next": 0}
TILE = 0.02          # about 2.2 x 1.7 km: one Overpass request per tile, kept on disk for 30 days


def limit_tile(lat, lon):
    """Roads with a maxspeed of one tile (cached in run/limits/), or None while Overpass fails."""
    import math
    t = (math.floor(lat / TILE), math.floor(lon / TILE))
    if t in limits["cache"]: return limits["cache"][t]
    d = os.path.join(os.path.dirname(os.path.abspath(__file__)), "run", "limits"); f = os.path.join(d, "%d_%d.json" % t)
    try:
        x = json.load(open(f))
        if x.get("v") == 2 and time.time() - x["t"] < 30 * 86400:      # v2: all roads, with their type
            limits["cache"][t] = x["ways"]; return x["ways"]
    except Exception: pass
    # one failed tile is not asked again for 60 s, and no server more than once every 3 s
    if time.time() - limits["failed"].get(t, 0) < 60 or time.time() < limits["next"]: return None
    s, w = t[0] * TILE - 0.001, t[1] * TILE - 0.001
    q = ('[out:json][timeout:60];way(%f,%f,%f,%f)[highway~"^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street)(_link)?$"];'
         'out tags geom;' % (s, w, s + TILE + 0.002, w + TILE + 0.002))
    for url in OVERPASS:
        if time.time() < limits.setdefault("bad", {}).get(url, 0): continue      # failed a moment ago: not again for 5 min
        limits["next"] = time.time() + 3
        try:
            r = urllib.request.urlopen(urllib.request.Request(url, data=("data=" + quote(q)).encode(), headers={"User-Agent": "linauto-ubuntu-touch"}), timeout=70)
            body = r.read()
            try: data = json.loads(body)
            except ValueError: raise ValueError("not JSON: " + re.sub(r"\s+", " ", re.sub(r"<[^>]+>", " ", body.decode(errors="replace"))).strip()[-120:])
            ways = [{"tags": {k: v for k, v in e.get("tags", {}).items() if k.startswith(("maxspeed", "oneway", "junction", "highway"))},
                     "geometry": [{"lat": round(p["lat"], 6), "lon": round(p["lon"], 6)} for p in e["geometry"]]}
                    for e in data.get("elements", []) if e.get("geometry")]
        except Exception as e:
            limits["bad"][url] = time.time() + 300
            print(time.strftime("%T"), "road limit:", url.split("/")[2], str(e)[:160], flush=True); continue
        os.makedirs(d, exist_ok=True)
        tmp = f + ".tmp"; json.dump({"v": 2, "t": time.time(), "ways": ways}, open(tmp, "w")); os.replace(tmp, f)
        if len(limits["cache"]) > 40: limits["cache"].clear()
        limits["cache"][t] = ways; limits["failed"].pop(t, None)
        print(time.strftime("%T"), "road limit: tile", t, len(ways), "roads", flush=True)
        return ways
    limits["failed"][t] = time.time()
    return None


# general limits in Portugal (Código da Estrada) when a road has no maxspeed in OpenStreetMap,
# only for road types whose limit does not depend on being inside a town
PT_LIMITS = {"motorway": 120, "motorway_link": 120, "trunk": 100, "trunk_link": 100, "residential": 50, "living_street": 20}


def road_limit(lat, lon, heading):
    """The maxspeed of the nearest road going the car's way, within 30 m; "estimated" when
    it comes from the road type and not from a maxspeed of the map."""
    import math
    ways = limit_tile(lat, lon)
    if ways is None: return {"limit": 0, "error": "no data"}
    kx = math.cos(math.radians(lat)) * 111320; ky = 110540
    best, bd, back = None, 30.0, False
    for w in ways:
        g = w["geometry"]; t = w.get("tags", {})
        for p, q2 in zip(g, g[1:]):
            ax, ay = (p["lon"] - lon) * kx, (p["lat"] - lat) * ky
            bx, by = (q2["lon"] - lon) * kx, (q2["lat"] - lat) * ky
            dx, dy = bx - ax, by - ay; L = dx * dx + dy * dy or 1e-9
            f = max(0, min(1, -(ax * dx + ay * dy) / L))
            d = math.hypot(ax + f * dx, ay + f * dy)
            if d >= bd: continue
            b = False
            if heading >= 0:
                seg = (math.degrees(math.atan2(dx, dy)) + 360) % 360
                off = abs((seg - heading + 180) % 360 - 180)
                oneway = t.get("oneway") in ("yes", "1") or t.get("junction") == "roundabout"
                if off > 50 and (oneway or off < 130): continue      # another road, or the other way of a one-way
                b = off >= 130
            best, bd, back = t, d, b
    if best is None: return {"limit": 0}
    m = num(best.get("maxspeed:backward" if back else "maxspeed:forward") or best.get("maxspeed"))
    if m: return {"limit": m}
    e = PT_LIMITS.get(best.get("highway", ""))
    return {"limit": e, "estimated": True} if e else {"limit": 0}


def radio_gps():
    """Car radio GPS from felix-gpsd: (in use, visible) when fresh and fixed, or None."""
    import json
    f = "/run/felix-gpsd/status"
    if time.time() - os.path.getmtime(f) > 15: return None
    s = json.load(open(f))
    if s.get("radio") != "connected" or not s.get("fix"): return None
    return int(s.get("used", 0)), int(s.get("seen", 0))


# ---- next turn of Pure Maps while it navigates (its D-Bus "navigator", on the phone's bus)
NAV = {"bus": None, "icons": None, "owner": None, "app": "pure-maps"}
def nav_app(b):
    """Which application navigates: LibreMaps is a fork of Pure Maps with the same D-Bus name."""
    owner = str(b.get_name_owner("io.github.rinigus.PureMaps"))
    if owner != NAV["owner"]:
        pid = int(b.call_blocking("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "GetConnectionUnixProcessID", "s", (owner,)))
        try: env = open("/proc/%d/environ" % pid, "rb").read().split(b"\0")
        except OSError: env = []
        libre = any(e.startswith(b"APP_ID=libremaps") for e in env)
        NAV["owner"], NAV["app"] = owner, "libremaps" if libre else "pure-maps"
    return NAV["app"]


def nav_icons():
    """Folder and name pattern of Pure Maps' turn icons, found once (None: not found)."""
    import glob
    if NAV["icons"] is None:
        NAV["icons"] = ""
        for root in ("/opt/click.ubuntu.com", "/usr/share", "/usr/local/share", os.path.expanduser("~/.local/share")):
            hits = glob.glob(root + "/**/turn-right*.svg", recursive=True)
            hits = [h for h in hits if "pure" in h.lower() and "navigation" in h.lower()] or [h for h in hits if "pure" in h.lower()]
            if hits:
                d, f = os.path.split(sorted(hits, key=len)[0]); NAV["icons"] = (d, f.replace("turn-right", "{}", 1)); break
    return NAV["icons"] or None


def nav():
    """What Pure Maps shows for the next turn while it navigates, or {}."""
    import dbus
    try:
        if NAV["bus"] is None: NAV["bus"] = bus()
        o = NAV["bus"].get_object("io.github.rinigus.PureMaps", "/io/github/rinigus/PureMaps/navigator")
        p = o.GetAll("io.github.rinigus.PureMaps.navigator", dbus_interface="org.freedesktop.DBus.Properties")
    except dbus.exceptions.DBusException as e:
        if "ServiceUnknown" not in (e.get_dbus_name() or ""): NAV["bus"] = None
        return {}
    except Exception:
        NAV["bus"] = None; return {}
    if not (p.get("running") and p.get("hasRoute")): return {}
    out = {}
    for k in ("icon", "manDist", "manTime", "narrative", "street", "destDist", "destEta", "destTime", "progress", "roundaboutExit"):
        v = p.get(k)
        if v is None: continue
        out[k] = int(v) if isinstance(v, (dbus.Int32, dbus.Int64, dbus.UInt32)) else str(v)
    try: out["app"] = nav_app(NAV["bus"])
    except Exception: out["app"] = "pure-maps"
    ic = nav_icons()
    if ic and out.get("icon"):
        f = os.path.join(ic[0], ic[1].format(out["icon"]))
        if os.path.exists(f): out["iconUrl"] = "file://" + f
    return out


def car_connections():
    """Counts the car connections of linauto_session (its log): the menu and its
    applications keep running between them, so the menu learns of a new one here."""
    f = os.path.join(os.path.dirname(os.path.abspath(__file__)), "run", "car-linauto.log")
    fh, pos = None, 0
    while True:
        try:
            if fh is None:
                fh = open(f, "rb"); fh.seek(0, 2); pos = fh.tell()
            if os.path.getsize(f) < pos: fh.close(); fh = open(f, "rb"); pos = 0     # a new log
            line = fh.readline()
            if not line: time.sleep(1); continue
            pos = fh.tell()
            if b"linauto_session] car connected" in line:
                print(time.strftime("%T"), "car connected", flush=True); change(car=state["car"] + 1)
            elif b"linauto_session] session ended" in line:
                # the car is gone (ignition off, radio restarted): the sound would go on from the
                # phone's speaker, so pause what plays; it starts again with the next connection
                n = now()
                if n and n.get("playing"):
                    print(time.strftime("%T"), "car gone: pausing", n.get("app"), flush=True)
                    if n.get("app") == "radio":
                        with cv: cmds.append((time.time(), "pause")); cv.notify_all()
                    # media-hub itself too: it plays on even when the application is gone
                    threading.Thread(target=hub_pause, daemon=True).start()
        except OSError:
            fh = None; time.sleep(5)


def location_owner():
    """Unique D-Bus name of the location service: it changes when the service restarts."""
    import dbus
    d = dbus.SystemBus().get_object("org.freedesktop.DBus", "/org/freedesktop/DBus")
    for name in ("com.lomiri.location.Service", "com.ubuntu.location.Service"):
        try: return str(d.GetNameOwner(name, dbus_interface="org.freedesktop.DBus"))
        except Exception: continue
    return ""


def satellites():
    """Satellites from the Ubuntu Touch location service: (in use, visible), or None."""
    import dbus
    for name in ("com.lomiri.location.Service", "com.ubuntu.location.Service"):
        path = "/" + name.replace(".", "/")
        try:
            o = dbus.SystemBus().get_object(name, path)
            v = o.Get(name, "VisibleSpaceVehicles", dbus_interface="org.freedesktop.DBus.Properties")
        except Exception:
            continue
        items = list(v.values()) if hasattr(v, "values") else list(v)
        used = 0
        for it in items:
            flags = [x for x in (it if isinstance(it, (list, tuple, dbus.Struct)) else []) if isinstance(x, dbus.Boolean)]
            if flags and flags[-1]: used += 1
        if not satellites.logged:
            satellites.logged = True; print(time.strftime("%T"), "satellites:", repr(v)[:300], flush=True)
        return used, len(items)
    return None
satellites.logged = False


def beep(n=1, hi=False):
    """Short beeps to the car (the default output while the car is connected)."""
    import math, struct, wave
    f = os.path.join(os.path.dirname(CAMS), "run", "beep-%d-%d.wav" % (n, hi))
    if not os.path.exists(f):
        rate, tone, gap = 22050, 1480 if hi else 990, 0.09
        frames = b""
        for i in range(n):
            for k in range(int(rate * 0.13)):
                env = min(1, k / 200, (int(rate * 0.13) - k) / 200)
                frames += struct.pack("<h", int(12000 * env * math.sin(2 * math.pi * tone * k / rate)))
            frames += b"\0\0" * int(rate * gap)
        with wave.open(f, "wb") as w:
            w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate); w.writeframes(frames)
    try: subprocess.Popen(["paplay", f], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError as e: return {"ok": False, "error": str(e)[:80]}
    return {"ok": True}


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
                return self.reply(200, {"v": state["v"], "kb": state["kb"], "touch": state["touch"], "car": state["car"], "now": now(), "stations": state["stations"], "call": state["call"]})
        if what == "radio":            # the radio application tells what plays
            x = json.loads(q["j"]); change(radio=dict(x, app="radio") if x else None)
        elif what == "probe":
            return self.reply(200, {"yes": probe([str(u) for u in json.loads(q["j"])][:12])})
        elif what == "dir": return self.reply(200, directory(q["p"], json.loads(q.get("h", "[]")), "fresh" in q))
        elif what == "own": return self.reply(200, own())
        elif what == "calls": return self.reply(200, recent_calls())
        elif what == "call": return self.reply(200, call(q.get("n", ""), q.get("m", "")))
        elif what == "status": return self.reply(200, status())
        elif what == "nav": return self.reply(200, nav())
        elif what == "activity": return self.reply(200, activity())
        elif what == "cameras": return self.reply(200, cams_near(float(q["lat"]), float(q["lon"])))
        elif what == "limit": return self.reply(200, road_limit(float(q["lat"]), float(q["lon"]), float(q.get("h", -1))))
        elif what == "beep": return self.reply(200, beep(int(q.get("n", 1)), "hi" in q))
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
def hub_pause():
    """Pauses media-hub on the phone's bus (MPRIS), whoever started the stream."""
    import dbus
    time.sleep(1)
    try: dbus.Interface(bus().get_object("org.mpris.MediaPlayer2.MediaHub", "/org/mpris/MediaPlayer2", introspect=False), P + ".Player").Pause(timeout=4)
    except Exception as e: print("media-hub pause failed:", e, flush=True)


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
threading.Thread(target=car_connections, daemon=True).start()
threading.Thread(target=songs, daemon=True).start()
threading.Thread(target=calls, daemon=True).start()
threading.Thread(target=cams_fetch, daemon=True).start()
if len(sys.argv) > 2: threading.Thread(target=touches, daemon=True).start()
s.serve_forever()
