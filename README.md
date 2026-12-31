# Portgas

A free, native macOS menu bar app for seeing and managing local ports.

**Only the ports I care about, named my way.**

A flame fruit and a number sit in your menu bar: how many of your servers are listening right now. Click it to see them, open them, name them, hide the noise and stop what you're done with.

## Features

- **Your servers, nothing else.** Every listening TCP port you own, with a name, the port and the git branch.
- **Zero setup.** Apps (Spotify, Raycast, Discord…) and macOS services (AirPlay, rapportd) are hidden from the start. Dev servers, Docker and Homebrew services like Postgres and Redis are shown.
- **Open** `http://localhost:<port>` by clicking its row, or **Copy URL** from the ••• or right-click menu.
- **Rename** anything in place (••• or right-click › Rename; Return saves, Escape or closing the panel cancels). Names are tied to the project (its git repo, else its folder), so they follow a server to a new port, and every server in one repo shares them. Clear the name to get the default back.
- **Color** a server's icon (••• or right-click › Icon Color). Each new server is given a color no other server on screen has, while any are left, and keeps it. Pick one of nine colors, or Automatic to go back to the one it was given. Apps keep their own icon.
- **Hide** a single port, or **Always hide** an app or project, even after it changes ports.
- **N hidden**: nothing disappears silently. Expand it to see what's hidden and why, and show anything again.
- **Stop** politely (SIGTERM). If it's still running after about 3 seconds, **Force Quit** appears. **Stop All**, next to the running count, stops every visible server after a second click.
- **Settings tab:** Launch at Login, the version, and Quit.
- **Keyboard:** ↑ ↓ to move, ↩ to open, ⌘C to copy the URL, ⌘⌫ to stop, ⌘1 / ⌘, to switch tabs, ⌘Q to quit, Esc to close.

The panel has continuous rounded corners and uses Liquid Glass on macOS 26 and later; on macOS 14 and 15, the standard popover material.

## Download

Requires macOS 14 or later, on Apple Silicon or Intel.

1. Download `Portgas-<version>.dmg` from [Releases](https://github.com/joshrsamuel/portgas/releases/latest) and drag Portgas into Applications.
2. Open it. Portgas isn't notarized yet, so the first time macOS says it can't check the app for malware. Click **Done**, go to **System Settings › Privacy & Security**, click **Open Anyway** next to Portgas and confirm. After that it opens normally.

To check the download: `shasum -a 256 -c Portgas-<version>.dmg.sha256` in the folder you downloaded both files to.

There's no auto-updater yet. To update, download the new release and replace the app.

## Build from source

Requires Apple's command-line tools (`xcode-select --install`) or Xcode.

```sh
make
```

This builds and signs `build/Portgas.app`. Drag it into Applications, or run `make install` to copy it there. It has an ad-hoc signature. Apps you build yourself open normally, because macOS only checks files that were downloaded.

`make test` runs the tests. `make dmg` builds `build/Portgas.dmg`: the app, an Applications link and the flame background. It installs `dmgbuild` into `build/` the first time. `make release` also writes `build/Portgas-<version>.dmg` and its `.sha256`, the two files to attach to a GitHub release. The layout lives in `dmg/settings.py`, the artwork in `dmg/background-source.png`.

## How it decides

**Default name:** the git repo folder, else the app's name, else the working folder, else the process name.

**What's shown by default:**

| Shown | Hidden |
| --- | --- |
| Command-line servers (node, python, ruby, Go, Rust…) | Apps and their helpers (anything in an `.app`, or launched straight from one with no shell in between) |
| Homebrew services (Postgres, Redis…) | macOS services (`/System`, `/usr/libexec`, `/usr/sbin`) |
| Docker, OrbStack, Rancher Desktop, Podman Desktop, Postgres.app, DBngin, Herd, MAMP, Local | |

There's no port-range filtering. Your choices always win over these defaults.

**Stopping a dev server** also stops the `npm`/`pnpm`/`yarn`/`bun`/`nodemon`/`--watch` wrapper above it and everything below it, so it can't respawn. A wrapper that also runs other servers (`pnpm -r dev` and the like) is left running, so stopping one app never stops its siblings. Portgas never stops the shell, terminal or editor you started it from.

**Servers with workers** (gunicorn, puma, uvicorn `--reload`) show as one row, the process that owns the socket, and stopping it stops the workers too.

**Stopping an app, Docker or an `ssh` tunnel** needs a second click, and stops only the process that owns the port.

**Polling:** every 3 seconds while the panel is open, every 15 while it's closed, and not at all while the display sleeps or the screen is locked.

**Force Quit** checks that each process is still the one it asked to stop (same pid and start time) before sending SIGKILL.

## Development

```sh
make test   # unit tests: parsing, naming, hiding, stop planning
make run    # build and open
```

Swift and SwiftUI, no third-party dependencies. `Sources/PortgasCore` holds everything that can be tested without a UI; `Sources/PortgasUI` is the status item, panel and views (with Xcode Previews in `Previews.swift`); `Sources/Portgas` is only the entry point.

## Credits

Inspired by [Port Menu](https://github.com/wieandteduard/port-menu) by [wieandteduard](https://github.com/wieandteduard) (MIT, per its README). Port Menu was used as a reference for what to build; Portgas is written from scratch and contains none of its code.

Portgas is an unofficial fan project, named for and drawn after the Flame-Flame Fruit from One Piece. It has no affiliation with One Piece, Eiichiro Oda, Shueisha or Toei Animation.

## License

MIT. See [LICENSE](LICENSE).
