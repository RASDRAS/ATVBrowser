# Changelog

## 0.4.0

- Extracted compatibility, ad-blocking, caching, User-Agent, and search-engine logic into `App/Core/ATVCompat.{h,m}`.
- Added a lightweight built-in **ad and tracker blocker** (enabled by default, toggleable in Settings, with an optional user blocklist at `<ATVDataDir>/blocklist.txt` and a session blocked-request counter).
- Hardened `ATVCompatibilityURLProtocol`:
  - Only rewrites `GET` HTML requests (`text/html`), avoiding interference with `POST` requests and uploads.
  - Enforced a 2 MB HTML buffer limit with automatic pass-through streaming fallback to protect the Apple TV 3's 512 MB RAM.
  - Properly propagates HTTP redirects back to `UIWebView` so relative links, cookies, and history remain accurate.
  - Fixed `<head>` script injection so it no longer matches `<header>` tags, and normalized rewritten responses to `charset=utf-8`.
- Expanded the **ES5 compatibility layer** injected into `<head>` before page scripts run: `fetch`/`Headers`/`Response`, `Object.assign`, `Array.from/includes/find/findIndex`, `String.includes/startsWith/endsWith/repeat/trimStart/trimEnd`, `Element.matches/closest/remove`, `NodeList.forEach`, `URL`, `URLSearchParams`, `AbortController`, `AbortSignal`, `ResizeObserver`, `IntersectionObserver`, `requestAnimationFrame`/`cancelAnimationFrame`, `queueMicrotask`, `globalThis`, `navigator.sendBeacon`, and early `window.open`/`_blank` routing.
- Added a **User-Agent profile selector** in Settings (`iPad Legacy`, `iPhone Mobile`, `Mac Desktop`, `Modern iPad`).
- Changed the default **search engine** to **DuckDuckGo HTML** (`https://html.duckduckgo.com/html/`), with a selector in Settings (`DuckDuckGo HTML`, `DuckDuckGo Lite`, `Google`).
- Configured a memory-friendly `NSURLCache` (2 MB RAM / 16 MB disk), added `UIApplicationDidReceiveMemoryWarningNotification` cleanup, and added a **Clear cache and cookies** action in Settings.
- Added readable localized **HTML error pages** for SSL/TLS (`-1200`) and network failures instead of silent blank screens.
- Updated translations across Italian, English, German, French, and Spanish (78 keys).

### Tested on hardware (`AppleTV3,2`, Apple TV Software 7.x)
- **Working**: DuckDuckGo HTML and DuckDuckGo Lite search results, Settings controls, live User-Agent switching, ES5 polyfill injection.
- **Known limitation (next step)**: sites that reject iOS 8.4 `SecureTransport` handshakes (for example `https://it.wikipedia.org/`, returning `NSURLErrorDomain -1200` / `-9824`) still require a bundled modern TLS stack (`libcurl` + `OpenSSL`/`mbedTLS` + CA bundle), planned for the next release. Google Search also continues to gate results behind modern JS.

## 0.3.5

- Added Italian, English, German, French, and Spanish interface translations.
- Fixed loading translations from the appliance bundle, including the selected language and Italian fallback.
- Removed the navigation mode overlay that covered part of the web page and pointer.
- Improved remote-controlled scrolling in nested page areas and restored pointer mode with Select.
- Routed links that request a new window back into the browser view.
- Reorganized the home screen and made phone-assisted URL entry clearer.
- Added a remote-control guide to the README.
- Updated package and app metadata to version 0.3.5.

The browser still uses Apple TV 3's legacy UIWebView/WebKit. Compatibility with current sites and embedded video remains limited by the device software and hardware.

## Previous release

The previous GitHub release was `v0.3.4-rc.1`.
