"""A small BitTorrent peer on 127.0.0.1, written apart from the client under test.

Seed:   peer.py --torrent T --data DIR --port P [--announce] [--rate BYTES] [--corrupt N] [--stall]
Leech:  peer.py --leech (--torrent T | --hash HEX) --out DIR --port P (--connect HOST:PORT | --announce [--tracker URL])
Without --torrent a leecher first fetches the description over ut_metadata.
A seeder checks its data before serving. A leecher verifies each piece, writes the files, and exits 0 when all are right."""
import argparse, collections, hashlib, os, random, socket, struct, sys, threading, time
from urllib.request import urlopen
from urllib.parse import quote_from_bytes, urlsplit
from common import Meta, bdecode, bdecode_prefix, bencode, die_after, load_torrent

BLOCK = 16384
say = lambda *x: print(*x, flush=True)


class Closed(Exception): pass


def recv_exact(s, n):
    out = bytearray()
    while len(out) < n:
        chunk = s.recv(min(n - len(out), 1 << 16))
        if not chunk: raise Closed
        out += chunk
    return bytes(out)


def shake(s, h, first):
    ours = b"\x13BitTorrent protocol" + b"\0\0\0\0\0\x10\0\0" + h + peer_id
    if first: s.sendall(ours)
    theirs = recv_exact(s, 68)
    if theirs[:20] != ours[:20] or theirs[28:48] != h: raise Closed
    if not first: s.sendall(ours)
    return bool(theirs[25] & 0x10), theirs[48:68]


def send(s, mid, payload=b""): s.sendall(struct.pack(">IB", 1 + len(payload), mid) + payload)


def messages(s):
    while True:
        n = struct.unpack(">I", recv_exact(s, 4))[0]
        if n > 1 << 21: raise Closed
        if n: body = recv_exact(s, n); yield body[0], body[1:]


def ext_handshake(s, meta):
    d = {"m": {"ut_metadata": 3}, "v": "rig"}
    if meta: d["metadata_size"] = len(meta.raw)
    send(s, 20, b"\0" + bencode(d))


def serve_metadata(s, meta, their_id, body):
    req, _ = bdecode_prefix(body)
    if req.get(b"msg_type") != 0: return
    p = req[b"piece"]
    part = meta.raw[p * BLOCK:(p + 1) * BLOCK] if meta else b""
    if part: send(s, 20, bytes([their_id]) + bencode({"msg_type": 1, "piece": p, "total_size": len(meta.raw)}) + part)
    else: send(s, 20, bytes([their_id]) + bencode({"msg_type": 2, "piece": p}))


class Throttle:
    """Shared by all connections."""
    def __init__(self, rate): self.rate, self.next, self.lock = rate, 0.0, threading.Lock()
    def wait(self, n):
        if not self.rate: return
        with self.lock:
            now = time.time()
            self.next = max(self.next, now) + n / self.rate
            delay = self.next - now
        time.sleep(delay)


class Disk:
    def __init__(self, root, meta): self.root, self.meta = root, meta
    def spans(self, at, n):
        for path, off, size in self.meta.files:
            lo, hi = max(at, off), min(at + n, off + size)
            if lo < hi: yield os.path.join(self.root, path), lo - off, hi - lo
    def read(self, at, n):
        out = b""
        for path, off, size in self.spans(at, n):
            with open(path, "rb") as f:
                f.seek(off)
                out += f.read(size)
        return out
    def write(self, at, data):
        done = 0
        for path, off, size in self.spans(at, len(data)):
            with open(path, "r+b") as f:
                f.seek(off)
                f.write(data[done:done + size])
            done += size
    def create(self):
        for path, _, size in self.meta.files:
            full = os.path.join(self.root, path)
            os.makedirs(os.path.dirname(full), exist_ok=True)
            with open(full, "wb") as f: f.truncate(size)
    def good(self, p):
        return hashlib.sha1(self.read(p * self.meta.piece_len, self.meta.size(p))).digest() == self.meta.hashes[p]


stats = {"up": 0, "corrupted": 0}
stat_lock = threading.Lock()


def seed_connection(s, addr, meta, disk):
    s.settimeout(150)
    try:
        ext, pid = shake(s, meta.hash, False)
        say("connected", addr[0], addr[1], "id", pid[:8].decode("latin1"))
        if ext: ext_handshake(s, meta)
        n = len(meta.hashes)
        bits = bytearray((n + 7) // 8)
        for i in range(n): bits[i // 8] |= 0x80 >> (i % 8)
        send(s, 5, bytes(bits))
        their_meta, unchoked, work, ready = 0, False, collections.deque(), threading.Condition()

        def hand(item):
            with ready:
                work.append(item)
                ready.notify()

        def uploader():
            try:
                while True:
                    with ready:
                        ready.wait_for(lambda: work)
                        item = work.popleft()
                    if item is None: return
                    p, begin, size = item
                    data = disk.read(p * meta.piece_len + begin, size)
                    with stat_lock:
                        if stats["corrupted"] < o.corrupt:
                            stats["corrupted"] += 1
                            data = bytes([data[0] ^ 0xFF]) + data[1:]
                            say("corrupting piece", p, "begin", begin)
                        stats["up"] += size
                    throttle.wait(size)
                    send(s, 7, struct.pack(">II", p, begin) + data)
            except OSError: pass
        t = threading.Thread(target=uploader, daemon=True)
        t.start()
        try:
            for mid, body in messages(s):
                if mid == 2 and not unchoked:
                    unchoked = True
                    send(s, 1)
                elif mid == 6:
                    p, begin, size = struct.unpack(">III", body)
                    if size > 1 << 17 or p >= n or begin + size > meta.size(p):
                        say("BAD REQUEST", p, begin, size)
                        break
                    if not o.stall: hand((p, begin, size))
                elif mid == 8:
                    # Too late if it is on its way. Asking for the same again later has to work.
                    with ready:
                        if (item := struct.unpack(">III", body)) in work: work.remove(item)
                elif mid == 20 and body[0] == 0: their_meta = bdecode(body[1:]).get(b"m", {}).get(b"ut_metadata", 0)
                elif mid == 20 and body[0] == 3 and their_meta: serve_metadata(s, meta, their_meta, body[1:])
        finally: hand(None)
    except (Closed, OSError, ValueError) as e: say("closed", addr[1], type(e).__name__, "uploaded", stats["up"])
    finally: s.close()


def fetch_metadata(s, h, it):
    """Waits for the other side's extension handshake, then asks for each part."""
    early, parts, their, size = [], {}, 0, 0
    for mid, body in it:
        if mid != 20:
            early.append((mid, body))
            continue
        if body[0] == 0:
            d = bdecode(body[1:])
            their, size = d.get(b"m", {}).get(b"ut_metadata", 0), d.get(b"metadata_size", 0)
            if not their or not size: raise SystemExit("the peer has no metadata to give")
            for p in range((size + BLOCK - 1) // BLOCK): send(s, 20, bytes([their]) + bencode({"msg_type": 0, "piece": p}))
        elif body[0] == 3:
            d, end = bdecode_prefix(body[1:])
            if d[b"msg_type"] != 1: raise SystemExit("metadata refused")
            parts[d[b"piece"]] = body[1 + end:]
            if sum(map(len, parts.values())) == size:
                raw = b"".join(parts[i] for i in sorted(parts))
                if hashlib.sha1(raw).digest() != h: raise SystemExit("metadata hash mismatch")
                say("metadata ok", size, "bytes")
                return Meta(raw), early


def leech(addr, h, meta):
    s = socket.create_connection(addr, 10)
    s.settimeout(60)
    shake(s, h, True)
    ext_handshake(s, meta)
    it = messages(s)
    early = []
    if not meta: meta, early = fetch_metadata(s, h, it)
    disk = Disk(o.out, meta)
    disk.create()
    n = len(meta.hashes)
    has, need, bad, open_req = set(), set(range(n)), 0, 0
    wanted, bufs, choked = [], {}, True
    send(s, 2)

    def more():
        nonlocal open_req
        while not choked and open_req < 64:
            if not wanted:
                ready = [p for p in need if p in has and p not in bufs]
                if not ready: return
                p = random.choice(ready)
                bufs[p] = {}
                wanted.extend((p, b, min(BLOCK, meta.size(p) - b)) for b in range(0, meta.size(p), BLOCK))
            send(s, 6, struct.pack(">III", *wanted.pop(0)))
            open_req += 1

    def chain():
        yield from early
        yield from it
    started = time.time()
    for mid, body in chain():
        if mid == 0:
            choked, open_req = True, 0
            bufs.clear()
            wanted.clear()
        elif mid == 1: choked = False
        elif mid == 4: has.add(struct.unpack(">I", body)[0])
        elif mid == 5: has |= {i for i in range(n) if body[i // 8] & (0x80 >> (i % 8))}
        elif mid == 7:
            p, begin = struct.unpack(">II", body[:8])
            open_req -= 1
            if p in bufs:
                bufs[p][begin] = body[8:]
                if sum(map(len, bufs[p].values())) == meta.size(p):
                    data = b"".join(bufs[p][k] for k in sorted(bufs[p]))
                    del bufs[p]
                    if hashlib.sha1(data).digest() == meta.hashes[p]:
                        disk.write(p * meta.piece_len, data)
                        need.discard(p)
                        send(s, 4, struct.pack(">I", p))
                    else:
                        bad += 1
                        say("bad piece", p)
                        if bad > 50: raise SystemExit("too many bad pieces")
        if not need: break
        more()
    if need: raise SystemExit("ended early")
    s.close()
    if not all(disk.good(p) for p in range(n)): raise SystemExit("the files on disk are wrong")
    say(f"DONE {meta.total} bytes, {n} pieces, {bad} bad, {time.time() - started:.1f}s")
    return meta


def announce(url, h, event, left, up=0, down=0):
    """Announces over HTTP or UDP and returns the peers."""
    if url.startswith("http"):
        q = f"info_hash={quote_from_bytes(h, safe='')}&peer_id={quote_from_bytes(peer_id, safe='')}&port={o.port}"
        with urlopen(f"{url}?{q}&uploaded={up}&downloaded={down}&left={left}&compact=1&event={event}", timeout=10) as r:
            d = bdecode(r.read())
        if b"failure reason" in d: raise SystemExit("tracker: " + d[b"failure reason"].decode())
        raw = d[b"peers"]
    else:
        u = urlsplit(url)
        c = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        c.settimeout(5)
        c.connect((u.hostname, u.port))
        c.send(struct.pack(">QII", 0x41727101980, 0, 7))
        act, tx, cid = struct.unpack(">IIQ", c.recv(64)[:16])
        assert (act, tx) == (0, 7)
        ev = {"": 0, "completed": 1, "started": 2, "stopped": 3}[event]
        c.send(struct.pack(">QII20s20sQQQIIIiH", cid, 1, 8, h, peer_id, down, left, up, ev, 0, 1, -1, o.port))
        r = c.recv(4096)
        assert struct.unpack(">II", r[:8]) == (1, 8), r
        raw = r[20:]
        c.close()
    return [(socket.inet_ntoa(raw[i:i + 4]), struct.unpack(">H", raw[i + 4:i + 6])[0]) for i in range(0, len(raw), 6)]


a = argparse.ArgumentParser()
a.add_argument("--torrent")
a.add_argument("--hash")
a.add_argument("--data")
a.add_argument("--out")
a.add_argument("--port", type=int, required=True)
a.add_argument("--connect")
a.add_argument("--announce", action="store_true")
a.add_argument("--tracker", action="append", default=[], help="announce here instead of the torrent's trackers")
a.add_argument("--rate", type=int, default=0, help="upload limit in bytes per second")
a.add_argument("--corrupt", type=int, default=0)
a.add_argument("--raw", action="store_true", help="--data is one file with the whole torrent, whose own files no disk can hold")
a.add_argument("--stall", action="store_true")
a.add_argument("--leech", action="store_true")
a.add_argument("--lifetime", type=int, default=600)
o = a.parse_args()
peer_id = b"-RG0100-" + os.urandom(6).hex().encode()
throttle = Throttle(o.rate)
meta, t = load_torrent(o.torrent) if o.torrent else (None, {})
h = meta.hash if meta else bytes.fromhex(o.hash)
urls = o.tracker or [u.decode() for tier in t.get(b"announce-list", []) for u in tier]


def goodbye():
    if o.announce and not o.leech:
        for u in urls:
            try: announce(u, h, "stopped", 0, stats["up"])
            except Exception: pass


die_after(o.lifetime, goodbye)
if o.leech:
    os.makedirs(o.out, exist_ok=True)
    if o.connect:
        host, _, port = o.connect.rpartition(":")
        peers = [(host, int(port))]
    else:
        peers = []
        for u in urls:
            found = announce(u, h, "started", meta.total if meta else 1)
            say("tracker", u, "gave", found)
            peers += [p for p in found if p not in peers]
    for i, p in enumerate(peers):
        try: got = leech(p, h, meta)
        except (OSError, Closed) as e:
            say("peer", p, "failed", type(e).__name__)
            continue
        if o.announce:
            for u in urls: announce(u, h, "completed", 0, 0, got.total)
            for u in urls: announce(u, h, "stopped", 0, 0, got.total)
        os._exit(0)
    sys.exit("no peer had it")

if o.raw: meta.files = [(os.path.basename(o.data), 0, meta.total)]
disk = Disk(os.path.dirname(o.data) if o.raw else o.data, meta)
if not all(disk.good(p) for p in range(len(meta.hashes))): sys.exit("the data does not match the torrent")
srv = socket.socket()
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", o.port))
srv.listen(50)
if o.announce:
    for u in urls: announce(u, h, "started", 0)
say(f"seeding {meta.name} {h.hex()} on 127.0.0.1:{o.port}")
while True:
    c, addr = srv.accept()
    threading.Thread(target=seed_connection, args=(c, addr, meta, disk), daemon=True).start()
