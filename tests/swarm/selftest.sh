#!/bin/bash
# Proves the rig against itself. Usage: selftest.sh WORKDIR   (uses ports 17000-17029 on 127.0.0.1)
set -u
R="$(cd "$(dirname "$0")" && pwd)"; W="$1"; mkdir -p "$W"; cd "$R"
export PYTHONDONTWRITEBYTECODE=1
pids=(); trap 'kill "${pids[@]}" 2>/dev/null; wait 2>/dev/null' EXIT
H=http://127.0.0.1:17000/announce; U=udp://127.0.0.1:17001
python3 make_torrent.py --out "$W" --announce $H --announce $U --peer 127.0.0.1:17010 | tee "$W/make.log"
album=$(awk '/^album hash/{print $3}' "$W/make.log"); single=$(awk '/^single hash/{print $3}' "$W/make.log")
bg() { log="$W/$1.log"; shift; python3 "$@" > "$log" 2>&1 & pids+=($!); }
bg tracker tracker.py --http 17000 --udp 17001 --lifetime 120
sleep 0.5
bg seed-album  peer.py --torrent "$W/album.torrent"  --data "$W/payload" --port 17010 --announce --lifetime 120
bg seed-single peer.py --torrent "$W/single.torrent" --data "$W/payload" --port 17011 --announce --lifetime 120
bg seed-bad    peer.py --torrent "$W/album.torrent"  --data "$W/payload" --port 17012 --corrupt 3 --lifetime 120
bg seed-slow   peer.py --torrent "$W/album.torrent"  --data "$W/payload" --port 17013 --rate 800000 --lifetime 120
bg seed-stall  peer.py --torrent "$W/album.torrent"  --data "$W/payload" --port 17014 --stall --lifetime 120
for i in $(seq 50); do [ "$(cat "$W"/seed-*.log | grep -c '^seeding')" = 5 ] && break; sleep 0.1; done
names=(); jobs=()
t() { name=$1; want=$2; shift 2; ( python3 peer.py --leech --out "$W/out-$name" --lifetime 25 "$@" > "$W/leech-$name.log" 2>&1; rc=$?
      [ $rc = $want ] && echo "ok   $name (exit $rc) $(tail -1 "$W/leech-$name.log")" || { echo "FAIL $name (exit $rc, wanted $want)"; tail -5 "$W/leech-$name.log"; } ) & jobs+=($!); }
t http-tracker 0 --torrent "$W/single.torrent" --port 17020 --announce --tracker $H
t udp-tracker  0 --torrent "$W/album.torrent"  --port 17021 --announce --tracker $U
t magnet       0 --hash "$album"  --port 17022 --connect 127.0.0.1:17010
t magnet-http  0 --hash "$single" --port 17023 --announce --tracker $H
t corrupt      0 --torrent "$W/album.torrent"  --port 17024 --connect 127.0.0.1:17012
t slow         0 --torrent "$W/album.torrent"  --port 17025 --connect 127.0.0.1:17013
t stall        3 --torrent "$W/album.torrent"  --port 17026 --connect 127.0.0.1:17014 --lifetime 5
wait "${jobs[@]}"
diff -r "$W/payload/album" "$W/out-magnet/album" && cmp "$W/payload/single.bin" "$W/out-http-tracker/single.bin" && echo "ok   files identical"
echo "-- tracker saw"; sort "$W/tracker.log" | uniq -c
