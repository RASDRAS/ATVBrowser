<p align="center">
  <img src="App/Resources/Browser.png" alt="ATVBrowser icon" width="320">
</p>

<h1 align="center">ATVBrowser</h1>

<p align="center">
  A homebrew web browser experiment for the jailbroken Apple TV 3.<br>
  Built in Objective-C for BackRow, the TV screen, and the original remote.
</p>

<p align="center">
  <a href="https://github.com/RASDRAS/ATVBrowser/releases/tag/v0.4.0"><img alt="Release v0.4.0" src="https://img.shields.io/badge/release-v0.4.0-orange?style=flat-square"></a>
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-blue?style=flat-square"></a>
  <img alt="Apple TV 3, ARMv7" src="https://img.shields.io/badge/device-Apple%20TV%203%20%7C%20ARMv7-555?style=flat-square">
</p>

<p align="center">
  <a href="https://github.com/RASDRAS/ATVBrowser/releases/tag/v0.4.0">Download ATVBrowser 0.4.0</a>
  · <a href="#compatibility-and-limitations">Compatibility</a>
  · <a href="#install-or-build">Install or build</a>
  · <a href="CHANGELOG.md">What's new</a>
</p>

> [!WARNING]
> This is an experimental project for a **jailbroken Apple TV 3**. It uses the device's old `UIWebView`/WebKit engine, so many modern websites will render incorrectly or fail to load. The current build was compiled, but has not been validated across other Apple TV 3 devices. Read the limitations and installation notes before installing.

## What it does

<img width="1671" height="941" alt="Infografica comandi del telecomando Apple (1)" src="https://github.com/user-attachments/assets/e86a9b54-622a-417e-89a4-d9e5e0863b87" />

ATVBrowser explores whether the Apple TV 3 can still be useful for simple web browsing from the couch. It is a native BackRow appliance, not a modern browser engine or a web page running on another computer.

- Remote-controlled home screen with URL entry, favorites, history, and Settings.
- Built-in lightweight ad and tracker blocker (toggleable in Settings, with optional custom `blocklist.txt`).
- Selectable search engine (**DuckDuckGo HTML** by default, **DuckDuckGo Lite**, or Google) and **User-Agent** profiles.
- On-screen keyboard and a phone-assisted way to enter an address from the same local network.
- Legacy web rendering through the system `UIWebView`/WebKit with an expanded ES5 polyfill layer injected into `<head>`.
- Memory-friendly caching (`2 MB` RAM / `16 MB` disk), memory-warning cleanup, and cache/cookie clearing.
- Readable error pages for TLS/SSL and network failures instead of blank screens.
- Back, forward, reload, and a page-loading indicator.
- Experimental playback for some direct media URLs through the system media framework.
- Interface text in Italian, English, German, French, and Spanish.

The aim is to make the old device as usable as its system software allows, and to document what works so other people can test and improve it. This project does not include a newer WebKit, video drivers, a Brave-style ad blocker, or guarantees for current streaming sites.

## Compatibility and limitations

| Area | Details |
| --- | --- |
| Device | Apple TV 3 (`AppleTV3,2`) |
| System | Jailbroken Apple TV Software 7.x, with a compatible appliance loader |
| CPU target | ARMv7 |
| Browser engine | System `UIWebView` / WebKit; the exact version depends on device firmware |
| Modern websites | Best effort. New JavaScript APIs, CSS, TLS requirements, certificates, memory use, or site-specific checks can prevent a page from working |
| Video | Limited to media formats and direct URLs the system can play. A site's embedded player, DRM, or streaming setup may not work |

Changing the User-Agent can affect which page a site serves, but it does not upgrade WebKit, TLS, codecs, or the operating system. A blank page can therefore be a platform limitation even when the address opens.

## Install or build

## Use the Apple TV remote

| Button | Home and settings | Browser | Native video player |
| --- | --- | --- | --- |
| Up / Down / Left / Right | Move focus through the menu | Move the pointer; in scroll mode, scroll the page | — |
| Select | Open the focused item | Click at the pointer; in scroll mode, return to pointer mode | Play or pause |
| Play / Pause | — | Toggle pointer and scroll modes | Play or pause |
| Rewind / Fast Forward | — | Go back / forward in page history | Seek backward / forward by 10 seconds |
| Menu | Return to the previous app screen | Return to the app home screen | Return to the app home screen |

When a web page opens its on-screen keyboard, use the arrows and Select to enter text. Menu closes that keyboard.

### Install the prebuilt package

Download `ATVBrowser-0.4.0.tar.gz` and its checksum file from the [v0.4.0 release](https://github.com/RASDRAS/ATVBrowser/releases/tag/v0.4.0). The archive contains the `.frappliance` bundle; the checksum lets you verify the download.

You need a jailbroken Apple TV 3, SSH access, and a compatible loader. The commands below download and verify the archive, transfer it to the Apple TV, preserve the current appliance, then install the new one. Keep the backup until you have checked the new build on the device.

<details>
<summary>Show Mac and Apple TV install commands</summary>

On the Mac, download the release archive and check that its SHA-256 matches the published value:

```sh
curl -fL "https://github.com/RASDRAS/ATVBrowser/releases/download/v0.4.0/ATVBrowser-0.4.0.tar.gz" -o /tmp/ATVBrowser-0.4.0.tar.gz
shasum -a 256 /tmp/ATVBrowser-0.4.0.tar.gz
```

Expected SHA-256:

```text
20c522366638b95023f7c82275deaf50dd12e8abc8e836cca23b76000e5a0075
```

Transfer the archive and connect to the Apple TV, replacing `<APPLE_TV_IP>` with its address:

```sh
scp -O -o HostKeyAlgorithms=+ssh-rsa /tmp/ATVBrowser-0.4.0.tar.gz root@<APPLE_TV_IP>:/tmp/ATVBrowser-0.4.0.tar.gz
ssh -o HostKeyAlgorithms=+ssh-rsa root@<APPLE_TV_IP>
```

On the Apple TV SSH session, run:

```sh
set -e
ARCHIVE="/tmp/ATVBrowser-0.4.0.tar.gz"
DEST="/Applications/AppleTV.app/Appliances/ATVBrowser.frappliance"
STAMP="$(date +%Y%m%d-%H%M%S)"
STAGE="${DEST}.staging.${STAMP}"

tar -tzf "$ARCHIVE" >/dev/null
mkdir "$STAGE"
tar -xzf "$ARCHIVE" -C "$STAGE"
test -x "$STAGE/ATVBrowser.frappliance/ATVBrowser"

if [ -e "$DEST" ]; then
  BACKUP="${DEST}.backup.${STAMP}"
  mv "$DEST" "$BACKUP"
  echo "Backup created at: $BACKUP"
fi

mv "$STAGE/ATVBrowser.frappliance" "$DEST"
rmdir "$STAGE"
chown -R root:wheel "$DEST"
sync
reboot
```

`scp -O` and the SSH host-key option support older Apple TV software. Use the address shown by your own device; don't post it or your root password publicly.

If the new appliance does not start, replace `<BACKUP_PATH>` with the exact path printed above and run this in the Apple TV SSH session:

```sh
DEST="/Applications/AppleTV.app/Appliances/ATVBrowser.frappliance"
BACKUP="<BACKUP_PATH>"
FAILED="${DEST}.failed.$(date +%Y%m%d-%H%M%S)"

test -d "$BACKUP" || exit 1
if [ -e "$DEST" ]; then mv "$DEST" "$FAILED"; fi
mv "$BACKUP" "$DEST"
chown -R root:wheel "$DEST"
sync
reboot
```

</details>

### Build from source

Builds target ARMv7 and the iPhoneOS 8.4 SDK. You need the matching legacy linker (`ld64-242`), `ldid`, and Xcode command-line tools. The Makefile expects the toolchain at `../toolchain` by default; set `TOOLCHAIN` if yours is elsewhere.

```sh
make clean
make TOOLCHAIN="/path/to/atv-toolchain"
```

The resulting appliance is `build/ATVBrowser.frappliance`.

## Privacy and local phone input

Phone-assisted URL entry is served by the Apple TV on TCP port `8765`. It listens on the device's network interfaces and uses a six-digit pairing code generated for the current app session. The page and code are sent over plain HTTP, so use this only on a trusted local network. Do not expose or forward this port to the internet. Avoid posting the pairing code, device address, or raw diagnostic logs publicly.

## Help improve it

Testing on another Apple TV 3 and documenting the exact result is valuable. When opening an issue, include the device model, Apple TV software version, the steps you took, and what appeared on screen. For crashes or broken pages, attach relevant logs only after removing IP addresses, pairing codes, usernames, and other private details.

Ideas for code and reproducible bug reports are welcome. Include the device and firmware you tested, and say plainly if hardware testing was not possible. A successful build does not guarantee that a feature works on every device.

## License

ATVBrowser is released under the [MIT License](LICENSE).
