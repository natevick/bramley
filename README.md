# Bramley

**A small, fast, native desktop player for Apple Music.** For Linux and macOS.

Bramley is written in [Blood](https://github.com/anomalyco/blood). There is no browser engine, and the window is drawn by the processor, so it needs no graphics driver. Versions up to 0.7.3 were written in Rust.

- On Linux, Apple's own MusicKit JS runs unmodified, fetched from Apple at runtime, inside a small embedded JavaScript engine (QuickJS-NG). The web interfaces it needs (media element, Media Source Extensions, Encrypted Media Extensions, fetch) are provided natively and backed by the Widevine CDM from your installed Chrome. Bramley never ships or modifies that CDM.
- On macOS, Bramley plays through Apple's native MusicKit framework.

Memory is a hard requirement. The budget for the whole app is 200 MiB while playing and 100 MiB while browsing on Linux, and 150 MB and 80 MB on macOS. Version 0.8.0 measures 133 and 38 MiB on Linux, and 109 and 77 MB on macOS.

## Status

Bramley is at v0.8 and releases for Linux and macOS ship together from [GitHub Releases](https://github.com/natevick/bramley/releases). It works today:

- Sign in with your Apple Music account, then play full songs with play, pause, next, previous, seek, shuffle, repeat and a queue.
- Home, search, and your library (playlists, albums, songs, artists), with album and playlist pages.
- Keyboard navigation. Press `?` in the app for the shortcuts.
- Media keys. On Linux, Bramley tells your desktop's media controls (MPRIS) the title, artist and album that is playing, so every program on your session can see them. To turn that off: `echo off > ~/.config/bramley/media-keys`, then restart Bramley.
- A volume control on Linux. macOS has none, because MusicKit offers no volume API: use the system volume.
- A command line (`bramley play`, `pause`, `next`, `search <term>` and more) and an MCP server (`bramley mcp`) for scripts and AI agents. Run `bramley help` to print the full command list.

Not supported: Intel Macs, macOS 14 or older, and 32-bit or ARM Linux. There is no in-app update check.

## Requirements

- An Apple Music subscription.
- **Linux:** x86_64 with glibc 2.38 or later (Ubuntu 24.04, Debian 13, Fedora 39, or a current Arch), and Google Chrome. Bramley loads the Widevine CDM that Chrome installs at `/opt/google/chrome/WidevineCdm`, because Bramley does not ship one. Also a PulseAudio-compatible sound server (PulseAudio, or PipeWire with `pipewire-pulse`), and `xdg-open` (the `xdg-utils` package), which sign-in uses to open your browser. Bramley uses your system's OpenSSL 3 or 4, libcurl, D-Bus, libpulse, Wayland, XCB, xkbcommon, FreeType, HarfBuzz and Fontconfig libraries.
- **macOS:** an Apple silicon Mac on macOS 15 or later. (Version 0.7.3 is the last one for macOS 14.) No Chrome is needed.

## Install on Linux

### Arch and Omarchy

The AUR package `bramley-bin` is not published. Build it from the PKGBUILD in this repository. Install `google-chrome` from the AUR first, then:

```
git clone https://github.com/natevick/bramley
cd bramley/packaging/aur/bramley-bin
makepkg -si
```

`packaging/aur/README.md` lists the dependencies and the checksum step.

To keep the cache warm while Bramley is closed: `systemctl --user enable --now bramley-warm.timer`. The package installs this timer.

### Release tarball

Download `bramley-v<version>-x86_64-unknown-linux-gnu.tar.gz` and its `.sha256` file from [Releases](https://github.com/natevick/bramley/releases), then:

```
sha256sum -c bramley-v*-x86_64-unknown-linux-gnu.tar.gz.sha256
tar xzf bramley-v*-x86_64-unknown-linux-gnu.tar.gz
install -Dm755 bramley-v*/bramley ~/.local/bin/bramley
bramley
```

The tarball also holds a desktop entry, an icon and the warm-cache units under `packaging/`. The units expect `/usr/bin/bramley`, so only the package sets them up.

### From source

You need Docker. The container holds Blood 0.0.21 and every library, and `./b` runs a command inside it.

```
docker build -t bramley-blood toolchain
git clone --branch v0.0.21 https://github.com/anomalyco/blood .blood-src
sh spikes/window/vendor.sh .blood-src
B_DIR=pkg ./b blood pkg fetch
B_DIR=pkg ./b blood build bramley.main --release -o build/bramley
pkg/build/bramley
```

## Install on macOS

1. Download `Bramley-<version>-macos-arm64.zip` from [Releases](https://github.com/natevick/bramley/releases) and unzip it. The app is signed with a Developer ID and notarized by Apple.
2. Move `Bramley.app` to `/Applications` and open it.
3. Click **Sign in**. macOS asks whether Bramley may access Media & Apple Music. Click Allow. If you refused it before, allow Bramley in System Settings > Privacy & Security > Media & Apple Music.

Bramley's **Sign out** only forgets its own tokens. To revoke access, turn Bramley off in that same System Settings pane. The command line lives inside the app: `/Applications/Bramley.app/Contents/MacOS/bramley`.

## Sign in on Linux

Click **Sign in** in the app, or run `bramley sign-in`. Bramley starts a short-lived web page on `127.0.0.1` and opens it in your default browser with `xdg-open`. Click **Sign in** on that page and finish in Apple's own sign-in window. Bramley only receives the access token Apple hands back. The page expires after 10 minutes. If no browser opens, run `bramley sign-in` while Bramley is running: it prints the address to open yourself.

Bramley keeps the token in your desktop's Secret Service keyring (for example gnome-keyring). Without one it uses a private file under `~/.config/bramley`.

## Updates

Bramley does not update itself. Your sign-in and settings from 0.7 carry over. Download the new release and replace the old one: unzip the new Mac app over the old one, or untar and reinstall on Linux. With the PKGBUILD, set `pkgver` to the new version, run `updpkgsums`, and run `makepkg -si` again.

## Reporting bugs

Open an issue at [github.com/natevick/bramley/issues](https://github.com/natevick/bramley/issues). Include:

- the Bramley version (`bramley --version`), your OS and version, and for Linux your sound server;
- what you did, what you expected, and what happened;
- the output of `bramley now`, with Bramley running. It prints the app's state as JSON, including what is playing and, while a sign-in is waiting, its local sign-in link. Read it first and delete anything you want to keep private.

## Ground rules

`docs/compliance.md` lists the rules Bramley follows to stay within Apple's developer terms. Among them:

- MusicKit JS is never bundled, patched or re-hosted.
- Decrypted audio never touches disk.
- Bramley never impersonates Apple's web player.

Bramley is not affiliated with or endorsed by Apple. Apple and Apple Music are trademarks of Apple Inc., registered in the U.S. and other countries.

## Development

Bramley up to 0.7.3 was written in Rust. That code is on the `rust` branch and under its release tags.

`docs/` holds the rules, measurements and test results. `./b blood test --all-reaching` runs the main tests, and `B_DIR=pkg ./b blood test bramley bramley_dev bramley_sabotage combined window` the window ones. `mac/test.sh` runs them on a Mac.

## License

MIT. See `LICENSE`. Bramley also contains work by others, listed with its licences in `THIRD-PARTY-NOTICES.md`. One file, `pkg/media/aac_tables.blood`, is under the Mozilla Public License 2.0.
