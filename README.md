<p align="center"><img src="docs/logo.png" width="128" height="128" alt=""></p>
<h1 align="center">Torrentile</h1>
<p align="center">
  A BitTorrent client with a native window, written in <a href="https://blood-lang.org">Blood</a><br>
  without other dependencies than Blood's own packages.
</p>

<p align="center">
  <img src="docs/window.png" width="1180" alt="The window: filters and total speeds on the left, a list of six torrents in the middle, and on the right the selected one at 63.3%, with a map of its pieces and its files">
</p>

## Run it

```sh
packaging/make-app.sh          # builds build/Torrentile.app
open build/Torrentile.app
```

Or without the app bundle:

```sh
blood build -o torrentile
./torrentile                                  # the window
./torrentile file.torrent 'magnet:?xt=…'      # the window, with these added
./torrentile --no-window file.torrent         # progress as text, ends when complete
./torrentile --help                           # all options
```

Downloads go to `~/Downloads` unless you choose another folder at the bottom left of the window. The list of
torrents and what is already downloaded are kept in `~/Library/Application Support/Torrentile`. Only one
copy at a time can use that list; `--state FOLDER` gives another copy its own.

Open the app once before you click a magnet link or double-click a torrent file, so that macOS learns what
it opens. If another program opens torrent files instead, choose Torrentile under "Open with" in Finder's Get
Info window.

In the window: ⌘O adds torrent files, ↑ and ↓ select, Space pauses or resumes, Delete removes, and
Escape closes the details. Removing a torrent keeps its files, unless you tick the box that moves them to
the Trash.

Video and audio files have a Play button in the Files tab, which works while the download is still going on:
what the player reads next is downloaded first, also when you jump ahead. It opens VLC or IINA if you have
one of them, and otherwise your browser. Browsers play MP4, WebM, MP3 and a few more, but not MKV or AVI.
Playing a file that isn't ticked ticks it.

## What it does

- Torrent files and magnet links, one or many files, several torrents at once
- HTTP, HTTPS and UDP trackers, the DHT, and peers found through other peers
- Downloads the rarest pieces first and checks each piece before writing it to disk
- Plays video and audio while they download
- Goes on where it stopped, and shares what it has
- Opens `.torrent` files from Finder and magnet links from a browser. It asks before it adds a link, because
  any web page can send one.
- Downloads only the files you tick, which you can change at any time
- Drops peers that send bad data and moves on from peers that stop sending

## What it does not do

- Encrypted connections (MSE), uTP, or BitTorrent v2 torrents
- Opening a port on your router (UPnP, NAT-PMP). Without one, others can't start a connection to you, so
  you share less. Forward the port shown at the bottom left if you can.
- Accept connections over IPv6
- WebTorrent (`wss://`) trackers, or HTTPS trackers that lack TLS 1.3
- Trackers on your own network, or peers there that a link, tracker or stranger names, unless started with
  `--allow-private-trackers`
- Speed limits, or a stop at a share ratio. A finished torrent is shared until you pause it or quit.
- Open a link that you click within about 3 seconds of quitting, while it says goodbye to the trackers
- Show a film in its own window, convert it for a player that can't read it, or add subtitles from a
  separate file

A piece can hold the end of one file and the start of the next. When you leave out one of the two, its
share of such pieces goes to a `.parts` file beside the list of torrents, so that no unwanted file appears
in your folder. A file that you leave out after some of it has arrived stays as it is.

Your IP address is visible to trackers, the DHT and every peer, as with any BitTorrent client.

Players get the file from a small web server inside Torrentile. Only programs on this computer can reach it,
and only with an address that holds a secret, which changes with every start.

## What it is for

Torrentile is for content that you have the right to download and share, such as Linux images, open films and
your own files. It uploads while it downloads, so you share everything that you download. It can't tell what
you are allowed to share: that is your responsibility. It has no search and lists no torrents.

## How it is built

| Folder | Contents |
| --- | --- |
| `proto/` | The formats: bencode, torrent files, magnet links, peer messages, addresses for players |
| `text/` | Sizes, speeds and untrusted names as text, for every other folder |
| `swarm/` | The parts of an engine: choosing pieces, files on disk, trackers, the DHT, saved state |
| `engine/` | The engine, which joins those parts and serves players. One thread, no waiting on anything but the poller |
| `ui/` | The window |
| `mac/` | What needs Objective-C: files and links from Finder and browsers, the Trash, the window buttons |
| `session.blood` | Runs the engine and its helper threads beside the window |
| `main.blood` | Options and start-up |
| `tests/` | Tests from outside: an independent swarm, and a tour of the window |
| `docs/` | The pictures above |

The window and the engine share only the types in `swarm/view.blood`: the window sends commands, the
engine publishes snapshots.

HTTPS goes through [AWS-LC](https://github.com/aws/aws-lc), which Blood's `tls.awslc` package downloads as a
finished library for the first build.

```sh
git config core.hooksPath .githooks   # once per clone: checks every commit
blood check && blood lint && blood test
tests/swarm/run.sh                    # against a separate BitTorrent client and tracker in Python
tests/window/run.sh                   # opens the window, presses its buttons and takes screenshots
tests/links/run.sh                    # opens files and links with the app, as Finder and browsers do
```

The engine's own tests run whole swarms on a simulated network, clock and disk. The three scripts use the
real ones, but stay on this computer.

## License

[MIT](LICENSE)
