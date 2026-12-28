"""Writes two deterministic payloads and their .torrent files:
  OUT/payload/single.bin             about 40 MB, one file
  OUT/payload/album/..               nested folders, an empty file, sizes that straddle pieces
  OUT/single.torrent, OUT/album.torrent
Usage: make_torrent.py --out DIR [--announce URL ...] [--peer HOST:PORT ...]
--peer adds x.pe to the printed magnet links; it does not change the .torrent files."""
import argparse, hashlib, os, random
from urllib.parse import quote
from common import bencode

ALBUM = [("readme.txt", 11), ("disc 1/01 första låten.flac", 700_001), ("disc 1/02 日本.flac", 65_536),
         ("disc 1/art/cover.png", 65_535), ("disc 2/empty.log", 0), ("disc 2/03.flac", 1_300_007),
         ("disc 2/tiny", 1), ("zz last.bin", 250_123)]


def write(path, seed, size):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    rnd = random.Random(seed)
    with open(path, "wb") as f:
        while size:
            n = min(size, 1 << 20)
            f.write(rnd.randbytes(n))
            size -= n


def pieces(paths, piece_len):
    out, buf = b"", b""
    for p in paths:
        with open(p, "rb") as f:
            while chunk := f.read(1 << 20):
                buf += chunk
                while len(buf) >= piece_len:
                    out += hashlib.sha1(buf[:piece_len]).digest()
                    buf = buf[piece_len:]
    return out + (hashlib.sha1(buf).digest() if buf else b"")


def finish(out, label, info, announce, peers):
    t = {"info": info, "created by": "rig"}
    if announce:
        t["announce"] = announce[0]
        t["announce-list"] = [[u] for u in announce]
    with open(os.path.join(out, label + ".torrent"), "wb") as f: f.write(bencode(t))
    h = hashlib.sha1(bencode(info)).hexdigest()
    link = f"magnet:?xt=urn:btih:{h}&dn={quote(info['name'])}"
    link += "".join("&tr=" + quote(u, safe="") for u in announce) + "".join("&x.pe=" + p for p in peers)
    print(f"{label} hash {h}\n{label} magnet {link}", flush=True)


a = argparse.ArgumentParser()
a.add_argument("--out", required=True)
a.add_argument("--announce", action="append", default=[])
a.add_argument("--peer", action="append", default=[])
a.add_argument("--single-size", type=int, default=40_000_123)
o = a.parse_args()
data = os.path.join(o.out, "payload")
single = os.path.join(data, "single.bin")
write(single, 1, o.single_size)
PIECE = 256 * 1024
finish(o.out, "single", {"name": "single.bin", "piece length": PIECE, "length": o.single_size,
                         "pieces": pieces([single], PIECE)}, o.announce, o.peer)
paths = []
for i, (rel, size) in enumerate(ALBUM):
    paths.append(os.path.join(data, "album", rel))
    write(paths[-1], 100 + i, size)
SMALL = 64 * 1024
finish(o.out, "album", {"name": "album", "piece length": SMALL, "pieces": pieces(paths, SMALL),
                        "files": [{"length": s, "path": rel.split("/")} for rel, s in ALBUM]}, o.announce, o.peer)
# Names that a Mac's disk takes for one file: upper and lower case, and two spellings of "é".
for label, names in {"case": ["Read.bin", "read.bin"], "accent": ["\u00e9.bin", "e\u0301.bin"]}.items():
    raw = os.path.join(data, label + ".raw")
    write(raw, 200, 80_000)
    finish(o.out, label, {"name": label, "piece length": 16384, "pieces": pieces([raw], 16384),
                          "files": [{"length": 40_000, "path": [n]} for n in names]}, o.announce, o.peer)
# For a player that reads while the download goes on.
film = os.path.join(data, "film.mp4")
write(film, 300, 24_000_000)
finish(o.out, "film", {"name": "film.mp4", "piece length": PIECE, "length": 24_000_000, "pieces": pieces([film], PIECE)}, o.announce, o.peer)
