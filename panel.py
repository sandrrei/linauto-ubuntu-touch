#!/usr/bin/env python3
"""Connects the menu on the car screen to the music that is playing. Runs inside menu.sh.
Serves only this phone (127.0.0.1) and only those who know the key of this session.
  python3 panel.py file-for-the-address"""
import ctypes, http.client, json, os, re, secrets, subprocess, sys, threading, time, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, unquote, urlparse

KEY = secrets.token_urlsafe(16)
cv = threading.Condition()
state = {"v": 1, "kb": 0, "touch": 0, "radio": None, "player": None, "stations": None}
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
    r, p = state["radio"], state["player"]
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
                return self.reply(200, {"v": state["v"], "kb": state["kb"], "touch": state["touch"], "now": now(), "stations": state["stations"]})
        if what == "radio":            # the radio application tells what plays
            x = json.loads(q["j"]); change(radio=dict(x, app="radio") if x else None)
        elif what == "probe":
            return self.reply(200, {"yes": probe([str(u) for u in json.loads(q["j"])][:12])})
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
if len(sys.argv) > 2: threading.Thread(target=touches, daemon=True).start()
s.serve_forever()
