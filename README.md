# ATVBrowser

A community browser appliance for jailbroken Apple TV 3, written in Objective-C and integrated with the legacy BackRow interface. The application is experimental and uses the system's legacy `UIWebView`/WebKit engine.

## Why this project exists

ATVBrowser began with a practical question: can an Apple TV 3, a device whose software is based on iOS 8, still be useful for browsing the web from a television with its original remote? The aim is to explore the limits of this hardware and make browsing as usable as possible without pretending that software changes can turn its old WebKit engine into a current browser.

The project is built as a native BackRow appliance rather than a web page or a companion server. Its Objective-C code targets ARMv7 and the iOS 8.4 SDK, uses BackRow-compatible controller integration, and renders web content with the system UIWebView/WebKit. The interface is designed for directional remote navigation, with a custom on-screen keyboard, URL/search entry, favorites, history, and a loading indicator. A phone-assisted URL entry service is available on the local network. Compatibility work includes a fetch polyfill injected into HTML responses; the app also has a native playback path for selected direct media URLs.

The original goals were broader than the currently verified feature set: improve navigation and text entry, make modern pages more readable and interactive, investigate video playback, and explore ways for a phone to provide input. A Brave-style ad blocker and a newer system WebKit/driver were discussed as possible directions, but they are not implemented. Modern site compatibility remains limited by the Apple TV's system WebKit, JavaScript APIs, TLS stack, codecs, and memory. The project is an experiment in extending a legacy device, not a claim that every contemporary site or streaming service will work.

## Current status

This project is an experimental hobby project. It has been built for Apple TV 3 (`armv7`, Apple TV Software 7.x / iOS 8.4 SDK). Compatibility with modern websites is limited by the WebKit, JavaScript, TLS, codec, and memory capabilities of the device. A desktop User-Agent does not update the rendering engine. Video playback support is limited and site-specific streaming services may not work.

The browser currently includes a remote-controlled home screen, URL/search entry, favorites and history, an on-screen keyboard, phone-assisted URL entry on the local network, legacy web rendering, diagnostic logging, and direct-media playback support for selected formats. Features and stability vary by firmware and site; please report tested device/firmware and reproducible steps in issues.

## Requirements

- Jailbroken Apple TV 3 with Apple TV Software 7.x and a loader that supports third-party `.frappliance` bundles.
- SSH access to the Apple TV for installation.
- A Mac with Xcode command-line tools, an iPhoneOS 8.4 SDK, `ld64-242`, and `ldid` for building from source.
- The Makefile expects the toolchain at `../toolchain` by default; override it with `TOOLCHAIN=/path/to/toolchain`.

## Build

From the repository root:

```sh
make clean
make TOOLCHAIN="/path/to/atv-toolchain"
```

The appliance bundle is created at `build/ATVBrowser.frappliance`.

## Install

For a prebuilt experimental package, see the [GitHub Releases](https://github.com/RASDRAS/ATVBrowser/releases) page. Download the `.tar.gz` appliance archive and transfer/install it as shown below. This community build has not been validated on other Apple TV 3 devices.

Replace `<APPLE_TV_IP>` with the address of your Apple TV. Build first, then run these commands on the Mac:

```sh
tar -czf /tmp/ATVBrowser-install.tar.gz -C build ATVBrowser.frappliance
scp -O -o HostKeyAlgorithms=+ssh-rsa /tmp/ATVBrowser-install.tar.gz root@<APPLE_TV_IP>:/tmp/ATVBrowser-install.tar.gz
ssh -o HostKeyAlgorithms=+ssh-rsa root@<APPLE_TV_IP>
```

On the Apple TV shell:

```sh
ARCHIVE="/tmp/ATVBrowser-install.tar.gz"
DEST="/Applications/AppleTV.app/Appliances/ATVBrowser.frappliance"
STAGE="${DEST}.staging.$(date +%Y%m%d-%H%M%S)"

tar -tzf "$ARCHIVE" >/dev/null || exit 1
mkdir "$STAGE" || exit 1
tar -xzf "$ARCHIVE" -C "$STAGE" || exit 1
test -f "$STAGE/ATVBrowser.frappliance/ATVBrowser" || exit 1

if [ -e "$DEST" ]; then
  BACKUP="${DEST}.backup.$(date +%Y%m%d-%H%M%S)"
  mv "$DEST" "$BACKUP" || exit 1
fi

mv "$STAGE/ATVBrowser.frappliance" "$DEST" || exit 1
rmdir "$STAGE"
chown -R root:wheel "$DEST"
sync
reboot
```

Keep the backup until the new build has been verified. The exact jailbreak and SSH setup depend on the device and firmware.

## Project layout

- `App/Core/` — appliance registration and BackRow entry points.
- `App/Screens/` — browser interface, remote navigation, keyboard, phone URL input, web view, and media handling.
- `App/Resources/` — appliance metadata, localized display name, and menu artwork.
- `Kit/Core/` — runtime bridge and logging.
- `Kit/UI/` — BackRow host controller and screen stack.

## Privacy and network behavior

The phone-assisted URL input server listens on the Apple TV's local network at port `8765` and requires a short-lived pairing code displayed by the app. It is not intended to be exposed to the public internet. The project does not contain a fixed device address or credentials.

## Contributing and issue reports

Please include the Apple TV model, Apple TV Software version, steps to reproduce, and relevant sanitized logs. Remove IP addresses, pairing codes, usernames, and other private information from reports before posting.

## License

See [LICENSE](LICENSE).
