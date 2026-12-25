<div align="center">
  <a href="https://github.com/naimurhamim/SCENIX-H">
    <img src="assets/images/app_logo.png" alt="SCENIX-H Logo" width="112" height="112" />
  </a>

  <h1>SCENIX-H</h1>

  <p>
    <strong>ISP-Aware BDIX Cinema, Series, Anime &amp; Ad-Free Live TV Hub for Windows &amp; Android — crafted in Apple Liquid Glass.</strong>
  </p>

  <p>
    <a href="https://github.com/naimurhamim/SCENIX-H/releases/latest">
      <img src="https://img.shields.io/github/v/release/naimurhamim/SCENIX-H?style=flat-square&color=E50914&label=Latest%20Release" alt="Latest Release" />
    </a>
    <a href="https://github.com/naimurhamim/SCENIX-H/stargazers">
      <img src="https://img.shields.io/github/stars/naimurhamim/SCENIX-H?style=flat-square&color=0891B2" alt="GitHub Stars" />
    </a>
    <a href="LICENSE">
      <img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="MIT License" />
    </a>
    <img src="https://img.shields.io/badge/Platform-Android%20%7C%20Windows%20x64-3DDC84?style=flat-square" alt="Platforms: Android & Windows" />
    <img src="https://img.shields.io/badge/Flutter-3.41+-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter" />
    <a href="https://github.com/naimurhamim">
      <img src="https://img.shields.io/badge/Made%20by-MD%20Naimur%20Rashid-11131A?style=flat-square" alt="Author" />
    </a>
  </p>

  <p>
    <a href="https://github.com/naimurhamim/SCENIX-H/releases/latest">
      <img src="https://img.shields.io/badge/Download-Windows%20Setup.exe-E50914?style=for-the-badge&logo=windows&logoColor=white" alt="Download Windows Installer Setup.exe" />
    </a>
    &nbsp;
    <a href="https://github.com/naimurhamim/SCENIX-H/releases/latest">
      <img src="https://img.shields.io/badge/Download-Android%20APK-0F172A?style=for-the-badge&logo=android&logoColor=white" alt="Download Android APK" />
    </a>
  </p>

  <p>
    <a href="#why-scenix-h-purpose">Why SCENIX-H</a>
    &nbsp;&middot;&nbsp;
    <a href="#screenshots-showcase">Screenshots</a>
    &nbsp;&middot;&nbsp;
    <a href="#key-features">Features</a>
    &nbsp;&middot;&nbsp;
    <a href="#download--installation">Download</a>
    &nbsp;&middot;&nbsp;
    <a href="#optional-byok-metadata--discovery-apis">BYOK APIs</a>
    &nbsp;&middot;&nbsp;
    <a href="#automatic-release-updater">Auto-Updates</a>
    &nbsp;&middot;&nbsp;
    <a href="#build-from-source">Build from Source</a>
  </p>
</div>

---

## Why SCENIX-H (Purpose)

Local ISPs in Bangladesh run ultra-fast **BDIX** FTP indexes, `CircleFTP` archives, `h5ai` directories, `Emby/Jellyfin` libraries, and LAN Live TV servers — yet watching from them usually means juggling dozens of IP links, slow directory listings, ad-heavy DooPlay clones, and broken mobile browser streams.

**SCENIX-H solves this by bringing your ISP's reachable BDIX servers and ad-free IPTV into a single native media hub:**

- **Instant ISP-Aware Discovery:** Probes only servers reachable on your current Wi-Fi or broadband connection, ranks them by lowest ping (`ms`), and merges duplicate titles across multiple BDIX mirrors into one clean card.
- **Native Ad-Free Viewing & Offline Downloads:** Stream inside an MX-style `media_kit` player with dual-audio tracks, 200% boost, gesture controls, and Bangla/English/Hindi subtitles — or jump directly to **VLC**, **MPV**, **PotPlayer**, **MX Player**, or fast local BDIX downloads.
- **Zero Accounts & Zero Bundled Secrets:** No sign-up walls, no ads, and zero API keys hardcoded in source control. Core BDIX browsing works immediately out of the box, with optional user-supplied (`BYOK`) metadata & discovery APIs saved strictly on your own device.

---

## Screenshots Showcase

> Click any screenshot to inspect full resolution.

<table>
  <tr>
    <th width="64%">Desktop — Apple Liquid Glass Home (`145 BDIX` Live)</th>
    <th width="36%">Mobile — Floating Liquid Glass Dock</th>
  </tr>
  <tr>
    <td align="center" valign="top">
      <a href="docs/screenshots/desktop-home.jpg">
        <img src="docs/screenshots/desktop-home.jpg" alt="SCENIX-H Desktop Liquid Glass Home Screen" width="100%" />
      </a>
      <p><sub>Sticky sliding Crimson capsule navigation, live ISP server counter badge, hero carousel, quick filters, and Top 10 Trending row.</sub></p>
    </td>
    <td align="center" valign="top">
      <a href="docs/screenshots/mobile-home.jpg">
        <img src="docs/screenshots/mobile-home.jpg" alt="SCENIX-H Mobile Floating Liquid Dock" width="240" />
      </a>
      <p><sub>Compact mobile header with theme toggle and a tactile 5-slot sliding Crimson Liquid Glass bottom dock.</sub></p>
    </td>
  </tr>
</table>

<table>
  <tr>
    <th width="50%">Multi-Mirror BDIX Server &amp; Player Picker</th>
    <th width="50%">Watchmode Streaming Sources &amp; TasteDive Discovery</th>
  </tr>
  <tr>
    <td align="center" valign="top">
      <a href="docs/screenshots/player-picker.jpg">
        <img src="docs/screenshots/player-picker.jpg" alt="Select BDIX Server and Player modal" width="100%" />
      </a>
      <p><sub>Latency-badged BDIX mirrors (`Circle FTP 36ms`), optional subtitle track field, in-app MX-style player, external players, and fast BDIX download.</sub></p>
    </td>
    <td align="center" valign="top">
      <a href="docs/screenshots/discovery-streaming.jpg">
        <img src="docs/screenshots/discovery-streaming.jpg" alt="Watchmode OTT chips and TasteDive More Like This recommendations" width="100%" />
      </a>
      <p><sub>Official OTT availability chips powered by Watchmode alongside TasteDive / TMDB recommendations auto-linked to local BDIX streams when available.</sub></p>
    </td>
  </tr>
</table>

---

## Key Features

| Area | Highlights |
|---|---|
| **ISP-Aware BDIX Discovery** | Scans curated & community BDIX lists (`media-ftp-servers`, `live-tv-servers`, plus offline seed fallback) across `CircleFTP`, `h5ai`, `Apache/Nginx Open Directory`, `Emby/Jellyfin`, and `WordPress DooPlay`. |
| **Pro Infinite Scroll & Category Pagination** | Server-side category routing (`CircleFTP` `category=<id>`) with O(1) incremental deduplication (`54,000+` archive scope support) and streaming batches without scroll stutter. |
| **Hybrid Instant Search** | `0ms` local BDIX prefix/fuzzy matching paired with `200ms`-debounced TMDB autocomplete cards featuring mini posters and `ON BDIX` availability indicators. |
| **100% Ad-Free Live TV & IPTV** | Auto-discovers LAN BDIX TV panels (`/api/channels`, `/channels.json`) plus 10 curated `iptv-org` playlists (`Bangladesh`, `Bengali`, `Movies`, `Sports`, `News`, `Kids`, `Anime`, etc.) with multi-mirror failover and local `.m3u` / `.m3u8` import. |
| **MX-Style Player, Hold-to-2x & Borderless** | Native `media_kit` playback with Press &amp; Hold `2x` fast-forward, Windows borderless fullscreen (`F`/`F11`/double-click), mobile auto-rotate + 1-tap `Portrait`/`Landscape` toggle, dual-audio switching, 200% software boost, vertical swipe brightness/volume, double-tap seek, OpenSubtitles auto-fetch (`বাংলা`, `English`, `Hindi`), smart external-player failover, and fast local downloads. |
| **QR Camera & LAN Device Sync** | Sync Watchlist, Watch History, Custom BDIX Servers, Live TV &amp; Settings directly over local Wi-Fi using **In-App Camera QR Scan** (Android), **1-Tap Auto-Discover**, or **6-Digit Sync Code** with **Smart Merge** &amp; zero cloud servers. |
| **External Players & Watch History** | Launch streams in `VLC`, `MX Player`, `MPV`, `PotPlayer`, `Nova`, `Built-in Web`, or `.m3u Playlist` — every external launch is recorded automatically in **Library &rarr; History** with a player badge while keeping **Continue Watching** clutter-free. |
| **Apple Liquid Glass & Bilingual UI** | System-synced **Black+Crimson** (Dark) & **White+Crimson** (Light) themes, specular cut-glass bevel rims, tactile spring press rebound, desktop cursor spotlight, sliding nav capsule, and **English / বাংলা** UI switcher. |
| **Shorebird OTA & In-App Auto-Updater** | Bundled with **Shorebird OTA** (Android &amp; Windows) for instant Dart/UI patches without full reinstalls, plus silent [GitHub Releases](https://github.com/naimurhamim/SCENIX-H/releases) checks on startup with automatic Windows `Setup.exe` &amp; Android APK upgrades. |
| **JSON Backup & Desktop Productivity** | Export/restore Watchlist, Watch History, Custom Servers & Live TV state via `.json` (API keys redacted by default), navigate with `Ctrl+K` / `/` / `Ctrl+1..7`, and detect Wi-Fi/ISP switches with 1-tap **Quick Re-Scan**. |
| **Zero Bundled Secrets (BYOK)** | Works immediately with `BDIX`, keyless `Cinemeta`, and `Jikan`. Optional keys (`TMDB`, `OMDb`, `TasteDive`, `Watchmode`) are configured in **Settings** and stored locally on device only. |

---

## Download & Installation

Grab pre-built **`v1.0.7`** binaries (with **Shorebird OTA** enabled) directly from **[GitHub Releases](https://github.com/naimurhamim/SCENIX-H/releases/tag/v1.0.7)**:

| Platform | Package | Size | Quick Start |
|---|---|---|---|
| **Windows 10 / 11 (x64)** *(Recommended)* | [`SCENIX-H-v1.0.7-Setup.exe`](https://github.com/naimurhamim/SCENIX-H/releases/download/v1.0.7/SCENIX-H-v1.0.7-Setup.exe) | **27.65 MB** | Standard Windows installer with Desktop/Start Menu shortcuts, Uninstaller &amp; Shorebird OTA + seamless silent auto-updates. |
| **Windows 10 / 11 (Portable)** | [`SCENIX-H-v1.0.7-windows-x64.zip`](https://github.com/naimurhamim/SCENIX-H/releases/download/v1.0.7/SCENIX-H-v1.0.7-windows-x64.zip) | **36.55 MB** | Extract anywhere &rarr; double-click `SCENIX-H.exe` (no installation needed). |
| **Android Universal APK** *(Shorebird OTA)* | [`SCENIX-H-v1.0.7-universal.apk`](https://github.com/naimurhamim/SCENIX-H/releases/download/v1.0.7/SCENIX-H-v1.0.7-universal.apk) | **121.24 MB** | Universal APK for all Android ABIs (`arm64-v8a`, `armeabi-v7a`, `x86_64`) with Camera QR Sync &amp; Shorebird OTA support. |
| **All Releases** | [Latest Release Page](https://github.com/naimurhamim/SCENIX-H/releases/latest) | — | View full changelog and release history. |

> **Tip:** Once connected to your home/office ISP Wi-Fi, open the **Servers** tab (or click **Scan All BDIX** on Home) to index live BDIX media & TV servers reachable from your network.

---

## Optional BYOK Metadata & Discovery APIs

No keys are required to browse, search, play, or download from BDIX servers (`Cinemeta` & `Jikan` enrich automatically for free). If you want crisp `w1280` backdrops, official IMDb/critic scores, OTT streaming links, or personalized recommendations, paste your own free keys inside **Settings**:

<details>
<summary><strong>Click to expand API providers &amp; free key setup links</strong></summary>

1. **[TMDB (The Movie Database)](https://www.themoviedb.org/settings/api)** — Paste either your v3 API Key or Read Access Token (JWT). Unlocks **Trending Worldwide**, high-resolution backdrops/posters, cast metadata, and live autocomplete suggestions in Search.
2. **[OMDb API](https://www.omdbapi.com/apikey.aspx)** — Enhances official IMDb ratings and fills posters when BDIX folder names lack artwork.
3. **[TasteDive](https://tastedive.com/read/api)** — Powers the *More Like This* recommendations strip (automatically falls back to TMDB recommendations if unset or rate-limited) and highlights matches already playable `ON BDIX`.
4. **[Watchmode](https://api.watchmode.com/)** — Adds official OTT *Where to Stream* chips, release discovery, trailers, and critic scores on detail pages.

> **Privacy Guarantee:** SCENIX-H stores your keys strictly in local device `SharedPreferences` and verifies connections directly from your device. Zero keys exist anywhere in source control.

</details>

---

## Automatic Release Updater

SCENIX-H includes an end-to-end updater wired directly to [GitHub Releases](https://github.com/naimurhamim/SCENIX-H/releases):

- **Shorebird OTA Patches:** Android &amp; Windows releases (`1.0.7+7`) include Shorebird (`flutter_version: 3.41.6`) so lightweight UI &amp; Dart bugfixes ship via `shorebird patch` without downloading a full installer.
- **Hidden Background Launch Check:** Silently queries [`releases/latest`](https://api.github.com/repos/naimurhamim/SCENIX-H/releases/latest) on startup without slowing boot and compares semantic versions (`v1.0.7` vs `v1.1.0`).
- **Popup & Direct Update Navigation:** When a newer release exists (and isn't marked **Skip This Version**), the Liquid Glass **New Update Available** dialog appears; clicking **Download Update** navigates straight to **Settings &rarr; App Updates & Version** with the card highlighted.
- **In-App Streaming Download & Auto Re-Install:**
  - Tapping **Update Now** downloads the exact binary inside the app with live percentage, `MB`, speed (`MB/s`), and **Cancel** control.
  - **Windows:** Prefers `Setup.exe`, executes `/SILENT /CLOSEAPPLICATIONS`, cleanly exits to unlock running files, upgrades in place, and relaunches the new version automatically.
  - **Android:** Queries `Build.SUPPORTED_ABIS` to pick your smallest matching split APK (`arm64-v8a`, `armeabi-v7a`, `x86_64`, fallback `universal`) and opens the native `FileProvider` package installer directly.

---

## Tech Stack

| Component | Technology |
|---|---|
| **Framework & SDK** | Flutter (`3.41+`) & Dart (`^3.11.4`) |
| **State Management** | `provider` |
| **Video Engine** | `media_kit`, `media_kit_video`, `media_kit_libs_video` |
| **Typography & Icons** | `google_fonts` (`Outfit`, `Plus Jakarta Sans`, `Hind Siliguri`) & `lucide_icons_flutter` |
| **Networking, QR &amp; Platform** | `http`, native `dart:io` sockets (+ Chrome companion proxy in `tools/bdix_proxy.dart`), `qr_flutter`, `mobile_scanner`, `package_info_plus`, `url_launcher`, `file_picker`, `shared_preferences` |

---

## Build from Source

<details>
<summary><strong>Click to view local clone, test &amp; release build commands</strong></summary>

```bash
git clone https://github.com/naimurhamim/SCENIX-H.git
cd SCENIX-H
flutter pub get
```

Run static analysis and the automated unit/widget test suite:

```bash
flutter analyze --no-pub
flutter test --no-pub
```

Build native release binaries:

```bash
# Android Universal APK with Shorebird OTA
shorebird release android --artifact apk --flutter-version=3.41.6

# Windows x64 Release EXE with Shorebird OTA & Inno Setup Installer
shorebird release windows --flutter-version=3.41.6
iscc /DMyAppVersion=1.0.7 windows\installer\scenix_h_setup.iss
```

</details>

---

## Disclaimer

SCENIX-H does **not** host, store, mirror, upload, or distribute any media files. It acts purely as a client-side local network browser and media player connecting to user-reachable BDIX servers, user-supplied `.m3u` playlists, and public open-source IPTV directories. Users are responsible for complying with their local ISP terms and applicable laws.

---

## License

Released under the [MIT License](LICENSE).

## Author

**MD Naimur Rashid** — [Website](https://naimurrashid.dev/) &middot; [GitHub](https://github.com/naimurhamim) &middot; [LinkedIn](https://www.linkedin.com/in/md-naimur-rashid/)
