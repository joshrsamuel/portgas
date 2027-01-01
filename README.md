# Portgas

Your local servers, named your way.

A tiny native menu bar app that shows the dev servers running on your Mac, and nothing else.

<picture>
  <source media="(prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/demo-still-dark.webp">
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/demo-still-light-black.webp">
  <source media="(max-width: 600px) and (prefers-color-scheme: dark)" srcset="docs/demo-compact-dark.webp">
  <source media="(max-width: 600px)" srcset="docs/demo-compact-light-black.webp">
  <source media="(prefers-color-scheme: dark)" srcset="docs/demo-wide-dark.webp">
  <img src="docs/demo-wide-light-black.webp" width="880" alt="The Portgas panel open under its menu bar item. A server is renamed Shop and given an orange icon, and keeps both when it restarts on port 4000. Spotify's port is hidden from its row's menu, and the Hidden count goes from 14 to 15.">
</picture>

## What it does

- **Only your servers.** Every port you're listening on, with its project, git branch and port. Apps and macOS services are hidden from the start; you can show them again.
- **Open or copy** `localhost:<port>` in one click.
- **Rename and color** a server. It keeps both when it restarts on a new port.
- **Stop** a server along with the `npm`/`pnpm`/`yarn` process above it, so it can't respawn. Never your shell, terminal or editor.
- **Keyboard first:** ↑ ↓, ↩ to open, ⌘C to copy, ⌘⌫ to stop.

## Download

Requires macOS 14 (Sonoma) or later.

1. Download the DMG from [Releases](https://github.com/joshrsamuel/portgas/releases/latest) and drag Portgas into Applications.
2. Open Portgas. It isn't notarized yet, so the first time you open it, go to **System Settings › Privacy & Security** and click **Open Anyway**.

When a new version is out, Settings shows a Download button. Portgas asks GitHub once a day, only when you open it, and sends nothing else. Turn it off in Settings.

## Build from source

```sh
git clone https://github.com/joshrsamuel/portgas.git
cd portgas
make install
```

Requires Xcode or the command-line tools (`xcode-select --install`). `make test` runs the tests; `make release` builds the DMG.

## Credits

Inspired by [Port Menu](https://github.com/wieandteduard/port-menu) by [wieandteduard](https://github.com/wieandteduard). Portgas is written from scratch and contains none of its code.

An unofficial fan project named for the Flame-Flame Fruit from One Piece, with no affiliation with Eiichiro Oda, Shueisha or Toei Animation.

## License

MIT
