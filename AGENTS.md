# Torrentile

A BitTorrent client with a native window, in Blood. Folders, options and known limits: `README.md`.

## Looking up Blood

`blood` is on the PATH of login shells only: `export PATH="$HOME/.blood/bin:$PATH"`.

Names carried over from Rust are usually wrong here. Look each one up before writing it:

- By name: `blood show std.slice.copy_from --sig`. A miss suggests close names.
- By fragment: `grep parse_u16 ~/.blood/toolchains/*/share/skill/std.sig`. `pkg.sig` beside it covers `ui` and `http`.
- Language rules and refusals: `references/language.md` and `references/traps.md` in the same folder.

## Checking

A change is done when `blood check`, `blood lint` and `blood test` pass. Tests compile only the code they
reach, so a type error elsewhere still shows all tests green. The commit hook runs all three on the staged
files; `git config core.hooksPath` should say `.githooks`.

- Changed `engine/`, `swarm/` or `proto/`: also run `tests/swarm/run.sh`.
- Changed `ui/` or `main.blood`: also run `tests/window/run.sh` and look at its screenshots.
- Changed `mac/` or `packaging/`: also run `tests/links/run.sh`. macOS never offers apps from a temporary
  folder for links or files, so opening by default can only be tried with the app somewhere else.

Lint warnings fail. To drop a failure on purpose, write `let _ = try …` with the reason above it.

One file that doesn't parse makes `blood test` refuse everything, whatever path it is given. Parallel
agents each need their own `git worktree`.

## Running

The app joins public swarms and opens the user's own torrent list. Give every trial run its own
`--state DIR --dir DIR`, and `--no-dht` unless the DHT is what you are testing.

`--headless-render out.png --frames 5` draws the window without a screen, but also without the close,
minimise and zoom buttons that macOS puts on our toolbar. `--script FILE` presses buttons in a real window;
`tests/window/tour.txt` is an example.

## Committing

Conventional Commits. The message ends with its body: no `Co-Authored-By` or other attribution lines.
