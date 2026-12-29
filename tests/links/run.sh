#!/bin/bash
# Opens files and links with the app the way Finder and browsers do, in about 40 seconds.
#   tests/links/run.sh [APP]     builds build/Torrentile.app when none is given
# Works on a copy with its own identifier that claims no links or files, so that it never becomes the
# program this Mac opens them with. Look at build/links/*.png afterwards; for those the terminal needs the
# Screen Recording permission.
set -u
cd "$(dirname "$0")/../.."
w=$PWD/build/links; rm -rf "$w"; mkdir -p "$w"
app=${1:-}
if [ -z "$app" ]; then packaging/make-app.sh || exit 1; app=build/Torrentile.app; fi
[ -d "$app" ] || { echo "no app at $app"; exit 1; }
failed=0
verdict() { if [ "$2" = 0 ]; then echo "ok   $1"; else echo "FAIL $1 (see $w)"; failed=1; fi; }

plist=$app/Contents/Info.plist
[ "$(plutil -extract CFBundleURLTypes.0.CFBundleURLSchemes.0 raw "$plist")" = magnet ] \
  && [ "$(plutil -extract CFBundleDocumentTypes.0.LSItemContentTypes.0 raw "$plist")" = "$(plutil -extract UTImportedTypeDeclarations.0.UTTypeIdentifier raw "$plist")" ]
verdict "the app declares magnet links and torrent files" $?

copy=$w/torrentile-test.app; cp -R "$app" "$copy"
plutil -replace CFBundleIdentifier -string org.torrentile.test "$copy/Contents/Info.plist"
for key in CFBundleURLTypes CFBundleDocumentTypes UTImportedTypeDeclarations; do plutil -remove $key "$copy/Contents/Info.plist"; done
# Without a copy that runs, `open` starts a new one, without options. It must not find the user's own list.
plutil -replace CFBundleExecutable -string launch "$copy/Contents/Info.plist"
cat > "$copy/Contents/MacOS/launch" <<LAUNCH
#!/bin/bash
exec "$copy/Contents/MacOS/torrentile" --state "$w/stray" --dir "$w/dl" --no-dht "\$@"
LAUNCH
chmod +x "$copy/Contents/MacOS/launch"
codesign --force --sign - "$copy" 2>/dev/null
swiftc -O tests/window/window-id.swift -o "$w/window-id" || exit 1

pid_of() { pgrep -f "$copy/Contents/MacOS/torrentile .*--state $w/$1 "; }
register=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
trap 'pkill -f "$copy/Contents/MacOS/"; $register -u "$copy"' EXIT

# Torrents nobody has. One has a name that needs quoting everywhere.
torrent() { printf 'd4:infod6:lengthi5e4:name%d:%s12:piece lengthi16384e6:pieces20:aaaaaaaaaaaaaaaaaaaaee' ${#1} "$1" > "$w/$2"; }
torrent first "first.torrent"; torrent second "it's a \"second\" é.torrent"
for i in $(seq 100 169); do torrent "many$i" "many$i.torrent"; done
link() { echo "magnet:?xt=urn:btih:$(printf "$1%.0s" $(seq 40))&dn=$2"; }
# Starts the copy with a file or link, as Finder does when the app is closed. The rest goes to its options.
start() { local state=$1 what=$2; shift 2; open -n -a "$copy" --stdout "$w/$state.log" --stderr "$w/$state.log" "$what" --args --state "$w/$state" --dir "$w/dl" --no-dht "$@"; }
saved() { LC_ALL=C grep -l "$2" "$w/$1"/*.resume 2>/dev/null | wc -l | tr -d ' '; }
await() { for _ in $(seq 50); do [ "$(saved "$1" "$2")" = "$3" ] && return 0; sleep 0.1; done; return 1; }
shoot() { local id; id=$("$w/window-id" "$(pid_of "$1")"); [ "${id:-0}" != 0 ] && screencapture -x -o -l"$id" "$w/$2.png"; }

# Waits until so many seconds after the start.
at() { local left=$(($1 - $(date +%s) + began)); [ $left -le 0 ] || sleep $left; }

# Closed: a file starts the app. Its script says yes at 9 seconds and no at 14. The yes after that has nothing to add.
printf '9 add-offered\n14 dismiss\n17 add-offered\n27 quit\n' > "$w/one.txt"
start one "$w/first.torrent" --script "$w/one.txt"; began=$(date +%s)
await one 4:name5:first 1; verdict "a file opens the app and is added" $?

# Running: many files at once, then two links. The links wait for an answer.
open -a "$copy" "$w/it's a \"second\" é.torrent" "$w"/many*.torrent
await one 4:name6:second 1 && await one 4:name7:many 70; verdict "the running app takes 71 more files at once" $?
open -a "$copy" "$(link a Asked%20one)" "$(link b Asked%20two)"
sleep 1.5; shoot one question
[ "$(saved one Asked)" = 0 ] && pid_of one > /dev/null; verdict "links are not added without a yes" $?
[ "$(pgrep -f "$copy/Contents/MacOS/torrentile" | wc -l | tr -d ' ')" = 1 ]; verdict "it is still one app" $?
at 10; await one Asked 2; verdict "links are added after a yes" $?
open -a "$copy" "$(link c Refused)"; at 19
[ "$(saved one Refused)" = 0 ] && pid_of one > /dev/null; verdict "links are dropped after a no" $?

# A second copy must not touch the same list. It waits 5 seconds for the first to go.
"$copy/Contents/MacOS/torrentile" --no-window --no-dht --state "$w/one" --dir "$w/dl" > "$w/second-copy.log" 2>&1 & second=$!
for _ in $(seq 80); do kill -0 $second 2>/dev/null || break; sleep 0.1; done
kill $second 2>/dev/null; wait $second
[ $? = 1 ] && grep -q "already running" "$w/second-copy.log"; verdict "a second copy leaves the list alone" $?
for _ in $(seq 60); do pid_of one > /dev/null || break; sleep 0.1; done

# Closed: a link starts the app.
printf '4 add-offered\n6 quit\n' > "$w/two.txt"
start two "$(link d Cold)" --script "$w/two.txt"
sleep 3; shoot two question-at-start; [ "$(saved two Cold)" = 0 ] && await two Cold 1
verdict "a link opens the app and asks" $?
for _ in $(seq 60); do pid_of two > /dev/null || break; sleep 0.1; done
[ ! -e "$w/stray" ] && [ -z "$(ls "$w/dl" 2>/dev/null)" ] && ! pid_of two > /dev/null; verdict "the app closed by itself" $?
exit $failed
