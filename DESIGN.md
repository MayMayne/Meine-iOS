---
name: Meine iOS
description: Calm, progressive-reveal Liquid Glass entertainment workspace for native iOS 18+.
colors:
  pastel-sky: "#8ECAE6"
  deep-cyan: "#219EBC"
  ocean-teal-filled: "#177A94"
  snow-white: "#FFFFFF"
  ivory-pearl: "#FAFCFE"
  oled-obsidian: "#000000"
  charcoal-ink: "#1E1E1E"
  frost-ink: "#F5F5F7"
  warning-amber: "#FF9500"
  midnight-slate: "#0D131A"
typography:
  display:
    fontFamily: "New York, Georgia, ui-serif, serif"
    fontSize: "2.125rem"
    fontWeight: 700
    lineHeight: 1.15
    letterSpacing: "-0.01em"
  headline:
    fontFamily: "-apple-system, BlinkMacSystemFont, SF Pro Display, sans-serif"
    fontSize: "1.25rem"
    fontWeight: 600
    lineHeight: 1.25
    letterSpacing: "-0.01em"
  title:
    fontFamily: "-apple-system, BlinkMacSystemFont, SF Pro Text, sans-serif"
    fontSize: "1.0625rem"
    fontWeight: 600
    lineHeight: 1.3
    letterSpacing: "0em"
  body:
    fontFamily: "-apple-system, BlinkMacSystemFont, SF Pro Text, sans-serif"
    fontSize: "1rem"
    fontWeight: 400
    lineHeight: 1.5
    letterSpacing: "0em"
  reading:
    fontFamily: "New York, Georgia, Palatino, serif"
    fontSize: "1.1875rem"
    fontWeight: 400
    lineHeight: 1.65
    letterSpacing: "0em"
  label:
    fontFamily: "-apple-system, BlinkMacSystemFont, SF Pro Text, sans-serif"
    fontSize: "0.75rem"
    fontWeight: 600
    lineHeight: 1.25
    letterSpacing: "0.01em"
rounded:
  chip: "9999px"
  sm: "14px"
  md: "18px"
  card: "24px"
  drawer: "28px"
spacing:
  xs: "6px"
  sm: "10px"
  md: "16px"
  lg: "20px"
  xl: "24px"
components:
  icon-button:
    backgroundColor: "{colors.ivory-pearl}"
    textColor: "{colors.charcoal-ink}"
    rounded: "{rounded.chip}"
    width: "44px"
    height: "44px"
  pill-selected:
    backgroundColor: "{colors.ocean-teal-filled}"
    textColor: "{colors.snow-white}"
    typography: "{typography.label}"
    rounded: "{rounded.chip}"
    padding: "10px 14px"
    height: "44px"
  pill-default:
    backgroundColor: "{colors.ivory-pearl}"
    textColor: "{colors.charcoal-ink}"
    typography: "{typography.label}"
    rounded: "{rounded.chip}"
    padding: "10px 14px"
    height: "44px"
  media-card:
    backgroundColor: "{colors.ivory-pearl}"
    textColor: "{colors.charcoal-ink}"
    rounded: "{rounded.card}"
    padding: "12px"
  glass-drawer:
    backgroundColor: "{colors.snow-white}"
    textColor: "{colors.charcoal-ink}"
    rounded: "{rounded.drawer}"
    padding: "20px"
  search-field:
    backgroundColor: "{colors.ivory-pearl}"
    textColor: "{colors.charcoal-ink}"
    typography: "{typography.body}"
    rounded: "{rounded.md}"
    padding: "12px 16px"
  error-banner:
    backgroundColor: "{colors.ivory-pearl}"
    textColor: "{colors.charcoal-ink}"
    typography: "{typography.label}"
    rounded: "{rounded.md}"
    padding: "10px 16px"
---

# Design System: Meine iOS

## Overview

**Creative North Star: "The Luminous Glass Sanctuary"**

Meine is a native iOS 18+ entertainment super-app uniting five distinct media environments—Text Novels, Manga/Webtoon, Lossless Audio with Dynamic Lyrics, Cinema, and Vertical 9:16 Shorts—inside one tranquil, progressively revealed workspace. Rather than confronting users with loud streaming carousels or dense toolbar labels, surfaces open quietly from an airy snow-white canvas (or any user-selected HSB tint down to pure OLED black) with calm blur-fade-rise staging (`0.48s` exponential ease-out) and floating `.ultraThinMaterial` Liquid Glass controls that appear only when invited.

Every interaction honors Apple Human Interface Guidelines and physical iOS gestures. Media artwork, prose, and film frames own the viewport edge-to-edge while deep utilities—10-band audiophile EQ, 12-color HSB tuning, 4-layer AI translation, TTS modulation, Metal manga filters, subtitles, and Danmaku—live inside contextual Liquid Glass drawers right inside each player. Global Settings stays deliberately locked to four top-level destinations so routine reading, listening, and watching remain effortless.

**Key Characteristics:**
- Icon-first chrome using SF Symbols 6 with hierarchical/palette rendering, light haptic confirmation on tap, and Liquid Glass Tooltips on long-press.
- Progressive reveal ("UI hiện dần") entrance choreography with capped stagger and automatic crossfade fallback under Reduce Motion.
- Dynamic 12-color HSB canvas engine paired with automatic WCAG Relative Luminance ink calculation (`L > 0.5` -> Charcoal Ink, `L <= 0.5` -> Frost Ink).
- Translucent `.ultraThinMaterial` Liquid Glass capsules, cards, and contextual drawers shaped with continuous `18pt–28pt` squircle corners and subtle hairline borders.
- Uncompromising error transparency via persistent, dismissible banners rendered inside both open drawers and the root shell.

## Colors

Meine balances a luminous pale-cyan identity on snow-white paper with user-customizable full-spectrum HSB backgrounds that automatically adapt ink contrast for daylight and OLED night comfort.

### Primary
- **Pastel Sky** (`#8ECAE6`): Soft atmospheric fill (`20%–32%` opacity) for icon badges, active selection halos, audio waveform meters, and subtle gradient lifts.
- **Deep Cyan** (`#219EBC`): Luminous active indicator for selected glyphs, scrub tracks on dark video stages, and translucent highlight rings.
- **Ocean Teal Filled** (`#177A94`): High-contrast filled accent (`>= 5.0:1` WCAG AA against Snow White) reserved for solid white-text pills, prominent buttons, toggles, and active navigation tint on light surfaces.

### Secondary
- **Warning Amber** (`#FF9500`): Reserved exclusively for Private Vault locks, missing Vietnamese glyph warnings on custom fonts, and persistent AI/network error banners.

### Neutral
- **Snow White** (`#FFFFFF`): Default global canvas ground for airy daylight browsing and reading.
- **Ivory Pearl** (`#FAFCFE`): Elevated surface tone paired with Snow White for subtle cards, chips, and segmented controls.
- **OLED Obsidian** (`#000000`): Pure zero-emission canvas for Cinema, Vertical Shorts, and night OLED HSB themes.
- **Midnight Slate** (`#0D131A`): Deep tinted fallback ground beneath Audio Fluid Mesh and Personal Photo backdrops when artwork is loading.
- **Charcoal Ink** (`#1E1E1E`): Primary text and glyph ink on light canvases (`L > 0.5`), with secondary text at `74%` opacity for legibility across mid-tone HSB grays.
- **Frost Ink** (`#F5F5F7`): Primary text and glyph ink on dark canvases (`L <= 0.5`) and cinema/audio overlays.

### Named Rules
**The Relative Luminance Rule.** Text and icon ink never hardcode light or dark mode independently of the active HSB canvas; every surface computes `L = 0.2126*R + 0.7152*G + 0.0722*B` and switches strictly at `L > 0.5`.

**The WCAG Filled-Chip Rule.** White text on solid accent buttons and selected filter pills always uses Ocean Teal Filled (`#177A94`) rather than lighter Deep Cyan (`#219EBC`) or Pastel Sky (`#8ECAE6`).

**The Achromatic Purity Rule.** Selecting White, Black, or Gray in the 12-color HSB matrix locks saturation to `0` so adjusting brightness yields pure neutral luminance without red hue bleed.

## Typography

**Display Font:** New York (system `.serif` fallback: Georgia)
**Body Font:** SF Pro (`-apple-system`, system `.default`)
**Label/Mono Font:** SF Pro Text with `.monospacedDigit()` for timestamps, progress percentages, EQ dB readouts, and chapter counts

**Character:** Editorial warmth meets crisp iOS utility—serif display and long-form novel typography create book-like serenity, while SF Pro with tabular numerals keeps media scrubbing, EQ bands, and metadata calm and scannable.

### Hierarchy
- **Display** (`700`, `34pt` / Dynamic `.largeTitle`, `1.15` line-height): Native collapsing navigation bar titles (`Meine`, `Thư viện`, `Tiến trình`, `Cài đặt`) and full-screen dynamic lyrics focus.
- **Headline** (`600`, `20pt` / `.title3`–`.headline`, `1.25` line-height): Drawer titles, source headers, and section landmarks.
- **Title** (`600`, `17pt` / `.subheadline`–`.headline`, `1.3` line-height): Card titles, queue rows, and chapter list headings.
- **Body** (`400`, `16pt` / `.body`, `1.5` line-height): Settings rows, forms, and inline guidance; novel prose defaults to `19pt` scalable from `14pt–30pt` with `720pt` maximum measure (`~65–72ch`) on iPad.
- **Label** (`600`, `12pt` / `.caption`–`.caption2`, `1.25` line-height): Category pills, format badges, ratings, and monospaced playback timecodes. All UI typography honors iOS Dynamic Type with an `11pt` floor.

### Named Rules
**The Tabular Timecode Rule.** Every changing numeric readout—video/audio timecodes, sleep countdowns, EQ frequency gains, and reading percentages—uses `.monospacedDigit()` so digits never jitter horizontally during playback.

**The Dynamic Type Floor Rule.** Never declare fixed sub-11pt point sizes (`9pt` or `10pt`); badges and metadata scale natively via `.caption2` and `UIFontMetrics`.

## Layout

Meine uses a 4-tab native iOS `TabView` (`Home`, `Vault`, `Recents`, `Settings`) with native collapsing large navigation titles and horizontal `20pt` screen margins (`16pt` inside floating player bars).

- **Responsive Grids**: Compact iPhone uses a 2-column `LazyVGrid` (`14pt` spacing) and `292pt`-wide SDUI hero cards; iPad (`.regular` horizontal size class) expands automatically to 3–4 columns, `380pt` hero cards, centered `720pt` novel columns, and true dual-page manga spreads (`viewportWidth >= 700pt`).
- **Landscape Media Adaptivity**: `AudioPlayerView` switches to a balanced 2-column horizontal layout (vinyl + transport on left, flowing lyrics/queue on right) when `width > height`; `CinemaPlayerView` condenses its portrait top bar to 4 spacious controls and reveals AirPlay, PiP, and rotation lock in the wide/landscape bar and in-context drawer.
- **Edge Deadzones & Safe Areas**: Full-bleed readers (`MangaReaderView`, `ShortsFeedView`, `CinemaPlayerView`) measure real `safeAreaInsets` before extending content edge-to-edge, protecting Dynamic Island and the home indicator. Touch gesture handlers inset `24pt` left/right deadzones and apply a `>60°` (`|ΔY| > |ΔX| * 1.732`) vertical swipe lock so iOS Interactive Pop Back and Control Center never conflict with playback gestures.
- **Floating Mini-Bar Clearance**: When background audio is active, scrollable root feeds add bottom clearance (`96pt`) so the floating Now Playing Liquid Glass capsule never obscures the last card or row.

## Elevation & Depth

Meine relies on translucent material layering (`.ultraThinMaterial`) and ultra-fine `0.75pt` hairline borders rather than heavy drop shadows. At rest on light surfaces, cards sit gently above Snow White via Ivory Pearl tonal separation and a crisp hairline ring; elevated floating bars (Now Playing Mini-Bar, HUD toasts, persistent error banners, scrub preview pills) add a soft ambient shadow so they remain legible over vibrant artwork and video frames.

### Shadow Vocabulary
- **Floating Capsule Shadow** (`box-shadow: 0 6px 14px rgba(0, 0, 0, 0.12)`): Applied to floating Now Playing mini-bars, persistent error banners, and root HUD toasts.
- **Hero Ambient Glow** (`box-shadow: 0 8px 14px rgba(23, 122, 148, 0.16)`): Soft cyan-tinted grounding beneath SDUI Hero carousel cards.
- **Vinyl Stage Depth** (`box-shadow: 0 12px 22px rgba(0, 0, 0, 0.28)`): Subtle physical separation beneath the rotating album vinyl disc on dark/Fluid Mesh audio backdrops.

### Named Rules
**The Material-First Depth Rule.** Convey hierarchy first through `.ultraThinMaterial` translucency and `0.75pt` hairline strokes (`10%` dark ink / `16%` light ink); reserve drop shadows strictly for floating chrome above scrolling content or dark media stages.

## Shapes

All non-circular containers use Apple continuous squircle corners (`.continuous`) in a disciplined progression:

- **Inner Media & Icon Tiles** (`14px`–`18px` radius): Compact icon badges (`12pt–14pt`), search fields (`20pt`), and nested card thumbnails (`20pt`).
- **Cards & Containers** (`24px` radius): `MediaCard`, `SDUIParallaxBanner`, and `SDUIBlock.glassCard` surfaces.
- **Hero & Contextual Drawers** (`28px` radius): `SDUIHero` cards and all `.contextualDrawer` sheet detents (`.presentationCornerRadius(28)`).
- **Full Capsules & Circles** (`9999px`): Floating chrome toolbars, `IconButton` hit bounds, filter pills, scrub preview pills, Now Playing mini-bar, vinyl disc, and primary `56pt–64pt` circular Play/Pause controls.

## Components

### Buttons (`IconButton` & Prominent Actions)
Tactile, icon-first, and effortlessly discoverable via long-press tooltips.
- **Shape:** Full circle / capsule (`9999px`) with guaranteed `44×44pt` minimum hit target (`contentShape(Rectangle())`).
- **Default IconButton:** SF Symbols 6 (`.title3.weight(.semibold)`), `.hierarchical` rendering at rest, `.palette` in Deep Cyan / Ocean Teal when active, subtle `0.90` press scale (`0.14s easeOut`), light haptic on tap, and a `.ultraThinMaterial` popover tooltip on `0.42s` long-press (suppressing accidental tap-on-release).
- **Primary Prominent Button:** Ocean Teal Filled (`#177A94`) background with Snow White (`#FFFFFF`) text, `44pt` minimum height, and `18pt` or capsule corners.

### Chips (Segmented Category & Filter Pills)
Crisp, scannable filter pills that snap quickly between media domains.
- **Style:** Capsule (`9999px`), `10px 14px` padding, `44pt` minimum height.
- **States:** Selected pills fill with Ocean Teal Filled (`#177A94`) and Snow White text (`600` weight); unselected pills sit on Ivory Pearl (`#FAFCFE`) with a `0.75pt` hairline border and Charcoal Ink text (`500` weight).

### Cards (`MediaCard` & `SDUIHero`)
Artwork-forward containers with progressive reveal and embedded playback telemetry.
- **Corner Style:** `24pt` continuous outer card (`12pt` internal padding) nesting a `20pt` cover frame; `SDUIHero` uses `28pt`.
- **Background & Media:** Deterministic 4-color gradient underlay paired with disk-cached artwork (`CachedCoverImage` backed by `LRUDiskCache`), `caption2` format & rating pills on `45%` dark scrims, and a `3.5pt` bottom progress bar when resume history exists.
- **Border:** `0.75pt` adaptive hairline border; zero heavy card drop shadow at rest.

### Inputs & Search Bar
Calm glass fields that disclose on demand without cluttering the initial viewport.
- **Style:** `.ultraThinMaterial` container (`20pt` radius, `0.75pt` hairline border, `12px 16px` padding), leading search glyph, and a `44×44pt` clear button when non-empty.

### Navigation (4-Tab Bar & Collapsing Large Titles)
Native iOS navigation anchoring all four top-level workspaces consistently.
- **Style:** Native iOS `TabView` with 4 SF Symbol tabs (`square.grid.2x2`, `books.vertical`, `play.circle`, `gearshape`) carrying VoiceOver labels directly on each tab icon; all 4 root screens use native `.navigationTitle` (`.large`) with top-right `IconButton` actions. Settings uses native `.listStyle(.insetGrouped)` restricted strictly to 4 rows.
- **Back Navigation:** Every full-bleed reader and player installs `.enableInteractivePopBack()` so iOS's native left-edge swipe back remains responsive even when the navigation bar is hidden.

### Contextual Drawers & Error Transparency (`DrawerChrome`)
In-context `.ultraThinMaterial` sheets (`[.medium, .large]`, `28pt` radius) holding every media-specific control.
- **Behavior:** Mirrors `app.persistentErrorBanner` and `app.hudMessage` inside the drawer's top chrome so AI 429/401/Localhost errors are always visible and user-dismissible even while the translation or TTS drawer is open.

### Signature Component: 12-Color HSB Matrix & 120Hz Fluid Mesh Backdrop
Signature personalization engine pairing a 6×2 swatch grid (`44×44pt` hit areas) + independent Saturation and Brightness sliders (with live Relative Luminance `L` indicator) alongside a GPU Metal `meineFluidMesh` shader driven by a scoped ProMotion `TimelineView` that extracts 4 dominant colors from album artwork and pauses automatically when playback pauses or Reduce Motion is enabled.

## Do's and Don'ts

### Do:
- **Do** enforce a `44×44pt` minimum touch target on every button, chip, trash icon, EQ slider band, and scrub bar across all screens and drawers.
- **Do** compute foreground ink via `RelativeLuminance.ink(for:)` so every HSB background maintains crisp contrast in daylight and OLED night modes.
- **Do** place deep media settings inside `.contextualDrawer` sheets within each player/reader and keep global Settings strictly to its 4 top-level rows.
- **Do** surface critical AI Gateway, archive, or vault errors via `app.showError(_:)` persistent banners visible inside open sheets as well as the root shell.
- **Do** honor `accessibilityReduceMotion` by converting blur-rise reveals, parallax offsets, Danmaku flight, and Fluid Mesh shaders into calm static or crossfade states.
- **Do** preserve `24pt` left/right edge deadzones and `.enableInteractivePopBack()` on full-bleed readers and video players.

### Don't:
- **Don't** place white text on Pastel Sky (`#8ECAE6`) or light Deep Cyan (`#219EBC`) pills; always use Ocean Teal Filled (`#177A94`).
- **Don't** wrap an entire player screen in a 60fps/120fps `TimelineView`; isolate animation clocks strictly to the Metal backdrop layer.
- **Don't** add a 5th top-level row to global Settings or hide Theme/HSB inside Cache settings.
- **Don't** silently switch AI providers on HTTP 429, 401/403, or unreachable LAN localhost—halt immediately and show the exact HTTP error.
- **Don't** use sub-11pt fixed font sizes (`9pt`/`10pt`) or uncached `AsyncImage` inside scrolling media grids.
