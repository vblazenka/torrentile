#!/bin/bash
# Tours two real windows with downloads from tests/swarm, all on 127.0.0.1, in about 20 seconds.
#   tests/window/run.sh [BINARY]
# Look at the screenshots in build/window afterwards: they show what an off-screen render can't, such as
# the window buttons macOS adds. The terminal needs the Screen Recording permission for them.
set -u
cd "$(dirname "$0")/../.."
command -v blood >/dev/null || PATH="$HOME/.blood/bin:$PATH"
export PYTHONDONTWRITEBYTECODE=1
rig=tests/swarm; w=build/window
rm -rf $w; mkdir -p $w/chosen
bin=${1:-}
if [ -z "$bin" ]; then bin=$w/torrentile; blood build -o $bin | tail -1 || exit 1; fi
python3 $rig/make_torrent.py --out $w --announce udp://127.0.0.1:17101 > $w/make.log || exit 1
swiftc -O tests/window/window-id.swift -o $w/window-id || exit 1
clang -Wall -Wextra -Werror -fobjc-arc -framework AppKit tests/window/buttons.m mac/window.m -o $w/buttons || exit 1
failed=0; $w/buttons || failed=1

# The film goes to a disk of its own: what is removed from there lands in that disk's Trash, not in the user's.
hdiutil create -quiet -size 100m -type SPARSE -fs APFS -volname torrentile-test $w/disk || exit 1
disk=$(hdiutil attach -nobrowse -mountpoint $w/dl $w/disk.sparseimage 2>/dev/null | awk 'NR == 1 { print $1 }')
[ -n "$disk" ] || { echo "FAIL no disk for the film"; exit 1; }
pids=(); trap 'kill "${pids[@]}" 2>/dev/null; wait 2>/dev/null; diskutil quiet eject $disk' EXIT
python3 $rig/tracker.py --http 17100 --udp 17101 --lifetime 60 > $w/tracker.log 2>&1 & pids+=($!)
sleep 0.5
python3 $rig/peer.py --torrent $w/film.torrent --data $w/payload --port 17110 --announce --rate 2000000 --lifetime 60 > $w/seed.log 2>&1 & pids+=($!)
for _ in $(seq 50); do grep -q '^seeding' $w/seed.log && break; sleep 0.1; done

# In a second window, a torrent is paused until its files are chosen; its seeder comes in the meantime.
$bin --no-dht --allow-private-trackers --dir $w/dl2 --state $w/state2 --script tests/window/files.txt $w/album.torrent > $w/files.log 2>&1 & chooser=$!; pids+=($chooser)
(
  until id2=$($w/window-id $chooser); [ "$id2" != 0 ]; do sleep 0.1; done
  sleep 3; exec python3 $rig/peer.py --torrent $w/album.torrent --data $w/payload --port 17111 --announce --lifetime 40 > $w/seed-album.log 2>&1
) & pids+=($!)
(
  until id2=$($w/window-id $chooser); [ "$id2" != 0 ]; do sleep 0.1; done
  sleep 9; screencapture -x -o -l$id2 $w/chosen.png; (cd $w/dl2 && find . -type f) > $w/chosen.txt; cp -R $w/dl2/album $w/chosen/
) & watcher=$!
$bin --no-dht --allow-private-trackers --dir $w/dl --state $w/state --script tests/window/tour.txt $w/film.torrent > $w/app.log 2>&1 & app=$!; pids+=($app)
began=$(date +%s)
until id=$($w/window-id $app); [ "$id" != 0 ]; do sleep 0.1; [ $(($(date +%s) - began)) -gt 10 ] && { echo "FAIL no window opened"; exit 1; }; done
had=no; after=1; shots=()
for shot in overview peers files paused resumed question removed; do
  # Halfway between two steps of the tour. Each has its own clock, so that no delay adds to the next.
  after=$((after + 2))
  (sleep $after; [ $shot = question ] && [ -s $w/dl/film.mp4 ] && touch $w/had; exec screencapture -x -o -l$id $w/$shot.png) & shots+=($!)
done
for shot in "${shots[@]}"; do wait $shot || { echo "FAIL a screenshot is missing"; failed=1; }; done
[ -e $w/had ] && had=yes
wait $app; code=$?
[ $code = 0 ] && echo "ok   the window closed by itself" || { echo "FAIL exit code $code"; failed=1; }
[ "$(grep -c '^connected' $w/seed.log)" -ge 2 ] \
  && echo "ok   resuming connects to the peer again" || { echo "FAIL no new connection after resuming"; failed=1; }
[ $had = yes ] && [ ! -e $w/dl/film.mp4 ] && [ "$(ls $w/dl/.Trashes/$UID)" = film.mp4 ] && [ -z "$(ls $w/state/*.resume 2>/dev/null)" ] \
  && echo "ok   the film is in the Trash and the saved state is gone" || { echo "FAIL files: before $had, after $(ls -A $w/dl $w/dl/.Trashes/$UID $w/state | tr '\n' ' ')"; failed=1; }
wait $chooser $watcher
second="album/disc 1/01 första låten.flac"
[ "$(cat $w/chosen.txt)" = "./$second" ] && cmp -s "$w/chosen/$second" "$w/payload/$second" \
  && echo "ok   only the chosen file is downloaded" || { echo "FAIL chose $second, got: $(tr '\n' ' ' < $w/chosen.txt)"; failed=1; }
diff -r $w/payload/album $w/dl2/album >/dev/null && [ -z "$(ls $w/state2/*.parts 2>/dev/null)" ] \
  && echo "ok   the other files come when they are chosen after all" || { echo "FAIL the album is not complete"; failed=1; }
echo "screenshots: $w/*.png"
exit $failed
