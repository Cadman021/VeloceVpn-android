# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org/).

## [1.2.1] - 2026-12-06

### Fixed

- The traffic indicator no longer shows a permanent `0 B/s` while connected: Android's cleartext-HTTP policy blocked the loopback scrape of Xray's metrics listener, and the bundled `libXray` build serves `/debug/vars` instead of `/metrics`. Both the request and the parsing are fixed, and only inbound counters are summed so the same bytes are not counted twice
- While disconnected, or when Xray exposes no counter, the indicator now reads `n/a` instead of a misleading `0 B/s`; device-wide totals are no longer mixed into a tunnel series
- Adding a server no longer throws when the dialog is closed with the back gesture or by tapping outside it, and a clipboard result that arrives after dismissal is ignored
- Selecting another server while the tunnel is reconnecting now switches the real tunnel instead of leaving the UI and the active tunnel on different servers
- A failed automatic reconnect keeps its recovery card visible with a retry action instead of silently reverting to "disconnected"
- Subscriptions and configs are no longer buffered without a size limit before being rejected; oversized or slow responses are aborted mid-download
- Latency-test scratch files are unique per request, so parallel tests cannot overwrite each other

### Added

- `tool/android_network_probe`: a standalone adb-UID probe that samples system DNS, TLS-validated HTTPS over IPv4/IPv6, UDP STUN bindings and routes with and without the tunnel

### Changed

- The release workflow now requires `flutter analyze`, the Dart tests and the Kotlin unit tests to pass on the exact commit being released, before any APK is built

### Security

- The network security config permits cleartext HTTP only for `127.0.0.1` and `localhost`; every other host still rejects cleartext, keeping the default block on plaintext traffic

## [1.2.0] - 2026-11-27

### Added

- **Bring your own server:** import VLESS, VMess, Trojan and Shadowsocks share links, or a whole subscription URL, from a new **My Servers** screen
- Share-link parser covering TCP, WebSocket, gRPC, HTTPUpgrade, xHTTP and HTTP/2 transports with none/TLS/REALITY security, plus SIP002 and legacy Shadowsocks links
- Import limits (200 servers per batch, 4 KB per link) and duplicate detection based on a stable canonical-link hash
- My Servers entry point on the home and location screens, protocol badge, per-server latency test, delete confirmation and quick switching
- Optional auto-connect on app launch and after device reboot
- Boot receiver that restores the last tunnel only when the user opted in and the VPN consent is still valid

### Changed

- Custom server credentials are stored in Android Keystore-encrypted preferences; only the canonical share link is persisted, so the Xray outbound is rebuilt from scratch on every connect
- Quick Settings tile and boot auto-connect now share `VpnStarter`, so both paths apply the same stored split-tunneling settings
- Version bumped to `1.2.0+3`

### Security

- Centrally downloaded Xray configs now require a detached Ed25519 signature over the exact response bytes. The app pins the `v1` public key and rejects a missing, malformed, unknown-key, hash-mismatched or invalid signature before parsing or caching; only a config verified earlier in the same process may be reused as a fallback
- Downloaded configs are rebuilt from an allowlist: only app-owned TUN/loopback listeners and the app-owned proxy/block/direct/dns-out outbounds survive. Server-provided listeners, log/dns/env/script sections, unsupported outbounds and unvalidated routing rules are discarded; validated backend block rules remain supported
- Imported share links are validated before storage: protocol, UUID, host, port, REALITY public key, cipher whitelist and network/security combinations are all checked
- Custom-server configurations are generated on-device and never uploaded to the Veloce backend

## [1.1.0] - 2026-11-18

### Added

- Automatic reconnect with bounded exponential backoff after network loss, server failure or three failed health probes
- Connection health probe through a loopback SOCKS listener, with a "reconnecting" state in the app, tile and notification
- Tunnel-specific throughput from Xray's loopback Prometheus metrics; device-wide `TrafficStats` remains a short-lived fallback
- In-app update checker for GitHub Releases, checked at most once per day, with dismissible banner and manual check in Settings
- Redacted in-app diagnostics report (version, ABI, service state, traffic counters, last error) with copy-to-clipboard
- Downloaded Xray configs are now treated as untrusted: server-provided inbound listeners and logging are removed, only TUN and loopback SOCKS are created, and outbound tags are validated
- Deterministic loopback SOCKS port allocation; the selected port is reused by the tile and auto-reconnect
- Adaptive launcher foreground with proper safe-zone padding, round icon, Android 13 monochrome layer and a padded native splash logo

### Changed

- Version bumped to `1.1.0+2`
- Launcher icon resources moved to new names so the old, over-cropped assets are never referenced again

### Fixed

- Launcher and splash icons were cropped on circular/squircle masks after the 1.0.0 icon change
- Reconnect and health state now reach Flutter instead of showing a stale "connected" UI
- Traffic counters reset cleanly when Xray restarts on reconnect
- Loopback SOCKS and metrics ports are chosen dynamically, so an occupied port cannot block startup
- Wildcard exclusions such as `*.example.com` are normalized to Xray's `domain:` syntax
- CI release builds fail when signing material is missing; local builds still fall back to the debug key

## [1.0.0] - 2026-11-17

First public Android release.

### Added

- Server list grouped by country with search, favorites, recents and latency tests
- Xray TUN connection through `libXray`
- Per-app split tunneling (exclusive/inclusive) and IP/domain exclusions
- Optional ad-block server variant with automatic fallback to the normal config
- Quick Settings tile and foreground-service notification
- Dark/light themes and English, Persian, French, Chinese and Russian UI
- Live throughput indicator
- Local, network-free country flags
- Offline cache of the last server list with retry
- Encrypted last-config storage using Android Keystore; backup and device transfer disabled
- Release signing via `android/key.properties`; CI and tag-driven GitHub Release workflows with per-ABI APKs, SHA-256 and private Dart symbols

### Fixed

- Persian/Arabic RTL direction was overridden by `MaterialApp`
- Split-tunneling settings were not loaded before a cold-start connection
- Native start/stop state was not synchronised with Flutter (tile/notification actions)
- First connection could fail because the native start handshake raced `startService()`
- IPv6 traffic could bypass the VPN; IPv6 is now routed into the tunnel
- Selecting a new server while connected now reconnects instead of showing a misleading active badge
- `libXray` stop was moved off the main thread; start/stop generations prevent stale results
- Start while already running now releases the old TUN descriptor and network callback
- Empty inclusive-mode selection is rejected instead of tunneling every app
- Ad-block 404 now falls back to the normal configuration
- Location load failures now offer retry and a stale offline cache
- Unnecessary repeating animation and background speed polling removed
- Version display now comes from `package_info_plus`
- Notification permission is requested once; notification has a dedicated small icon and localized strings
- Settings and home screens are scrollable on small displays
- App ID changed to `com.cadman.veloce`; version bumped to `1.0.0+1`

## [0.1.0] - 2026-11-17

### Added

- Initial development build of the Android client
