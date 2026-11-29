---
version: 1
slug: "meine-app-shell-swift"
primary_target: "Meine/App/Shell.swift"
related_targets: ["Meine/Design/DesignSystem.swift","Meine/Novel/NovelReaderView.swift","Meine/Manga/MangaReaderView.swift","Meine/Audio/AudioPlayerView.swift","Meine/Cinema/CinemaPlayerView.swift","Meine/Shorts/ShortsFeedView.swift","Meine/Settings/SettingsViews.swift"]
---

# Surface Brief: Meine iOS App Shell & Media Engines

- **Scope**: Native iOS 18+ app (`Meine/App/Shell.swift`, `Meine/Design/DesignSystem.swift`, `Meine/Novel/`, `Meine/Manga/`, `Meine/Audio/`, `Meine/Cinema/`, `Meine/Shorts/`, `Meine/Settings/`).
- **Visitor Mode**: Operate (Home, Vault, Recents, Settings, In-Context Drawers) + Read (Novel & Manga readers) + Experience (Audio Dynamic Lyrics, Cinema, Vertical Shorts).
- **Audience & Job**: Curate decentralized sources/local media and seamlessly read, listen, and watch with zero friction across daylight and OLED night scenes.
- **Constraints**: Apple HIG native SwiftUI/UIKit conformance; 44×44pt minimum touch targets; 24pt edge deadzones; strictly 4 top-level Settings items; zero redundant chrome labels; automatic Relative Luminance ink contrast; Reduce Motion crossfade fallback.

## Direction contract

THESIS: Meine v2 turns a multi-domain entertainment super-app into a calm, progressive-reveal Liquid Glass workspace ("UI hiện dần") where media artwork and prose emerge softly from an airy snow-white or user-tinted HSB canvas, refusing cluttered streaming dashboards, text-heavy toolbars, and deep nested settings trees.

OWN-WORLD: Snow White (`#FFFFFF`) and Ivory Pearl (`#FAFCFE`) default ground dynamically transformable via the 12-color HSB matrix with automatic WCAG Relative Luminance ink (`#1E1E1E` / `#F5F5F7`); Pastel Sky Blue (`#8ECAE6`) primary accent and Deep Cyan (`#219EBC`) active state; `.ultraThinMaterial` Liquid Glass pills and contextual drawers with 18pt–28pt continuous corners; SF Symbols 6 hierarchical/palette icons with tactile light haptics and spring Liquid Glass Tooltips on long-press; progressive blur-fade-rise entrance (`0.48s` exponential ease-out, capped stagger, crossfade under Reduce Motion).

STORY: Opening Meine feels immediately tranquil and clear: the user sees their active sources, progressive resume strip, and SDUI home layout unfold smoothly; tapping any item enters a dedicated full-bleed reader or player where every deep tool (EQ, Fluid Mesh, 4-layer AI Translation, TTS, Metal Smart Invert, Auto-Crop, Subtitles, Danmaku, Episode Grid) slides up in-context on demand without ever leaving the media.

FIRST VIEWPORT: Top-level 4-tab native iOS TabView (`square.grid.2x2`, `books.vertical`, `play.circle`, `gearshape`) with Home opening directly onto an uncluttered title bar, floating glass quick-search & source-add/theme pills, a compact progressive "Tiếp tục" resume ribbon when progress exists, and the active source's SDUI hero carousel, segmented category pills, and responsive media cards with subtle progress bars and format badges.

FORM: Native iOS Icon-First Liquid Glass Workspace with Progressive Disclosure & Staggered Blur-Fade Reveal; seed: none (pinned) — pinned by Meine.txt ("Nguyên tắc Icon-First & Zero-Redundant-Text", "Xanh biển pastel #8ECAE6", "Cyan sâu #219EBC", "Trắng tuyết #FFFFFF phối hợp Trắng ngọc trai ngà #FAFCFE", ".ultraThinMaterial với góc bo tròn 18pt - 28pt", "Ma trận 12 màu cơ bản & HSB", "In-Context Controls") and user prompt ("dạng này ui hiện dần này ai.xyris.space").

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
