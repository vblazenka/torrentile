"""An HTTP and UDP tracker on 127.0.0.1. Prints one line per announce:
  http|udp HASH8 event=.. port=.. left=.. up=.. down=.. -> N peers
Usage: tracker.py --http PORT --udp PORT [--interval S] [--lifetime S] [--http-host ADDR]
URLs: http://127.0.0.1:PORT/announce and udp://127.0.0.1:PORT"""
import argparse, http.server, socket, struct, threading, time
from urllib.parse import urlsplit, unquote_to_bytes
from common import bencode, die_after

swarms, lock = {}, threading.Lock()


def announce(kind, h, peer_id, ip, port, up, down, left, event):
    with lock:
        s = swarms.setdefault(h, {})
        if event == "stopped": s.pop(peer_id, None)
        else: s[peer_id] = (ip, port, left, time.time())
        others = [(v[0], v[1]) for k, v in s.items() if k != peer_id]
        seeds = sum(1 for v in s.values() if v[2] == 0)
        print(f"{kind} {h.hex()[:8]} event={event or 'none'} port={port} left={left} up={up} down={down} -> {len(others)} peers", flush=True)
        return others, seeds, len(s) - seeds


def compact(peers):
    return b"".join(socket.inet_aton(ip) + struct.pack(">H", port) for ip, port in peers)


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        # Binary values: split by hand rather than decode as text.
        q = {}
        for pair in urlsplit(self.path).query.split("&"):
            k, _, v = pair.partition("=")
            q[k] = unquote_to_bytes(v)
        try:
            if len(q["info_hash"]) != 20 or len(q["peer_id"]) != 20: raise KeyError("length")
            peers, seeds, leech = announce("http", q["info_hash"], q["peer_id"], self.client_address[0], int(q["port"]),
                                           int(q["uploaded"]), int(q["downloaded"]), int(q["left"]), q.get("event", b"").decode())
            body = bencode({"interval": o.interval, "complete": seeds, "incomplete": leech, "peers": compact(peers)})
        except (KeyError, ValueError) as e:
            print("http bad request", self.path[:200], flush=True)
            body = bencode({"failure reason": f"bad request: {e}"})
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_): pass


def udp():
    ids = {}
    while True:
        d, addr = usock.recvfrom(4096)
        if len(d) < 16: continue
        cid, action, tx = struct.unpack(">QII", d[:16])
        def err(m): usock.sendto(struct.pack(">II", 3, tx) + m, addr)
        if action == 0:
            if cid != 0x41727101980:
                err(b"bad magic")
                continue
            ids[addr] = new = int.from_bytes(random_bytes(8), "big")
            usock.sendto(struct.pack(">IIQ", 0, tx, new), addr)
        elif action == 1:
            if ids.get(addr) != cid or len(d) < 98:
                print("udp bad connection id or length", len(d), flush=True)
                err(b"bad connection id")
                continue
            h, pid, down, left, up, event, _ip, _key, _want, port = struct.unpack(">20s20sQQQIIIiH", d[16:98])
            names = {0: "", 1: "completed", 2: "started", 3: "stopped"}
            peers, seeds, leech = announce("udp", h, pid, addr[0], port, up, down, left, names.get(event, "?"))
            usock.sendto(struct.pack(">IIIII", 1, tx, o.interval, leech, seeds) + compact(peers), addr)
        else: err(b"unknown action")


a = argparse.ArgumentParser()
a.add_argument("--http", type=int, required=True)
a.add_argument("--udp", type=int, required=True)
a.add_argument("--interval", type=int, default=60)
a.add_argument("--lifetime", type=int, default=600)
o = a.parse_args()
from os import urandom as random_bytes
die_after(o.lifetime)
usock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
usock.bind(("127.0.0.1", o.udp))
threading.Thread(target=udp, daemon=True).start()
server = http.server.ThreadingHTTPServer(("127.0.0.1", o.http), Handler)
server.daemon_threads = True
print(f"tracker ready http={o.http} udp={o.udp}", flush=True)
server.serve_forever()
