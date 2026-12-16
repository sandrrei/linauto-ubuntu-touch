#!/usr/bin/env python3
"""During a car test: every 15 s checks whether mobile data works and where names fail. Read only."""
import os, socket, struct, subprocess, sys, time
OP = ("88.214.182.1", "88.214.178.2")
PARENT = os.getppid()


def dns(server, name=b"radios-online.pt"):
    q = struct.pack(">6H", 7, 0x100, 1, 0, 0, 0) + b"".join(bytes([len(p)]) + p for p in name.split(b".")) + b"\0\0\1\0\1"
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(4); t = time.time()
    try:
        s.sendto(q, (server, 53)); r = s.recv(2048)
        c, n = r[3] & 15, struct.unpack(">H", r[6:8])[0]
        return "ok %dms" % ((time.time() - t) * 1000) if not c and n else "code%d" % c
    except OSError as e:
        return type(e).__name__ if isinstance(e, socket.timeout) else "err%s" % e.errno
    finally:
        s.close()


def tcp(ip):
    t = time.time()
    try:
        socket.create_connection((ip, 443), 5).close(); return "ok %dms" % ((time.time() - t) * 1000)
    except OSError as e:
        return "timeout" if isinstance(e, socket.timeout) else "err%s" % e.errno


def sh(c):
    return subprocess.run(c, shell=True, capture_output=True, text=True).stdout.strip()


def b(dev, k):
    try: return int(open("/sys/class/net/%s/statistics/%s" % (dev, k)).read())
    except OSError: return -1


old = None
while os.getppid() == PARENT and not os.path.exists(sys.argv[1]):
    r = sh("ip -4 route show default | head -1 | awk '{print $3}'")
    n = (b("rmnet0", "rx_packets"), b("rmnet0", "tx_packets"))
    print(time.strftime("%H:%M:%S"), "route=%s" % r, "ip=%s" % tcp("1.1.1.1"), "local=%s" % dns("127.0.1.1"),
          "operator=%s/%s" % tuple(dns(x) for x in OP), "public=%s" % dns("1.1.1.1"),
          "rmnet rx%+d tx%+d" % ((n[0] - old[0], n[1] - old[1]) if old else (0, 0)), flush=True)
    d = sh("journalctl -t dnsmasq --since '-16s' --no-pager -o cat; journalctl -t NetworkManager --since '-16s' --no-pager -o cat | grep -E 'policy: set'")
    if d: print("   ", d.replace("\n", "\n    "), flush=True)
    old = n
    time.sleep(12)
