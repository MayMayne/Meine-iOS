# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users

Vietnamese and multilingual iOS readers, manga enthusiasts, audiophiles, and film/short-drama viewers who curate their own media (local files, ZIP/CBZ/EPUB archives, public Google Drive folders, JSON meta-sources, and BYOK/Localhost AI endpoints) on iPhone and iPad without centralized accounts or cloud tracking.

## Product Purpose

Meine is a unified, decentralized native iOS 18+ entertainment super-app covering five media domains—Text Novels, Manga/Webtoon, Lossless Music & Dynamic Lyrics, Cinema/Short Films, and Vertical 9:16 Shorts—with a universal progress engine, user-imported JSON/YAML meta-sources with Server-Driven UI (SDUI), local archive streaming, and transparent Bring-Your-Own-Key (BYOK) / LAN Localhost AI translation and TTS.

## Positioning

- **Icon-First & Zero-Redundant-Text**: Controls communicate via standardized SF Symbols 6 with hierarchical/palette rendering, light haptic feedback on every valid tap, and a Liquid Glass Tooltip on long-press.
- **In-Context Controls**: Deep media controls live in contextual Liquid Glass drawers right inside each reader/player; global Settings strictly contains only 4 items (Sources, Universal AI Gateway, Cache Quota & Background Translation Switch, and Encrypted `.meinebackup` Export/Restore).
- **Zero-Extraction & Zero-Lock-in**: Streams ZIP/CBZ/EPUB entries directly from disk without unpacking (<60 MB RAM), plays Google Drive public folders without expiring 60-minute OAuth tokens, and uses hybrid Apple VideoToolbox + VLCKit/FFmpeg decoding for universal format coverage.
- **Strict AI Error Transparency**: Never silently falls back to another AI provider on HTTP 429, HTTP 401, or unreachable localhost; halts immediately and surfaces exact error details.

## Operating Context

- Primary devices: iPhone (portrait and landscape, including Dynamic Island & safe areas) and iPad (adaptive multi-column grids and dual-page manga spreads).
- Reading and watching environments span bright daylight, dim indoor light, and pitch-black OLED night sessions—served by the 12-color base matrix + independent Saturation/Brightness (HSB) sliders with automatic WCAG Relative Luminance ink switching (`L > 0.5` -> `#1E1E1E`, `L <= 0.5` -> `#F5F5F7`).
- Distributed as an unsigned `.ipa` built via GitHub Actions (`macos-latest`) for sideloading (TrollStore, SideStore, AltStore, Sideloadly).

## Capabilities and Constraints

- **Deployment target**: iOS 18.0+, SwiftUI + UIKit/CoreText/TextKit 2/Metal/AVFoundation/AVAudioEngine/CryptoKit/LocalAuthentication/Compression/Translation + `VLCKitSPM` (4.0.0-alpha.21) for extended FFmpeg/libvlc video & lossless audio decoding.
- **Edge Deadzones & Directional Swipe Lock**: 24 pt left/right safe margins protect iOS Interactive Pop Back and Control Center; brightness/volume swipes activate only inside `[24pt, 0.35W]` and `[0.65W, W-24pt]` with `|ΔY| > |ΔX| * 1.732` (>60°).
- **Universal Progress Engine**: Periodic 5.0 s autosave + immediate flush on exit/background/switch; ≥90% marks cinema/shorts complete and restarts at 00:00 next launch; >10 s resumes with a 2 s glass toast `"Đã tiếp tục phát từ [MM:SS]"`.
- **Single-Player Shorts Pool**: Strictly 1 `AVPlayer` active slot + 2 MB disk range preloading for adjacent items so memory stays low while swiping starts immediately.
- **Decentralized Privacy**: Private sources and Private playlists/albums/reading lists are protected by PBKDF2-SHA256 / AES-GCM-256 + Keychain + Face ID / Touch ID; Public playlists share via Meine JSON schema and QR codes.

## Brand Commitments

- Name: **Meine** (`app.meine.ios`), Vietnamese-first UX copy where text is required (titles, tooltips, errors, settings).
- Default palette pinned by specification (`Meine.txt`): Primary Pastel Sky Blue (`#8ECAE6`), Active Deep Cyan (`#219EBC`), Snow White (`#FFFFFF`) & Ivory Pearl (`#FAFCFE`) ground, `.ultraThinMaterial` Liquid Glass with soft `18pt–28pt` corners.
- Progressive Reveal ("UI hiện dần") interaction feel: quiet initial entry with calm blur-fade-rise staging, progressive disclosure of controls on demand, and full Reduce Motion respect.

## Evidence on Hand

- Specification: `Meine.txt` (complete 11-part specification).
- Existing v1 codebase in `Meine/`, `MeineTests/`, `scripts/gen_xcodeproj.py`, and `.github/workflows/build-unsigned-ipa.yml`.
- Bundled offline demonstration source (**Meine**) with sample Vietnamese novel (2 chapters), procedurally illustrated 8-page manga, synthesized lossless preview audio with synced LRC/TTML lyrics, cinema sample with VTT subtitles, short film, and 3-episode shorts series.

## Product Principles

1. **Content leads, chrome recedes**: Reading, listening, and watching own the viewport; controls reveal progressively only when invited.
2. **Icons speak, tooltips clarify**: Standardized SF Symbols 6 carry every action, backed by haptic confirmation and long-press Liquid Glass Tooltips.
3. **Honor hardware and system gestures**: Never break edge-swipe Back, Dynamic Island safe areas, Dynamic Type, VoiceOver, Reduce Motion, or battery/RAM budgets.
4. **In-context power, minimal settings**: Every media tweak stays inside its player drawer; global Settings stays locked to 4 essentials.
5. **Radical honesty on failures**: AI errors, missing streams, invalid archives, and locked vaults report clear, actionable Vietnamese status—never silent fallbacks.

## Accessibility & Inclusion

- Minimum 44×44 pt touch targets on every interactive control across all screens and drawers.
- Full VoiceOver labels, values, and hints on icon-only buttons, sliders, and media cards.
- Dynamic Type support on all UI text; customizable reading size and uploaded `.ttf`/`.otf` fonts (with Vietnamese diacritic coverage checks) for novels and lyrics.
- Automatic Relative Luminance contrast ink on any user-chosen HSB background; Reduce Motion converts blur/translate reveals into crisp crossfades.
