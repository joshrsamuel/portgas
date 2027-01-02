# Portgas

A native menu bar app to see every dev server running on your Mac.

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/demo-still-light.webp">
  <source media="(max-width: 600px)" srcset="docs/demo-compact-light.webp">
  <img src="docs/demo-wide-light.webp" width="880" alt="The Portgas panel open under its menu bar item. The pointer rests on acme › web, a monorepo app named by its folder, and ⌘R renames it Shop in place. Its menu gives it an orange icon, and it keeps its name and colour when it restarts on port 3001. Spotify's port is hidden from its row's menu, which lists ⌘H beside Hide This Port, and the Hidden count goes from 14 to 15. Then ⌘⌫ on the Shop row stops it: a spinner replaces its buttons, the row leaves, and the running count drops to 3.">
</picture>

## Features

- - **Only the servers you need to see:** Every port you're listening on, with its project, git branch and port. In a monorepo, each server is named by its folder, like `acme › web` and `acme › api`. Apps and macOS services are hidden from the start; you can show them again.
- **Open or stop** `localhost:<port>` in one click. Stop also halts the `npm`/`pnpm`/`yarn` process above it, so it can't respawn.
- **Give every server its own name and color:** A server that's the only one showing from its folder keeps both when it restarts on a new port.
- **Keyboard first:** ↑ ↓, ↩ to open, ⌘C to copy, ⌘R to rename, ⌘H to hide, ⌘⌫ to stop.

## Download

Requires macOS 14 (Sonoma) or later.

1. Download the DMG from [Releases](https://github.com/joshrsamuel/portgas/releases/latest) and drag Portgas into Applications.
2. Portgas isn't notarized yet. The first time you open it, press **Done** on the popup.  
Then, go to **System Settings › Privacy & Security**, scroll down to **Security** and click **Open Anyway**.

When a new version is out, Settings shows a Download button. Turn it off in Settings.

## Build from source

```sh
git clone https://github.com/joshrsamuel/portgas.git
cd portgas
make install
```

Requires Xcode or the command-line tools (`xcode-select --install`). `make test` runs the tests; `make release` builds the DMG.

## Credits

Portgas was inspired by [Port Menu](https://github.com/wieandteduard/port-menu)! I hope Portgas can expand on an already amazing idea and help more devs wrangle their localhosts!

###

Portgas is named after Portgas D. Ace from *One Piece*.

Portgas is an independent project. It is not affiliated with, endorsed by or sponsored by Eiichiro Oda, Shueisha, Toei Animation or anyone else involved with *One Piece*. *One Piece* and its characters are trademarks and copyrights of their respective owners.

## License

MIT
