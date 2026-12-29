#!/bin/bash
# Tries the client against an independent BitTorrent swarm in Python, all on 127.0.0.1.
#   tests/swarm/run.sh [BINARY]     builds one when none is given; takes about 20 seconds
# Logs and downloads stay in build/swarm. The first run also makes 66 MB of test files there.
set -u
cd "$(dirname "$0")/../.."
command -v blood >/dev/null || PATH="$HOME/.blood/bin:$PATH"
export PYTHONDONTWRITEBYTECODE=1
rig=tests/swarm; w=build/swarm; o=$w/out
mkdir -p $w; rm -rf $o; mkdir $o
http=http://127.0.0.1:17000/announce; udp=udp://127.0.0.1:17001
bin=${1:-}
if [ -z "$bin" ]; then bin=$w/torrentile; blood build -o $bin | tail -1 || exit 1; fi
[ -f $w/film.torrent ] || python3 $rig/make_torrent.py --out $w --announce $http --announce $udp > $w/make.log || exit 1
album=$(awk '/^album hash/{print $3}' $w/make.log)
magnet="magnet:?xt=urn:btih:$album"; viaudp="&tr=udp%3A%2F%2F127.0.0.1%3A17001"; viahttp="&tr=http%3A%2F%2F127.0.0.1%3A17000%2Fannounce"

pids=(); trap 'kill "${pids[@]}" 2>/dev/null; wait 2>/dev/null' EXIT
start() { local log=$o/$1.log; shift; "$@" > $log 2>&1 & pids+=($!); }
start tracker python3 $rig/tracker.py --http 17000 --udp 17001 --lifetime 90
sleep 0.5
start seed-single python3 $rig/peer.py --torrent $w/single.torrent --data $w/payload --port 17010 --announce --lifetime 90
start seed-album  python3 $rig/peer.py --torrent $w/album.torrent  --data $w/payload --port 17011 --announce --lifetime 90
start seed-bad    python3 $rig/peer.py --torrent $w/album.torrent  --data $w/payload --port 17012 --corrupt 3 --lifetime 90
start seed-stall  python3 $rig/peer.py --torrent $w/album.torrent  --data $w/payload --port 17013 --stall --lifetime 90
start seed-case   python3 $rig/peer.py --torrent $w/case.torrent   --data $w/payload/case.raw --raw --port 17014 --announce --lifetime 90
start seed-accent python3 $rig/peer.py --torrent $w/accent.torrent --data $w/payload/accent.raw --raw --port 17015 --announce --lifetime 90
start seed-film   python3 $rig/peer.py --torrent $w/film.torrent   --data $w/payload --port 17016 --announce --rate 3000000 --lifetime 90
start seed-film-slow  python3 $rig/peer.py --torrent $w/film.torrent --data $w/payload --port 17017 --announce --rate 20000 --lifetime 90
start seed-film-stall python3 $rig/peer.py --torrent $w/film.torrent --data $w/payload --port 17018 --announce --stall --lifetime 90
for _ in $(seq 50); do [ "$(cat $o/seed-*.log | grep -c '^seeding')" = 9 ] && break; sleep 0.1; done

failed=0
verdict() { if [ "$2" = 0 ]; then echo "ok   $1"; else echo "FAIL $1 (see $o)"; failed=1; fi; }
client() { local name=$1 limit=$2; shift 2
  # The outer redirection hides the shell's own remark when the time is up.
  { perl -e 'alarm shift; exec @ARGV' "$limit" $bin --no-window --no-dht --dir $o/$name --state $o/$name.state "$@" > $o/$name.log 2>&1; } 2>/dev/null; }
port_of() { sed -n 's/^Listening on port //p' $o/$1.log; }
same() { for f in "$@"; do diff -r "$w/payload/$(basename "$f")" "$f" >/dev/null 2>&1 || return 1; done; }

private=--allow-private-trackers  # Everything here is on this computer.
client files 50 $private $w/single.torrent $w/album.torrent & files=$!
client magnet 50 $private "$magnet$viaudp" & by_magnet=$!
client http 50 $private "$magnet$viahttp" & by_http=$!
client corrupt 50 $private "$magnet&x.pe=127.0.0.1:17012$viaudp" & corrupt=$!
client stall 50 $private "$magnet&x.pe=127.0.0.1:17013$viaudp" & stall=$!
client case 50 $private $w/case.torrent & case=$!
client accent 5 $private $w/accent.torrent & accent=$!
start film $bin --no-window --play --no-dht $private --dir $o/film --state $o/film.state $w/film.torrent
python3 $rig/player.py --log $o/film.log --name film.mp4 --data $w/payload/film.mp4 > $o/player.log 2>&1 & player=$!
client refused 5 "$magnet&x.pe=127.0.0.1:17011$viahttp$viaudp" & refused=$!
wait $files     && same $o/files/single.bin $o/files/album;  verdict "torrent files, UDP tracker" $?
wait $by_magnet && same $o/magnet/album;                     verdict "magnet link, UDP tracker" $?
# The client quits as soon as it is done, and must still report that before it says goodbye.
wait $by_http   && same $o/http/album && [ "$(sed -n "s/^http ${album:0:8} event=\([a-z]*\) port=$(port_of http) .*/\1/p" $o/tracker.log | tr '\n' ' ')" = "started completed stopped " ]
verdict "magnet link, HTTP tracker" $?
wait $corrupt   && same $o/corrupt/album && grep -q "^corrupting" $o/seed-bad.log
verdict "a peer that sends bad data" $?
wait $stall     && same $o/stall/album && grep -q "^connected" $o/seed-stall.log
verdict "a peer that stops sending" $?
wait $case      && cat "$o/case/case/Read.bin" "$o/case/case/read (2).bin" | cmp -s - $w/payload/case.raw
verdict "names that differ in upper and lower case" $?
wait $accent 2>/dev/null; grep -q "would have the same name" $o/accent.log && ! grep -q "accent is complete" $o/accent.log
verdict "names that only the disk takes for one" $?
wait $player
verdict "a player reads and jumps during a download, whatever bad peers there are" $?
wait $refused 2>/dev/null
grep -q FetchingInfo $o/refused.log && [ ! -e $o/refused/album ] && ! grep -q "port=$(port_of refused) " $o/tracker.log
verdict "private trackers and peers are refused by default" $?

# Now ours has the files and Python downloads.
start ours $bin --no-window --seed --no-dht $private --dir $o/files --state $o/files.state
for _ in $(seq 50); do port=$(port_of ours); [ -n "$port" ] && break; sleep 0.1; done
python3 $rig/peer.py --leech --torrent $w/single.torrent --out $o/leech-file --port 17020 --connect 127.0.0.1:$port --lifetime 40 > $o/leech-file.log 2>&1
verdict "Python downloads a file from us" $?
python3 $rig/peer.py --leech --hash $album --out $o/leech-magnet --port 17021 --connect 127.0.0.1:$port --lifetime 40 > $o/leech-magnet.log 2>&1
verdict "Python downloads from us by magnet link" $?
exit $failed
