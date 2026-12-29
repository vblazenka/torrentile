"""Reads a film from Torrentile's web server like a player, while a slow peer is still sending it.
Usage: player.py --log CLIENT_LOG --name FILE --data REFERENCE [--limit SECONDS] [--patience SECONDS]
CLIENT_LOG is the output of `torrentile --no-window --play`, which names the address."""
import argparse, http.client, re, sys, time
from urllib.parse import urlsplit

a = argparse.ArgumentParser()
a.add_argument("--log", required=True)
a.add_argument("--name", required=True)
a.add_argument("--data", required=True)
a.add_argument("--limit", type=float, default=40)
a.add_argument("--patience", type=float, default=4, help="how long a megabyte may take that is not here yet")
o = a.parse_args()
want = open(o.data, "rb").read()
end = time.time() + o.limit
log = lambda: open(o.log, encoding="utf-8").read()
complete = lambda: f"{o.name} is complete" in log()

while not (m := re.search(rf"^Play {re.escape(o.name)} at (http://\S+)$", log(), re.M)):
    if time.time() > end: sys.exit("the client named no address")
    time.sleep(0.05)
url = urlsplit(m[1])


def get(start, stop, path=url.path, host=url.netloc, method="GET"):
    c = http.client.HTTPConnection(url.hostname, url.port, timeout=max(end - time.time(), 1))
    c.request(method, path, headers={"Host": host, **({"Range": f"bytes={start}-{stop - 1}"} if stop else {})})
    r = c.getresponse()
    return c, r


def read(what, start, stop):
    began = time.time()
    c, r = get(start, stop)
    data = r.read()
    if (r.status, r.headers["Content-Range"]) != (206, f"bytes {start}-{stop - 1}/{len(want)}"): sys.exit(f"{what}: {r.status} {r.headers}")
    if data != want[start:stop]: sys.exit(f"{what}: wrong bytes")
    took = time.time() - began
    print(f"{what}: {len(data)} right bytes after {took:.1f} s, download complete: {complete()}", flush=True)
    if took > o.patience: sys.exit("nobody would wait that long")
    return data


MB = 1_000_000
for what, start in ("the start", 0), ("the last megabyte", len(want) - MB), ("a jump to the middle", len(want) * 6 // 10):
    read(what, start, start + MB)
    if complete(): sys.exit("the download was over already, so this shows nothing")
# Two at once, and one that leaves early, as players do.
early, r = get(0, 0)
r.read(1000); early.close()
for args in (url.path.replace("/", "/x", 1), url.netloc), (url.path, "evil.example"):
    c, r = get(0, 0, *args)
    if r.status not in (403, 404) or r.read(): sys.exit(f"{args} got {r.status}")
c, r = get(0, 0)
if r.status != 200 or r.read() != want: sys.exit("the whole film differs")
print(f"the whole film: {len(want)} right bytes, download complete: {complete()}")
