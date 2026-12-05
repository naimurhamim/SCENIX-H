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
      <img src="https://img.shields.io/badge/Download-Android%20APK-E50914?style=for-the-badge&logo=android&logoColor=white" alt="Download Android APK" />
    </a>
    &nbsp;
    <a href="https://github.com/naimurhamim/SCENIX-H/releases/latest">
      <img src="https://img.shields.io/badge/Download-Windows%20x64%20ZIP-0F172A?style=for-the-badge&logo=windows&logoColor=white" alt="Download Windows x64 ZIP" />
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
| **MX-Style Player & Downloads** | Native `media_kit` playback with dual-audio switching, 200% software boost, vertical swipe brightness/volume, double-tap seek, playback speed/aspect cycling, OpenSubtitles auto-fetch (`বাংলা`, `English`, `Hindi`), external launchers (`VLC`, `MPV`, `PotPlayer`, `MX Player`), and fast local downloads. |
| **Apple Liquid Glass & Bilingual UI** | System-synced **Black+Crimson** (Dark) & **White+Crimson** (Light) themes, specular cut-glass bevel rims, tactile spring press rebound, desktop cursor spotlight, sliding nav capsule, and **English / বাংলা** UI switcher. |
| **Automatic GitHub Release Updater** | Silently checks [GitHub Releases](https://github.com/naimurhamim/SCENIX-H/releases) on startup, compares semantic versions, pops up release notes when a newer build ships, and opens the direct `.apk` or Windows `.zip` download for your OS. |
| **Zero Bundled Secrets (BYOK)** | Works immediately with `BDIX`, keyless `Cinemeta`, and `Jikan`. Optional keys (`TMDB`, `OMDb`, `TasteDive`, `Watchmode`) are configured in **Settings** and stored locally on device only. |

---

## Download & Installation

Grab the latest pre-built binaries directly from **[GitHub Releases](https://github.com/naimurhamim/SCENIX-H/releases/latest)**:

| Platform | Package | Quick Start |
|---|---|---|
| **Android** (`arm64` / universal) | [`SCENIX-H-v1.0.0-android.apk`](https://github.com/naimurhamim/SCENIX-H/releases/download/v1.0.0/SCENIX-H-v1.0.0-android.apk) | Download APK &rarr; allow *Install unknown apps* if prompted &rarr; open **SCENIX-H**. |
| **Windows 10 / 11 (x64)** | [`SCENIX-H-v1.0.0-windows-x64.zip`](https://github.com/naimurhamim/SCENIX-H/releases/download/v1.0.0/SCENIX-H-v1.0.0-windows-x64.zip) | Extract the ZIP anywhere &rarr; double-click `SCENIX-H.exe` (no installer required). |
| **All Releases** | [Latest Release Page](https://github.com/naimurhamim/SCENIX-H/releases/latest) | View full changelog, checksums, and release history. |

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

SCENIX-H keeps itself up to date against [GitHub Releases](https://github.com/naimurhamim/SCENIX-H/releases):

- **On Startup:** Silently fetches [`releases/latest`](https://api.github.com/repos/naimurhamim/SCENIX-H/releases/latest) and compares semantic versions (e.g., `v1.0.0` vs `v1.1.0`) without slowing down app boot.
- **Launch Update Popup & Badge:** Whenever a newer version is published, an interactive Liquid Glass **New Update Available** dialog automatically opens showing `current -> latest` versions, parsed Release Notes, binary file size, and a **Download Update** button (selecting `.apk` on Android and `-windows-x64.zip` / `.exe` on Windows), while placing a Crimson **`NEW`** badge on the Settings button if you choose **Later**.
- **Manual Check:** Trigger a live check anytime from **Settings &rarr; App Updates & Version &rarr; Check for Updates**.

---

## Tech Stack

| Component | Technology |
|---|---|
| **Framework & SDK** | Flutter (`3.41+`) & Dart (`^3.11.4`) |
| **State Management** | `provider` |
| **Video Engine** | `media_kit`, `media_kit_video`, `media_kit_libs_video` |
| **Typography & Icons** | `google_fonts` (`Outfit`, `Plus Jakarta Sans`, `Hind Siliguri`) & `lucide_icons_flutter` |
| **Networking & Platform** | `http`, native `dart:io` sockets (+ Chrome companion proxy in `tools/bdix_proxy.dart`), `package_info_plus`, `url_launcher`, `file_picker`, `shared_preferences` |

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
# Android Release APK
flutter build apk --release

# Windows x64 Release EXE (launch anytime via Launch_SCENIX-H.bat)
flutter build windows --release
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
