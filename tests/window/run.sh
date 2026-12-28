#!/bin/bash
# Tours the real window with a slow download from tests/swarm, all on 127.0.0.1, in about 20 seconds.
#   tests/window/run.sh [BINARY]
# Look at the screenshots in build/window afterwards: they show what an off-screen render can't, such as
# the window buttons macOS adds. The terminal needs the Screen Recording permission for them.
set -u
cd "$(dirname "$0")/../.."
command -v blood >/dev/null || PATH="$HOME/.blood/bin:$PATH"
export PYTHONDONTWRITEBYTECODE=1
rig=tests/swarm; w=build/window
rm -rf $w; mkdir -p $w
bin=${1:-}
if [ -z "$bin" ]; then bin=$w/bloodrent; blood build -o $bin | tail -1 || exit 1; fi
python3 $rig/make_torrent.py --out $w --announce udp://127.0.0.1:17101 > $w/make.log || exit 1
swiftc -O tests/window/window-id.swift -o $w/window-id || exit 1

pids=(); trap 'kill "${pids[@]}" 2>/dev/null; wait 2>/dev/null' EXIT
python3 $rig/tracker.py --http 17100 --udp 17101 --lifetime 60 > $w/tracker.log 2>&1 & pids+=($!)
sleep 0.5
python3 $rig/peer.py --torrent $w/single.torrent --data $w/payload --port 17110 --announce --rate 2000000 --lifetime 60 > $w/seed.log 2>&1 & pids+=($!)
for _ in $(seq 50); do grep -q '^seeding' $w/seed.log && break; sleep 0.1; done

$bin --no-dht --allow-private-trackers --dir $w/dl --state $w/state --script tests/window/tour.txt $w/single.torrent > $w/app.log 2>&1 & app=$!; pids+=($app)
began=$(date +%s)
until id=$($w/window-id $app); [ "$id" != 0 ]; do sleep 0.1; [ $(($(date +%s) - began)) -gt 10 ] && { echo "FAIL no window opened"; exit 1; }; done
failed=0; had=no
for shot in overview peers paused resumed question removed; do
  # Halfway between two steps of the tour.
  sleep 2; [ $shot = overview ] && sleep 1
  screencapture -x -o -l$id $w/$shot.png || failed=1
  [ $shot = question ] && [ -s $w/dl/single.bin ] && had=yes
done
wait $app; code=$?
[ $code = 0 ] && echo "ok   the window closed by itself" || { echo "FAIL exit code $code"; failed=1; }
[ "$(grep -c '^connected' $w/seed.log)" -ge 2 ] \
  && echo "ok   resuming connects to the peer again" || { echo "FAIL no new connection after resuming"; failed=1; }
[ $had = yes ] && [ ! -e $w/dl/single.bin ] && [ -z "$(ls $w/state/*.resume 2>/dev/null)" ] \
  && echo "ok   the files and the saved state are deleted" || { echo "FAIL files: before $had, after $(ls -A $w/dl $w/state | tr '\n' ' ')"; failed=1; }
echo "screenshots: $w/*.png"
exit $failed
