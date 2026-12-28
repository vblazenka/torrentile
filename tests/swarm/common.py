"""Bencode and process helpers shared by the rig's scripts. Python standard library only."""
import hashlib, os, signal, threading


def bencode(v):
    if isinstance(v, bool): raise TypeError("bool")
    if isinstance(v, int): return b"i%de" % v
    if isinstance(v, str): v = v.encode()
    if isinstance(v, (bytes, bytearray)): return b"%d:" % len(v) + bytes(v)
    if isinstance(v, (list, tuple)): return b"l" + b"".join(map(bencode, v)) + b"e"
    if isinstance(v, dict):
        items = sorted((k.encode() if isinstance(k, str) else k, x) for k, x in v.items())
        return b"d" + b"".join(bencode(k) + bencode(x) for k, x in items) + b"e"
    raise TypeError(type(v))


def bdecode_prefix(b, i=0):
    c = b[i:i + 1]
    if c == b"i":
        e = b.index(b"e", i)
        return int(b[i + 1:e]), e + 1
    if c == b"l":
        out, i = [], i + 1
        while b[i:i + 1] != b"e":
            v, i = bdecode_prefix(b, i)
            out.append(v)
        return out, i + 1
    if c == b"d":
        out, i = {}, i + 1
        while b[i:i + 1] != b"e":
            k, i = bdecode_prefix(b, i)
            out[k], i = bdecode_prefix(b, i)
        return out, i + 1
    e = b.index(b":", i)
    n = int(b[i:e])
    if e + 1 + n > len(b): raise ValueError("short string")
    return b[e + 1:e + 1 + n], e + 1 + n


def bdecode(b):
    v, end = bdecode_prefix(b)
    if end != len(b): raise ValueError("trailing bytes")
    return v


class Meta:
    """An info dictionary: its files, pieces and hash."""

    def __init__(self, info_bytes):
        self.raw = info_bytes
        self.hash = hashlib.sha1(info_bytes).digest()
        info = bdecode(info_bytes)
        self.name = info[b"name"].decode()
        self.piece_len = info[b"piece length"]
        self.hashes = [info[b"pieces"][i:i + 20] for i in range(0, len(info[b"pieces"]), 20)]
        self.files = []  # (relative path, offset, length)
        at = 0
        if b"files" in info:
            for f in info[b"files"]:
                parts = [p.decode() for p in f[b"path"]]
                if any(p in ("", ".", "..") or "/" in p for p in parts): raise ValueError("unsafe path")
                self.files.append((os.path.join(self.name, *parts), at, f[b"length"]))
                at += f[b"length"]
        else:
            self.files.append((self.name, 0, info[b"length"]))
            at = info[b"length"]
        self.total = at

    def size(self, p):
        return min(self.piece_len, self.total - p * self.piece_len)


def load_torrent(path):
    with open(path, "rb") as f: t = bdecode(f.read())
    return Meta(bencode(t[b"info"])), t


def die_after(seconds, on_exit=None):
    """Ends the process on SIGTERM, on SIGINT, and after `seconds` whatever happens."""
    def stop(*_):
        if on_exit: on_exit()
        os._exit(0)
    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)

    def expire():
        print("lifetime over", flush=True)
        os._exit(3)
    t = threading.Timer(seconds, expire)
    t.daemon = True
    t.start()
