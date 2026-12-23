import Foundation
import SwiftUI

// MARK: - Domain Taxonomy Detector & Auto-Healing Layout Resolver (Meine v5.41)

enum SourceDomainDetector {
    /// Deterministically classifies any bundled, repo-installed, or user-imported `SourceManifest` into one of 9 visual domains in O(U + min(C, 24)).
    /// When `activeUpstreams` is provided (e.g. currently selected site chip(s) or SFW-filtered upstreams in Home), mixed catalogs like `meine.catalog.audio`
    /// dynamically switch between `.music` (Music Widgets + Charts) and `.spokenAudio` (Spoken-Word Audio Player) without hidden 18+ or sibling upstreams hijacking the layout.
    static func detect(
        source: SourceManifest,
        sampleWorks: [CatalogWork] = [],
        activeUpstreams: [UpstreamDescriptor]? = nil
    ) -> SourceDomainProfile {
        let sid = source.id.rawValue.lowercased()
        let sName = source.name.lowercased()
        let ups = activeUpstreams ?? source.upstreams

        func isSpokenAudioUpstream(_ up: UpstreamDescriptor) -> Bool {
            if up.config["defaultAudioMode"]?.string?.lowercased() == "spokenword" { return true }
            if up.kind == .podcastRSS { return true }
            let pType = (up.config["pluginType"]?.string ?? "").lowercased()
            if ["audio", "audiobook", "podcast", "radio", "asmr"].contains(pType) { return true }
            if up.kind == .hentaiPark {
                let hpType = (up.config["type"]?.string ?? "").lowercased()
                let hpCat = (up.config["category"]?.string ?? "").lowercased()
                if hpType == "voice" || hpCat == "asmr" || hpCat == "voice" { return true }
            }
            return false
        }

        // 1) Explicit Spoken-Word Audio (`Meine Truyện Audio & ASMR`)
        if sid == "meine.audio.bundle"
            || source.defaultAudioMode?.lowercased() == "spokenword"
            || (!ups.isEmpty && ups.allSatisfy(isSpokenAudioUpstream)) {
            return .spokenAudio
        }

        // 2) Explicit Vax / Meine canonical & unified catalog IDs (note: `meine.catalog.audio` intentionally falls through to Step 3!)
        if sid == "vax.meine.video_clips" || sid.contains("video_clips") || sid.contains("vbook_clips") {
            return .videoClips
        }
        if sid == "vax.meine.short" || sid == "meine.catalog.short" || sid.contains("vbook_short") {
            return .shorts
        }
        if sid == "vax.meine.anime" || sid == "meine.catalog.anime" || sid.contains(".anime") {
            return .anime
        }
        if sid == "vax.meine.tv" || sid == "meine.catalog.iptv" || sid.hasPrefix("iptv.") || sid.hasPrefix("xtream.") {
            return .liveTV
        }
        if sid == "vax.meine.novel" || sid == "meine.catalog.novel" || sid.contains("vbook_novel") {
            return .novel
        }
        if sid == "meine.music.bundle" || sid.contains("audius") {
            return .music
        }
        if sid.contains("keiyoushi") || sid.contains("mihon") || sid.contains("manga") || sid.contains("vbook_comic") {
            return .manga
        }
        if sid == "vax.meine.movie" || sid == "meine.catalog.movie" || sid.contains("kkphim") || sid.contains("vbook_movie") {
            return .cinema
        }

        // 3) Upstream descriptor inspection (scoped to `activeUpstreams` when supplied)
        if !ups.isEmpty {
            if ups.contains(where: { $0.kind == .iptvM3U || $0.kind == .xtreamCodes }) {
                return .liveTV
            }
            let musicCount = ups.filter {
                $0.kind == .meineMusic && MeineMusicUpstreamEngine.role(for: $0.config).canBrowseOrSearchAudio
            }.count
            let spokenCount = ups.filter(isSpokenAudioUpstream).count
            if musicCount > 0 && musicCount >= spokenCount {
                return .music
            }
            if spokenCount > 0 && spokenCount > musicCount {
                return .spokenAudio
            }
            if ups.allSatisfy({ $0.kind == .meineMusic }) {
                return .music
            }
            if ups.contains(where: {
                let cat = ($0.config["category"]?.string ?? "").lowercased()
                let pType = ($0.config["pluginType"]?.string ?? "").lowercased()
                return cat == "video_clips" || pType == "video_clip" || pType == "clip" || pType == "livestream"
            }) {
                return .videoClips
            }
            if ups.contains(where: {
                let cat = ($0.config["category"]?.string ?? "").lowercased()
                let pType = ($0.config["pluginType"]?.string ?? "").lowercased()
                let dKind = ($0.config["defaultKind"]?.string ?? "").lowercased()
                return cat == "short" || cat == "shortvideo" || cat == "aidrama" || dKind == "shorts" || pType == "short"
            }) {
                return .shorts
            }
            if ups.contains(where: {
                let cat = ($0.config["category"]?.string ?? "").lowercased()
                return cat == "anime" || $0.config["isAnime"]?.bool == true
            }) {
                return .anime
            }
            if ups.contains(where: {
                ($0.kind == .wpManga || $0.kind == .mangadex || $0.kind == .cuutruyen || $0.kind == .otruyen || $0.kind == .suwayomi)
                    && $0.config["isAnime"]?.bool != true
                    && $0.config["defaultKind"]?.string != "cinema"
            }) || ups.contains(where: {
                let pType = ($0.config["pluginType"]?.string ?? "").lowercased()
                let dKind = ($0.config["defaultKind"]?.string ?? "").lowercased()
                return pType == "comic" || pType == "manga" || dKind == "manga"
            }) {
                return .manga
            }
            if ups.contains(where: {
                let cat = ($0.config["category"]?.string ?? "").lowercased()
                let pType = ($0.config["pluginType"]?.string ?? "").lowercased()
                let dKind = ($0.config["defaultKind"]?.string ?? "").lowercased()
                return cat == "novel" || pType.contains("novel") || dKind == "novel" || $0.kind == .opds
            }) {
                return .novel
            }
        }

        // 4) Sampled works majority fallback (local folders, Cloud Drives, custom REST/JSON sources)
        let probe = sampleWorks.isEmpty ? source.catalog.prefix(24).map(\.kind) : sampleWorks.prefix(24).map(\.kind)
        if !probe.isEmpty {
            let liveCount = (sampleWorks.isEmpty ? Array(source.catalog.prefix(24)) : sampleWorks.prefix(24).map(\.primaryItem))
                .filter(\.isLiveChannel).count
            if liveCount * 2 >= probe.count { return .liveTV }

            var counts: [MediaKind: Int] = [:]
            for k in probe { counts[k, default: 0] += 1 }
            if let dominant = counts.max(by: { $0.value < $1.value })?.key {
                switch dominant {
                case .manga: return .manga
                case .novel: return .novel
                case .shorts: return .shorts
                case .music:
                    if sName.contains("audio") || sName.contains("radio") || sName.contains("podcast") || sName.contains("sách nói") {
                        return .spokenAudio
                    }
                    return .music
                case .shortFilm:
                    return .videoClips
                case .cinema:
                    if sName.contains("anime") || sName.contains("donghua") || sName.contains("hoạt hình") {
                        return .anime
                    }
                    if sName.contains("clip") || sName.contains("stream") {
                        return .videoClips
                    }
                    return .cinema
                }
            }
        }

        if sName.contains("anime") || sName.contains("hoạt hình") || sName.contains("hoat hinh") { return .anime }
        if sName.contains("truyện tranh") || sName.contains("manga") || sName.contains("comic") { return .manga }
        if sName.contains("tiểu thuyết") || sName.contains("truyện chữ") || sName.contains("novel") { return .novel }
        if sName.contains("audio") || sName.contains("sách nói") || sName.contains("radio") { return .spokenAudio }
        if sName.contains("nhạc") || sName.contains("music") { return .music }
        if sName.contains("tv") || sName.contains("truyền hình") || sName.contains("iptv") { return .liveTV }
        if sName.contains("short") || sName.contains("phim ngắn") { return .shorts }
        if sName.contains("clip") { return .videoClips }
        return .cinema
    }

    /// Resolves the active `SourceDomainProfile` taking `SourceDesignTheme.layoutPreset` into account,
    /// while auto-healing legacy v5.39/v5.40 sources (`design?.layoutPreset == nil`) to `.autoDomain`.
    static func effectiveVisualProfile(
        for source: SourceManifest,
        sampleWorks: [CatalogWork] = [],
        activeUpstreams: [UpstreamDescriptor]? = nil
    ) -> (profile: SourceDomainProfile, isMinimalPure: Bool) {
        let detected = detect(source: source, sampleWorks: sampleWorks, activeUpstreams: activeUpstreams)
        guard let preset = source.design?.layoutPreset else {
            // Auto-heal all existing sources without an explicit `layoutPreset` to their authentic domain world!
            return (detected, false)
        }
        switch preset {
        case .autoDomain:
            return (detected, false)
        case .cinemaMagazine:
            return (detected == .anime ? .anime : .cinema, false)
        case .bookshelf3Col:
            return (detected == .novel ? .novel : .manga, false)
        case .chartRanking:
            return (detected == .spokenAudio ? .spokenAudio : .music, false)
        case .widescreen16x9:
            return (detected == .liveTV ? .liveTV : .videoClips, false)
        case .minimalPure:
            return (detected, true)
        }
    }

    static func defaultSections(for profile: SourceDomainProfile) -> [SourceSectionConfig] {
        switch profile {
        case .cinema, .anime:
            return [
                SourceSectionConfig(kind: .continueRail, isEnabled: true),
                SourceSectionConfig(kind: .spotlightHero, isEnabled: true),
                SourceSectionConfig(kind: .topRanking, isEnabled: true),
                SourceSectionConfig(kind: .freshUpdates, isEnabled: true),
                SourceSectionConfig(kind: .mainCollection, isEnabled: true)
            ]
        case .manga:
            return [
                SourceSectionConfig(kind: .continueRail, isEnabled: true),
                SourceSectionConfig(kind: .spotlightHero, isEnabled: true),
                SourceSectionConfig(kind: .freshUpdates, isEnabled: true),
                SourceSectionConfig(kind: .topRanking, isEnabled: false),
                SourceSectionConfig(kind: .mainCollection, isEnabled: true)
            ]
        case .novel:
            return [
                SourceSectionConfig(kind: .continueRail, isEnabled: true),
                SourceSectionConfig(kind: .spotlightHero, isEnabled: true),
                SourceSectionConfig(kind: .topRanking, isEnabled: true),
                SourceSectionConfig(kind: .freshUpdates, isEnabled: false),
                SourceSectionConfig(kind: .mainCollection, isEnabled: true)
            ]
        case .spokenAudio:
            return [
                SourceSectionConfig(kind: .continueRail, isEnabled: true),
                SourceSectionConfig(kind: .spotlightHero, isEnabled: true),
                SourceSectionConfig(kind: .freshUpdates, isEnabled: true),
                SourceSectionConfig(kind: .topRanking, isEnabled: false),
                SourceSectionConfig(kind: .mainCollection, isEnabled: true)
            ]
        case .music:
            return [
                SourceSectionConfig(kind: .continueRail, isEnabled: true),
                SourceSectionConfig(kind: .spotlightHero, isEnabled: true),
                SourceSectionConfig(kind: .topRanking, isEnabled: true),
                SourceSectionConfig(kind: .freshUpdates, isEnabled: false),
                SourceSectionConfig(kind: .mainCollection, isEnabled: true)
            ]
        case .videoClips, .liveTV, .shorts:
            return [
                SourceSectionConfig(kind: .continueRail, isEnabled: true),
                SourceSectionConfig(kind: .spotlightHero, isEnabled: true),
                SourceSectionConfig(kind: .topRanking, isEnabled: false),
                SourceSectionConfig(kind: .freshUpdates, isEnabled: false),
                SourceSectionConfig(kind: .mainCollection, isEnabled: true)
            ]
        }
    }

    static func normalizedSections(from custom: [SourceSectionConfig]?, profile: SourceDomainProfile) -> [SourceSectionConfig] {
        let defaults = defaultSections(for: profile)
        guard let custom, !custom.isEmpty else { return defaults }
        var out: [SourceSectionConfig] = []
        var seen = Set<SourceSectionKind>()
        for var sec in custom where seen.insert(sec.kind).inserted {
            if sec.kind == .mainCollection { sec.isEnabled = true }
            out.append(sec)
        }
        for def in defaults where seen.insert(def.kind).inserted {
            out.append(def)
        }
        return out
    }

    static func localizedHeading(for kind: SourceSectionKind, profile: SourceDomainProfile, customTitle: String?) -> String {
        if let c = customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty {
            return c
        }
        switch kind {
        case .continueRail:
            return "Tiếp tục"
        case .spotlightHero:
            switch profile {
            case .cinema: return "Tiêu điểm Điện ảnh"
            case .anime: return "Simulcast Nổi bật"
            case .manga: return "Tâm điểm Truyện tranh"
            case .novel: return "Tác phẩm Tiêu điểm"
            case .spokenAudio: return "Sách nói & Audio Nổi bật"
            case .music: return "Tâm điểm Bảng xếp hạng"
            case .videoClips: return "Tiêu điểm Phát sóng"
            case .liveTV: return "Kênh Truyền hình Nổi bật"
            case .shorts: return "Tâm điểm Phim ngắn"
            }
        case .topRanking:
            switch profile {
            case .cinema: return "Top Thịnh hành"
            case .anime: return "Bảng xếp hạng Anime"
            case .manga: return "Truyện Đọc nhiều"
            case .novel: return "Bảng vàng Đọc nhiều"
            case .spokenAudio: return "Nghe nhiều trong tuần"
            case .music: return "Bảng xếp hạng Nhạc Hot"
            case .videoClips: return "Clip Xem nhiều"
            case .liveTV: return "Kênh Phổ biến"
            case .shorts: return "Short Thịnh hành"
            }
        case .freshUpdates:
            switch profile {
            case .cinema: return "Mới cập nhật"
            case .anime: return "Tập mới lên sóng"
            case .manga: return "Chương mới vừa lên"
            case .novel: return "Chương mới cập nhật"
            case .spokenAudio: return "Tập mới lên sóng"
            case .music: return "Phát hành mới"
            case .videoClips: return "Video vừa đăng"
            case .liveTV: return "Đang phát trực tiếp"
            case .shorts: return "Short mới lên"
            }
        case .mainCollection:
            switch profile {
            case .cinema: return "Kho Phim Đề cử"
            case .anime: return "Thư viện Anime"
            case .manga: return "Kệ Truyện Tranh"
            case .novel: return "Tủ sách Biên tập"
            case .spokenAudio: return "Kệ Sách nói & Radio"
            case .music: return "Khám phá Bài hát & Tuyển tập"
            case .videoClips: return "Khám phá Video & Clip"
            case .liveTV: return "Danh sách Đài phát sóng"
            case .shorts: return "Kho Phim ngắn Lướt dọc"
            }
        }
    }
}

// MARK: - Deterministic Page-1 Starvation-Safe Partitioner & Zero-Jump Page-2 Lock

struct SourceEditorialPlan: Equatable, Sendable {
    struct Slice: Equatable, Sendable, Identifiable {
        var kind: SourceSectionKind
        var title: String
        var works: [CatalogWork]
        var id: String { kind.rawValue }
    }

    var profile: SourceDomainProfile
    var isFocusedMode: Bool
    var upperSlices: [Slice]
    var mainTitle: String
    var mainWorks: [CatalogWork]
    var claimedUpperIDs: [SourceSectionKind: [String]]
}

enum SourceEditorialPartitioner {
    private static func hasUsableArtwork(_ work: CatalogWork) -> Bool {
        let candidate = (work.backdropURL ?? work.coverURL ?? work.primaryItem.coverURL ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return candidate.hasPrefix("http://") || candidate.hasPrefix("https://") || candidate.hasPrefix("file://")
    }

    /// Partitions `works` into enabled upper editorial sections + `mainCollection` while guaranteeing:
    /// 1) `mainCollection` ALWAYS retains `max(6, ceil(N * 0.42))` items on Page 1 (`18–24` item upstreams never render an empty bottom grid!).
    /// 2) Coverless items are skipped by `spotlightHero` and flow naturally into `mainCollection` via `usedWorkIDs: Set<String>` exclusion.
    /// 3) Once Page 1 settles, passing `lockedUpperIDs` keeps upper shelves 100% invariant when Page 2..N appends (zero mid-scroll item jump!).
    static func partition(
        works: [CatalogWork],
        profile: SourceDomainProfile,
        isMinimalPure: Bool,
        sections: [SourceSectionConfig],
        isFocusedFilterActive: Bool,
        sort: SourceBrowseSort = .popular,
        favoriteLiveChannelIDs: Set<String> = [],
        lockedUpperIDs: [SourceSectionKind: [String]]? = nil
    ) -> SourceEditorialPlan {
        let orderedSections = SourceDomainDetector.normalizedSections(from: sections, profile: profile)
        let mainCfg = orderedSections.first(where: { $0.kind == .mainCollection })
        let mainTitle = SourceDomainDetector.localizedHeading(
            for: .mainCollection,
            profile: profile,
            customTitle: mainCfg?.customTitle
        )

        let total = works.count
        if isMinimalPure || isFocusedFilterActive || total < 5 {
            return SourceEditorialPlan(
                profile: profile,
                isFocusedMode: isMinimalPure || isFocusedFilterActive,
                upperSlices: [],
                mainTitle: mainTitle,
                mainWorks: works,
                claimedUpperIDs: [:]
            )
        }

        // Fast path: Replay locked Page-1 section IDs when Page 2..N appends so zero items teleport upward mid-scroll!
        if let lockedUpperIDs, !lockedUpperIDs.isEmpty {
            let workMap = Dictionary(works.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            var used = Set<String>()
            var slices: [SourceEditorialPlan.Slice] = []
            for sec in orderedSections where sec.isEnabled && sec.kind != .continueRail && sec.kind != .mainCollection {
                if sort == .latest && sec.kind == .topRanking { continue }
                guard let ids = lockedUpperIDs[sec.kind], !ids.isEmpty else { continue }
                let resolved = ids.compactMap { workMap[$0] }
                guard !resolved.isEmpty else { continue }
                for w in resolved { used.insert(w.id) }
                slices.append(SourceEditorialPlan.Slice(
                    kind: sec.kind,
                    title: SourceDomainDetector.localizedHeading(for: sec.kind, profile: profile, customTitle: sec.customTitle),
                    works: resolved
                ))
            }
            let remaining = (profile == .liveTV)
                ? works // Live TV keeps all channels browsable by group below the featured rail
                : works.filter { !used.contains($0.id) }
            if !remaining.isEmpty {
                return SourceEditorialPlan(
                    profile: profile,
                    isFocusedMode: false,
                    upperSlices: slices,
                    mainTitle: mainTitle,
                    mainWorks: remaining,
                    claimedUpperIDs: lockedUpperIDs
                )
            }
        }

        // Fresh Page-1 budget computation enforcing `tailReserve >= max(6, ceil(N * 0.42))`
        let enabledUpper = orderedSections.filter { sec in
            guard sec.isEnabled, sec.kind != .continueRail, sec.kind != .mainCollection else { return false }
            if sort == .latest && sec.kind == .topRanking { return false }
            return true
        }
        guard !enabledUpper.isEmpty else {
            return SourceEditorialPlan(
                profile: profile,
                isFocusedMode: false,
                upperSlices: [],
                mainTitle: mainTitle,
                mainWorks: works,
                claimedUpperIDs: [:]
            )
        }

        let tailReserve = min(total, max(6, Int(ceil(Double(total) * 0.42))))
        var remainingBudget = (profile == .liveTV) ? min(10, total) : max(0, total - tailReserve)

        func idealCap(for kind: SourceSectionKind) -> (ideal: Int, minViable: Int) {
            switch kind {
            case .spotlightHero:
                switch profile {
                case .cinema: return (total >= 28 ? 4 : (total >= 14 ? 3 : 1), 1)
                case .anime: return (total >= 24 ? 3 : 2, 1)
                case .manga: return (total >= 16 ? 3 : 1, 1) // 1+2 Bento needs 3 (or 1 single lead)
                case .novel: return (total >= 22 ? 2 : 1, 1)
                case .spokenAudio: return (total >= 22 ? 2 : 1, 1)
                case .music: return (1, 1) // #1 Featured Chart Banner
                case .videoClips: return (total >= 16 ? 2 : 1, 1)
                case .liveTV: return (min(8, max(3, total / 2)), 2)
                case .shorts: return (min(6, max(3, total / 3)), 3)
                }
            case .topRanking:
                switch profile {
                case .music: return (total >= 26 ? 12 : (total >= 16 ? 9 : 6), 3) // 3-row multiples
                case .cinema, .anime: return (total >= 30 ? 10 : (total >= 20 ? 8 : 6), 4)
                case .novel: return (total >= 24 ? 6 : 4, 4)
                default: return (total >= 26 ? 8 : 6, 4)
                }
            case .freshUpdates:
                switch profile {
                case .manga: return (total >= 28 ? 8 : 6, 4) // 2-row multiples
                case .spokenAudio: return (total >= 20 ? 5 : 4, 3)
                default: return (total >= 30 ? 8 : (total >= 18 ? 5 : 4), 3)
                }
            case .continueRail, .mainCollection:
                return (0, 0)
            }
        }

        // Allocate budgets across enabled upper sections without starving `tailReserve`
        var allocatedBudget: [SourceSectionKind: Int] = [:]
        if remainingBudget > 0 {
            // First pass: scale proportionally if sum of ideals exceeds `remainingBudget`
            let specs = enabledUpper.map { (sec: $0, spec: idealCap(for: $0.kind)) }
            let totalIdeal = specs.reduce(0) { $0 + $1.spec.ideal }
            if totalIdeal <= remainingBudget {
                for entry in specs {
                    allocatedBudget[entry.sec.kind] = entry.spec.ideal
                }
            } else {
                var pool = remainingBudget
                for (idx, entry) in specs.enumerated() {
                    let restMin = specs.dropFirst(idx + 1).reduce(0) { acc, nxt in
                        acc + (pool >= nxt.spec.minViable + entry.spec.minViable ? nxt.spec.minViable : 0)
                    }
                    let share = max(
                        entry.spec.minViable,
                        Int(floor(Double(remainingBudget) * Double(entry.spec.ideal) / Double(max(1, totalIdeal))))
                    )
                    let grant = min(entry.spec.ideal, max(0, min(share, pool - restMin)))
                    if grant >= entry.spec.minViable {
                        let cleanGrant: Int = {
                            if entry.sec.kind == .spotlightHero && profile == .manga && grant == 2 { return 1 }
                            if entry.sec.kind == .topRanking && profile == .music && grant >= 6 { return (grant / 3) * 3 }
                            return grant
                        }()
                        allocatedBudget[entry.sec.kind] = cleanGrant
                        pool -= cleanGrant
                    }
                }
                // Distribute any leftover 1-2 slots to `topRanking` or `freshUpdates`
                if pool > 0 {
                    for pref in [SourceSectionKind.topRanking, .freshUpdates, .spotlightHero] {
                        if let cur = allocatedBudget[pref], let maxCap = specs.first(where: { $0.sec.kind == pref })?.spec.ideal, cur < maxCap {
                            let add = min(pool, maxCap - cur)
                            allocatedBudget[pref] = cur + add
                            pool -= add
                            if pool == 0 { break }
                        }
                    }
                }
            }
        }

        var usedIDs = Set<String>()
        var claimedByKind: [SourceSectionKind: [String]] = [:]
        var slices: [SourceEditorialPlan.Slice] = []

        for sec in enabledUpper {
            guard let count = allocatedBudget[sec.kind], count > 0 else { continue }
            var picked: [CatalogWork] = []

            if sec.kind == .spotlightHero {
                if profile == .liveTV {
                    // Prioritize user's favorite live channels first, then flagship channels with logos
                    let favs = works.filter { !usedIDs.contains($0.id) && favoriteLiveChannelIDs.contains($0.primaryItem.id) }
                    for w in favs.prefix(count) {
                        picked.append(w)
                        usedIDs.insert(w.id)
                    }
                    if picked.count < count {
                        for w in works where !usedIDs.contains(w.id) && hasUsableArtwork(w) {
                            picked.append(w)
                            usedIDs.insert(w.id)
                            if picked.count >= count { break }
                        }
                    }
                    if picked.count < count {
                        for w in works where !usedIDs.contains(w.id) {
                            picked.append(w)
                            usedIDs.insert(w.id)
                            if picked.count >= count { break }
                        }
                    }
                } else {
                    // Scan first 14 works for valid artwork so coverless items never enter Spotlight Hero
                    let scanWindow = works.prefix(14)
                    for w in scanWindow where !usedIDs.contains(w.id) && hasUsableArtwork(w) {
                        // For Music chart banner, prefer playable tracks over collection folders
                        if profile == .music && w.shouldOpenDetailView && works.contains(where: { !$0.shouldOpenDetailView && hasUsableArtwork($0) }) {
                            continue
                        }
                        picked.append(w)
                        usedIDs.insert(w.id)
                        if picked.count >= count { break }
                    }
                    // Manga 1+2 Bento requires either 3 or 1 items
                    if profile == .manga && picked.count == 2 {
                        if let dropped = picked.popLast() {
                            usedIDs.remove(dropped.id)
                        }
                    }
                    // Literary novel folders with 0 external cover URLs still get their deterministic spine-creased Book Jacket
                    if picked.isEmpty && profile == .novel, let firstNovel = works.first(where: { !usedIDs.contains($0.id) }) {
                        picked.append(firstNovel)
                        usedIDs.insert(firstNovel.id)
                    }
                }
            } else {
                for w in works where !usedIDs.contains(w.id) {
                    if profile == .music && sec.kind == .topRanking && w.shouldOpenDetailView {
                        continue
                    }
                    picked.append(w)
                    usedIDs.insert(w.id)
                    if picked.count >= count { break }
                }
            }

            let minRequired = idealCap(for: sec.kind).minViable
            if picked.count >= minRequired {
                claimedByKind[sec.kind] = picked.map(\.id)
                slices.append(SourceEditorialPlan.Slice(
                    kind: sec.kind,
                    title: SourceDomainDetector.localizedHeading(for: sec.kind, profile: profile, customTitle: sec.customTitle),
                    works: picked
                ))
            } else {
                // Return under-filled slice items back to `mainCollection`
                for w in picked { usedIDs.remove(w.id) }
            }
        }

        let mainWorks = (profile == .liveTV)
            ? works
            : works.filter { !usedIDs.contains($0.id) }

        return SourceEditorialPlan(
            profile: profile,
            isFocusedMode: false,
            upperSlices: slices,
            mainTitle: mainTitle,
            mainWorks: mainWorks.isEmpty ? works : mainWorks,
            claimedUpperIDs: claimedByKind
        )
    }
}

// MARK: - Domain-Crafted Multi-Section Editorial Renderer (8+1 Distinct Visual Worlds)

struct SourceEditorialComposerView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var source: SourceManifest
    var works: [CatalogWork]
    var viewportWidth: CGFloat
    var accent: Color
    var isFocusedFilterActive: Bool
    var sort: SourceBrowseSort
    var currentPage: Int
    var isLoading: Bool
    var isStreamingPartial: Bool = false
    var hasNextPage: Bool
    var upstreamSignature: String
    var continueEntries: [(source: SourceManifest, item: CatalogItem, snapshot: ProgressSnapshot)] = []
    var showContinueRail: Bool = false
    var onRenderContinueRail: (() -> AnyView)? = nil
    var onOpenRoute: (Route) -> Void
    var onPlayMusicQueue: ([CatalogItem], Int, Bool) -> Void
    var onAddToPlaylist: (SourceID, CatalogItem) -> Void
    var onPrefetchIndex: ((Int, Int) -> Void)? = nil
    var onNearEnd: (() -> Void)? = nil

    @State private var heroPageSelection: Int = 0
    @State private var selectedLiveTVGroup: String = "Tất cả"
    @State private var lockedSessionKey: String = ""
    @State private var lockedUpperIDs: [SourceSectionKind: [String]] = [:]

    private func workCardButtonStyle(for work: CatalogWork, pressScale: CGFloat = 0.955) -> TactileCardButtonStyle {
        TactileCardButtonStyle(pressScale: pressScale) {
            if work.shouldOpenDetailView {
                WorkDetailPrefetchCoordinator.shared.preflightOnTouchDown(source: source, work: work)
            }
        }
    }

    private var sessionSignature: String {
        let presetRaw = source.design?.layoutPreset?.rawValue ?? "auto"
        let secSig = (source.design?.sections ?? []).map { "\($0.kind.rawValue):\($0.isEnabled ? 1 : 0)" }.joined(separator: ",")
        return "\(source.id.rawValue)|\(upstreamSignature)|\(sort.rawValue)|\(presetRaw)|\(secSig)|\(isFocusedFilterActive ? 1 : 0)"
    }

    private var resolvedProfilePair: (profile: SourceDomainProfile, isMinimalPure: Bool) {
        let includeNSFW = app.effectiveShowNSFW(for: source.id)
        let activeIDs = Set(upstreamSignature.split(separator: ",").map(String.init).filter { !$0.isEmpty })
        let scopedUps = source.activeUpstreams(includeNSFW: includeNSFW).filter {
            activeIDs.isEmpty || activeIDs.contains($0.id)
        }
        return SourceDomainDetector.effectiveVisualProfile(
            for: source,
            sampleWorks: works,
            activeUpstreams: scopedUps.isEmpty ? nil : scopedUps
        )
    }

    private var orderedSections: [SourceSectionConfig] {
        SourceDomainDetector.normalizedSections(from: source.design?.sections, profile: resolvedProfilePair.profile)
    }

    private var plan: SourceEditorialPlan {
        let activeLock: [SourceSectionKind: [String]]? = (lockedSessionKey == sessionSignature && !lockedUpperIDs.isEmpty)
            ? lockedUpperIDs
            : nil
        return SourceEditorialPartitioner.partition(
            works: works,
            profile: resolvedProfilePair.profile,
            isMinimalPure: resolvedProfilePair.isMinimalPure,
            sections: orderedSections,
            isFocusedFilterActive: isFocusedFilterActive,
            sort: sort,
            favoriteLiveChannelIDs: app.favoriteLiveChannelIDs,
            lockedUpperIDs: activeLock
        )
    }

    private var usesSerifVoice: Bool {
        if let explicit = source.design?.fontStyle {
            return explicit == "editorialSerif"
        }
        return plan.profile == .novel
    }

    private func headingFont(_ style: Font.TextStyle = .title3) -> Font {
        if usesSerifVoice {
            return .system(style, design: .serif).weight(.bold)
        }
        if source.design?.fontStyle == "rounded" {
            return .system(style, design: .rounded).weight(.bold)
        }
        return .system(style).weight(.bold)
    }

    private func cardTitleFont(_ style: Font.TextStyle = .subheadline) -> Font {
        if usesSerifVoice {
            return .system(style, design: .serif).weight(.semibold)
        }
        if source.design?.fontStyle == "rounded" {
            return .system(style, design: .rounded).weight(.semibold)
        }
        return .system(style).weight(.semibold)
    }

    private func cleanSubtitle(for work: CatalogWork) -> String {
        let raw = work.subtitle.isEmpty ? (work.author ?? work.director ?? work.primaryItem.artist ?? work.primaryItem.subtitle) : work.subtitle
        let stripped = CatalogWorkGrouper.stripInternalNoiseTokens(from: raw)
        if !stripped.isEmpty { return stripped }
        if !work.genres.isEmpty {
            return work.genres.prefix(2).joined(separator: " · ")
        }
        return work.year ?? ""
    }

    private func adaptiveGridColumns(defaultBase: Int) -> [GridItem] {
        let custom = source.design?.gridColumns ?? 0
        let layoutFallback: Int = {
            switch source.design?.defaultLayout {
            case "grid3": return 3
            case "grid2": return 2
            default: return defaultBase
            }
        }()
        let base = custom >= 2 ? custom : layoutFallback
        let count: Int = {
            if viewportWidth >= 1020 { return base + 3 }
            if viewportWidth >= 740 { return base + 2 }
            if viewportWidth >= 560 { return base + 1 }
            return base
        }()
        let spacing: CGFloat = count >= 3 ? 10 : 14
        return Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: max(2, count))
    }

    var body: some View {
        let activePlan = plan
        let enabledOrder = orderedSections.filter(\.isEnabled)
        let sliceByKind = Dictionary(uniqueKeysWithValues: activePlan.upperSlices.map { ($0.kind, $0) })

        VStack(alignment: .leading, spacing: 24) {
            if activePlan.isFocusedMode {
                if showContinueRail, enabledOrder.contains(where: { $0.kind == .continueRail }) {
                    if let renderContinue = onRenderContinueRail {
                        renderContinue()
                    } else if !continueEntries.isEmpty {
                        continueWatchingRail(continueEntries)
                    }
                }
                mainCollectionSection(activePlan)
            } else {
                ForEach(enabledOrder) { sec in
                    switch sec.kind {
                    case .continueRail:
                        if showContinueRail {
                            if let renderContinue = onRenderContinueRail {
                                renderContinue()
                            } else if !continueEntries.isEmpty {
                                continueWatchingRail(continueEntries)
                            }
                        }
                    case .mainCollection:
                        mainCollectionSection(activePlan)
                    case .spotlightHero, .topRanking, .freshUpdates:
                        if let slice = sliceByKind[sec.kind] {
                            sectionSliceView(slice, profile: activePlan.profile)
                        }
                    }
                }
            }
        }
        .compatOnChange(of: sessionSignature) { _, newSig in
            lockedSessionKey = newSig
            lockedUpperIDs = [:]
            heroPageSelection = 0
            selectedLiveTVGroup = "Tất cả"
        }
        .task(id: "\(sessionSignature)|p\(currentPage)|l\(isLoading ? 1 : 0)|s\(isStreamingPartial ? 1 : 0)|c\(works.count)") {
            if lockedSessionKey != sessionSignature {
                lockedSessionKey = sessionSignature
                lockedUpperIDs = [:]
            }
            // Freeze upper section IDs once Page 1 settles (`!isLoading && !isStreamingPartial` or before Page 2) so infinite scroll never shifts items!
            if lockedUpperIDs.isEmpty && !works.isEmpty && ((!isLoading && !isStreamingPartial) || currentPage >= 2) {
                let computed = plan.claimedUpperIDs
                if !computed.isEmpty {
                    lockedUpperIDs = computed
                }
            }
            // Proactive Page-2 warm prefetch when Page 1 has < 28 items so bottom grid stays richly stocked
            if works.count > 0 && works.count < 28 && currentPage == 1 && !isLoading && !isStreamingPartial && hasNextPage {
                onPrefetchIndex?(max(0, works.count - 2), works.count)
            }
        }
    }

    // MARK: - SectionLandmark Header (Craft-Floor Compliant: Zero Eyebrow/Kicker Spam!)

    @ViewBuilder
    private func sectionHeader(_ title: String, countBadge: String? = nil, trailingActionTitle: String? = nil, trailingAction: (() -> Void)? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(headingFont(.title3))
                .foregroundStyle(app.theme.inkColor)
                .lineLimit(1)

            if let countBadge, !countBadge.isEmpty {
                Text(countBadge)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(app.theme.secondaryInkColor)
            }

            Spacer(minLength: 6)

            if let trailingActionTitle, let trailingAction {
                Button {
                    HapticTap.selection()
                    trailingAction()
                } label: {
                    HStack(spacing: 4) {
                        Text(trailingActionTitle)
                        Image(systemName: "play.fill")
                            .font(.caption2.weight(.bold))
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private func continueWatchingRail(_ entries: [(source: SourceManifest, item: CatalogItem, snapshot: ProgressSnapshot)]) -> some View {
        let cardW: CGFloat = viewportWidth >= 700 ? 228 : 192
        let cardH: CGFloat = round(cardW * 9.0 / 16.0)
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Tiếp tục")

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(entries, id: \.snapshot.ref) { entry in
                        let entryWork = CatalogWorkGrouper.buildWork(from: [entry.item], sourceID: entry.source.id)
                        let fraction = min(1.0, max(0.0, entry.snapshot.completionFraction ?? 0.0))
                        Button {
                            HapticTap.light()
                            onOpenRoute(Route.entry(for: entryWork))
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ZStack(alignment: .bottomLeading) {
                                    WidescreenSmartBackdrop(
                                        backdropURL: entry.item.backdropURL,
                                        coverURL: entry.item.coverURL,
                                        fallbackSymbol: entry.item.symbol,
                                        width: cardW,
                                        height: cardH,
                                        maxPixelSize: 420,
                                        requireDistinctBackdrop: true
                                    )

                                    if fraction > 0.01 {
                                        GeometryReader { geo in
                                            VStack {
                                                Spacer()
                                                ZStack(alignment: .leading) {
                                                    Rectangle()
                                                        .fill(.white.opacity(0.24))
                                                    Rectangle()
                                                        .fill(accent)
                                                        .frame(width: geo.size.width * fraction)
                                                }
                                                .frame(height: 3)
                                            }
                                        }
                                        .allowsHitTesting(false)
                                    }
                                }
                                .frame(width: cardW, height: cardH)
                                .meineMediaFrame(cornerRadius: 14)

                                Text(entry.item.seriesTitle ?? entry.item.title)
                                    .font(cardTitleFont(.caption))
                                    .foregroundStyle(app.theme.inkColor)
                                    .lineLimit(1)
                            }
                            .frame(width: cardW, alignment: .leading)
                            .clipped()
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(TactileCardButtonStyle())
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    @ViewBuilder
    private func sectionSliceView(_ slice: SourceEditorialPlan.Slice, profile: SourceDomainProfile) -> some View {
        switch slice.kind {
        case .spotlightHero:
            switch profile {
            case .cinema:
                cinemaSpotlightPager(slice)
            case .anime:
                animeSimulcastSpotlight(slice)
            case .manga:
                mangaBentoSpotlight(slice)
            case .novel:
                novelBookJacketSpotlight(slice)
            case .spokenAudio:
                spokenAudioStudioSpotlight(slice)
            case .music:
                musicChartBannerSpotlight(slice)
            case .videoClips:
                videoClipsWidescreenLead(slice)
            case .liveTV:
                liveTVFeaturedBroadcastRail(slice)
            case .shorts:
                shortsVerticalSpotlightRail(slice)
            }

        case .topRanking:
            switch profile {
            case .cinema:
                cinemaOversizedTopTenRail(slice)
            case .anime:
                animeTwoRowRankingShelf(slice)
            case .novel:
                novelNumberedSpineGrid(slice)
            case .music:
                musicThreeRowSwipeableChart(slice)
            default:
                cinemaOversizedTopTenRail(slice)
            }

        case .freshUpdates:
            switch profile {
            case .cinema, .anime, .videoClips:
                widescreenEpisodeUpdatesRail(slice)
            case .manga:
                mangaTwoRowChapterQuickJump(slice)
            case .spokenAudio:
                spokenAudioFreshEpisodesList(slice)
            default:
                widescreenEpisodeUpdatesRail(slice)
            }

        case .continueRail, .mainCollection:
            EmptyView()
        }
    }

    // MARK: - 1. Cinema Editorial Components (Hero Pager + Oversized Tabular 1..10 + 16:9 Rail)

    @ViewBuilder
    private func cinemaSpotlightPager(_ slice: SourceEditorialPlan.Slice) -> some View {
        let heroHeight: CGFloat = viewportWidth >= 700 ? 344 : 268
        VStack(alignment: .leading, spacing: 10) {
            if slice.works.count == 1, let only = slice.works.first {
                cinemaHeroCard(only, height: heroHeight)
            } else {
                TabView(selection: $heroPageSelection) {
                    ForEach(Array(slice.works.enumerated()), id: \.element.id) { idx, work in
                        cinemaHeroCard(work, height: heroHeight)
                            .tag(idx)
                            .padding(.horizontal, 1)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .automatic))
                .frame(height: heroHeight)
            }
        }
    }

    @ViewBuilder
    private func cinemaHeroCard(_ work: CatalogWork, height: CGFloat) -> some View {
        let item = work.primaryItem
        let inVault = app.vault.contains(where: { $0.sourceID == source.id && $0.itemID == item.id })
        let metaTokens: [String] = {
            var arr: [String] = []
            if let y = work.year?.nonEmpty { arr.append(y) }
            arr.append(contentsOf: work.genres.prefix(2))
            if let b = work.countBadge?.nonEmpty { arr.append(b) }
            return arr
        }()

        ZStack(alignment: .bottomLeading) {
            ZStack {
                CachedCoverImage(
                    urlString: work.backdropURL ?? work.coverURL ?? item.coverURL,
                    fallbackSymbol: work.kind == .music ? "headphones" : "film.fill",
                    maxPixelSize: 840
                )
                .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
                .clipped()

                LinearGradient(
                    colors: [
                        .black.opacity(0.05),
                        .black.opacity(0.32),
                        .black.opacity(0.88)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .contentShape(Rectangle())
            .onTapGesture {
                HapticTap.light()
                app.registerTransientSearchItem(sourceID: source.id, item: item)
                onOpenRoute(Route.entry(for: work))
            }

            VStack(alignment: .leading, spacing: 8) {
                if let rating = work.rating, rating > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill")
                            .foregroundStyle(.yellow)
                        Text(String(format: "%.1f", rating))
                            .monospacedDigit()
                    }
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.52), in: Capsule())
                }

                Text(work.title)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)

                if !metaTokens.isEmpty {
                    Text(metaTokens.joined(separator: " · "))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(1)
                }

                HStack(spacing: 10) {
                    let heroCTA = work.kind == .music ? "Nghe ngay" : (work.kind == .manga || work.kind == .novel ? "Đọc ngay" : "Xem ngay")
                    let heroIcon = work.kind == .music ? "headphones" : (work.kind == .manga || work.kind == .novel ? "book.fill" : "play.fill")
                    Button {
                        HapticTap.light()
                        app.registerTransientSearchItem(sourceID: source.id, item: item)
                        onOpenRoute(Route.entry(for: work))
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: heroIcon)
                            Text(heroCTA)
                                .compatFontWeight(.bold)
                        }
                        .font(.subheadline)
                        .foregroundStyle(app.theme.filledAccentInkColor)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .background(accent, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(workCardButtonStyle(for: work, pressScale: 0.96))

                    Button {
                        HapticTap.selection()
                        app.toggleVault(sourceID: source.id, item: item)
                    } label: {
                        Image(systemName: inVault ? "bookmark.fill" : "bookmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(inVault ? accent : .white)
                            .frame(width: 44, height: 44)
                            .background(.white.opacity(0.16), in: Circle())
                            .overlay(Circle().strokeBorder(.white.opacity(0.24), lineWidth: 0.75))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(inVault ? "Bỏ lưu thư viện" : "Lưu vào thư viện")
                }
                .padding(.top, 2)
            }
            .padding(18)
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(.white.opacity(0.16), lineWidth: 0.75)
        )
        .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .contextMenu {
            workContextMenu(work)
        }
    }

    @ViewBuilder
    private func cinemaOversizedTopTenRail(_ slice: SourceEditorialPlan.Slice) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(slice.title)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(Array(slice.works.enumerated()), id: \.element.id) { idx, work in
                        let rankCardWidth: CGFloat = idx >= 9 ? 150 : 136
                        Button {
                            HapticTap.light()
                            onOpenRoute(Route.entry(for: work))
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(alignment: .bottom, spacing: -10) {
                                    Text("\(idx + 1)")
                                        .font(.system(size: 54, weight: .black, design: .rounded).monospacedDigit())
                                        .foregroundStyle(
                                            LinearGradient(
                                                colors: [
                                                    idx < 3 ? accent : app.theme.inkColor.opacity(0.72),
                                                    app.theme.inkColor.opacity(0.18)
                                                ],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                        .frame(minWidth: idx >= 9 ? 48 : 34, alignment: .trailing)
                                        .allowsHitTesting(false)
                                        .zIndex(0)

                                    ZStack(alignment: .topTrailing) {
                                        CachedCoverImage(
                                            urlString: work.coverURL ?? work.primaryItem.coverURL,
                                            fallbackSymbol: work.primaryItem.symbol,
                                            maxPixelSize: 340
                                        )
                                        .frame(width: 112, height: 166)
                                        .meineMediaFrame(cornerRadius: 16)

                                        if let badge = work.countBadge?.nonEmpty {
                                            Text(badge)
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 3)
                                                .background(.black.opacity(0.68), in: Capsule())
                                                .padding(6)
                                        }
                                    }
                                    .zIndex(1)
                                }

                                Text(work.title)
                                    .font(cardTitleFont(.caption))
                                    .foregroundStyle(app.theme.inkColor)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                    .frame(width: rankCardWidth, alignment: .leading)
                            }
                            .frame(width: rankCardWidth, alignment: .leading)
                            .clipped()
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(workCardButtonStyle(for: work))
                        .contextMenu { workContextMenu(work) }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    @ViewBuilder
    private func widescreenEpisodeUpdatesRail(_ slice: SourceEditorialPlan.Slice) -> some View {
        let cardW: CGFloat = viewportWidth >= 700 ? 236 : 198
        let cardH: CGFloat = round(cardW * 9.0 / 16.0)
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(slice.title)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(slice.works) { work in
                        Button {
                            HapticTap.light()
                            onOpenRoute(Route.entry(for: work))
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                ZStack(alignment: .bottomLeading) {
                                    WidescreenSmartBackdrop(
                                        backdropURL: work.backdropURL,
                                        coverURL: work.coverURL ?? work.primaryItem.coverURL,
                                        fallbackSymbol: work.primaryItem.symbol,
                                        width: cardW,
                                        height: cardH,
                                        maxPixelSize: 440,
                                        requireDistinctBackdrop: true
                                    )

                                    LinearGradient(
                                        colors: [.clear, .black.opacity(0.68)],
                                        startPoint: .center,
                                        endPoint: .bottom
                                    )
                                    .allowsHitTesting(false)

                                    if let badge = work.countBadge?.nonEmpty {
                                        Text(badge)
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(accent.opacity(0.88), in: Capsule())
                                            .padding(8)
                                    }
                                }
                                .frame(width: cardW, height: cardH)
                                .meineMediaFrame(cornerRadius: 16)

                                Text(work.title)
                                    .font(cardTitleFont(.subheadline))
                                    .foregroundStyle(app.theme.inkColor)
                                    .lineLimit(1)

                                let sub = cleanSubtitle(for: work)
                                if !sub.isEmpty {
                                    Text(sub)
                                        .font(.caption)
                                        .foregroundStyle(app.theme.secondaryInkColor)
                                        .lineLimit(1)
                                }
                            }
                            .frame(width: cardW, alignment: .leading)
                            .clipped()
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(workCardButtonStyle(for: work))
                        .contextMenu { workContextMenu(work) }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - 2. Anime Editorial Components (Simulcast 16:9 Banner + 2-Row Rank Shelf)

    @ViewBuilder
    private func animeSimulcastSpotlight(_ slice: SourceEditorialPlan.Slice) -> some View {
        let bannerH: CGFloat = viewportWidth >= 700 ? 286 : 224
        TabView(selection: $heroPageSelection) {
            ForEach(Array(slice.works.enumerated()), id: \.element.id) { idx, work in
                cinemaHeroCard(work, height: bannerH)
                    .tag(idx)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: slice.works.count > 1 ? .automatic : .never))
        .frame(height: bannerH)
    }

    @ViewBuilder
    private func animeTwoRowRankingShelf(_ slice: SourceEditorialPlan.Slice) -> some View {
        let rows = [GridItem(.fixed(76), spacing: 10), GridItem(.fixed(76), spacing: 10)]
        let cardW = min(max(viewportWidth - 64, 248), 312)
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(slice.title)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(rows: rows, spacing: 14) {
                    ForEach(Array(slice.works.enumerated()), id: \.element.id) { idx, work in
                        Button {
                            HapticTap.light()
                            onOpenRoute(Route.entry(for: work))
                        } label: {
                            HStack(spacing: 10) {
                                Text("\(idx + 1)")
                                    .font(.system(.headline, design: .rounded).monospacedDigit().weight(.black))
                                    .foregroundStyle(idx < 3 ? accent : app.theme.secondaryInkColor)
                                    .frame(width: 24, alignment: .center)

                                CachedCoverImage(
                                    urlString: work.coverURL ?? work.primaryItem.coverURL,
                                    fallbackSymbol: "sparkles.tv.fill",
                                    maxPixelSize: 180
                                )
                                .frame(width: 50, height: 70)
                                .meineMediaFrame(cornerRadius: 10)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(work.title)
                                        .font(cardTitleFont(.subheadline))
                                        .foregroundStyle(app.theme.inkColor)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)

                                    let sub = work.countBadge?.nonEmpty ?? cleanSubtitle(for: work)
                                    if !sub.isEmpty {
                                        Text(sub)
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(accent)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .frame(width: cardW, height: 76, alignment: .leading)
                            .clipped()
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(workCardButtonStyle(for: work, pressScale: 0.98))
                        .contextMenu { workContextMenu(work) }
                    }
                }
            }
        }
    }

    // MARK: - 3. Manga / Webtoon Editorial Components (1+2 Asymmetric Bento + 2-Row Chapter Quick-Jump)

    @ViewBuilder
    private func mangaBentoSpotlight(_ slice: SourceEditorialPlan.Slice) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(slice.title)

            if slice.works.count >= 3 {
                let lead = slice.works[0]
                let second = slice.works[1]
                let third = slice.works[2]
                let totalH: CGFloat = viewportWidth >= 700 ? 292 : 244
                let halfH: CGFloat = (totalH - 10) / 2.0

                HStack(spacing: 10) {
                    mangaBentoTile(lead, height: totalH, isLead: true)
                        .frame(maxWidth: .infinity)

                    VStack(spacing: 10) {
                        mangaBentoTile(second, height: halfH, isLead: false)
                        mangaBentoTile(third, height: halfH, isLead: false)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else if let first = slice.works.first {
                mangaBentoTile(first, height: 214, isLead: true)
            }
        }
    }

    @ViewBuilder
    private func mangaBentoTile(_ work: CatalogWork, height: CGFloat, isLead: Bool) -> some View {
        Button {
            HapticTap.light()
            onOpenRoute(Route.entry(for: work))
        } label: {
            ZStack(alignment: .bottomLeading) {
                CachedCoverImage(
                    urlString: work.coverURL ?? work.primaryItem.coverURL,
                    fallbackSymbol: "book.pages.fill",
                    maxPixelSize: isLead ? 540 : 380
                )
                .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
                .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.84)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 4) {
                    if let badge = work.countBadge?.nonEmpty {
                        Text(badge)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(accent, in: Capsule())
                    }
                    Text(work.title)
                        .font(isLead ? .headline.weight(.bold) : .subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(isLead ? 2 : 1)
                        .multilineTextAlignment(.leading)
                }
                .padding(isLead ? 14 : 10)
            }
            .frame(height: height)
            .meineMediaFrame(cornerRadius: isLead ? 22 : 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(workCardButtonStyle(for: work))
        .contextMenu { workContextMenu(work) }
    }

    @ViewBuilder
    private func mangaTwoRowChapterQuickJump(_ slice: SourceEditorialPlan.Slice) -> some View {
        let rows = [GridItem(.fixed(78), spacing: 10), GridItem(.fixed(78), spacing: 10)]
        let cardW = min(max(viewportWidth - 56, 256), 320)
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(slice.title)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(rows: rows, spacing: 12) {
                    ForEach(slice.works) { work in
                        Button {
                            HapticTap.light()
                            onOpenRoute(Route.entry(for: work))
                        } label: {
                            HStack(spacing: 10) {
                                CachedCoverImage(
                                    urlString: work.coverURL ?? work.primaryItem.coverURL,
                                    fallbackSymbol: "book.pages.fill",
                                    maxPixelSize: 180
                                )
                                .frame(width: 54, height: 74)
                                .meineMediaFrame(cornerRadius: 10)

                                VStack(alignment: .leading, spacing: 5) {
                                    Text(work.title)
                                        .font(cardTitleFont(.subheadline))
                                        .foregroundStyle(app.theme.inkColor)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)

                                    HStack(spacing: 6) {
                                        if let badge = work.countBadge?.nonEmpty {
                                            Text(badge)
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(accent)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(accent.opacity(0.14), in: Capsule())
                                        } else {
                                            let sub = cleanSubtitle(for: work)
                                            if !sub.isEmpty {
                                                Text(sub)
                                                    .font(.caption2)
                                                    .foregroundStyle(app.theme.secondaryInkColor)
                                                    .lineLimit(1)
                                            }
                                        }
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .frame(width: cardW, height: 78, alignment: .leading)
                            .clipped()
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(workCardButtonStyle(for: work, pressScale: 0.98))
                        .contextMenu { workContextMenu(work) }
                    }
                }
            }
        }
    }

    // MARK: - 4. Literary Text Novel Editorial Components (Serif Book Jacket + Spine Crease + Bookshop Rows)

    @ViewBuilder
    private func novelBookJacketSpotlight(_ slice: SourceEditorialPlan.Slice) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(slice.title)

            ForEach(slice.works.prefix(2)) { work in
                let authorOrSub = cleanSubtitle(for: work)
                let excerpt: String = {
                    if let syn = work.synopsis?.trimmingCharacters(in: .whitespacesAndNewlines), !syn.isEmpty {
                        return syn
                    }
                    var fallback: [String] = []
                    if !work.genres.isEmpty { fallback.append(work.genres.prefix(3).joined(separator: " · ")) }
                    if let b = work.countBadge?.nonEmpty { fallback.append(b) }
                    return fallback.joined(separator: " — ")
                }()

                HStack(alignment: .top, spacing: 16) {
                    novelBookCoverView(work: work, width: 96, height: 144)

                    VStack(alignment: .leading, spacing: 7) {
                        Text(work.title)
                            .font(.system(.title3, design: .serif).weight(.bold))
                            .foregroundStyle(app.theme.inkColor)
                            .lineLimit(2)

                        if !authorOrSub.isEmpty {
                            Text(authorOrSub)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(accent)
                                .lineLimit(1)
                        }

                        if !excerpt.isEmpty {
                            Text(excerpt)
                                .font(.system(.caption, design: .serif))
                                .foregroundStyle(app.theme.secondaryInkColor)
                                .lineLimit(3)
                        }

                        Spacer(minLength: 2)

                        Button {
                            HapticTap.light()
                            onOpenRoute(Route.entry(for: work))
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "book.fill")
                                Text("Đọc ngay")
                                    .compatFontWeight(.semibold)
                            }
                            .font(.caption)
                            .foregroundStyle(app.theme.filledAccentInkColor)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(accent, in: Capsule())
                            .contentShape(Capsule())
                        }
                        .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
                .meineSurface(.scrollCard, cornerRadius: 22, border: app.theme.hairlineBorderColor)
                .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .onTapGesture {
                    HapticTap.light()
                    onOpenRoute(Route.entry(for: work))
                }
                .contextMenu { workContextMenu(work) }
            }
        }
    }

    @ViewBuilder
    private func novelBookCoverView(work: CatalogWork, width: CGFloat, height: CGFloat) -> some View {
        let palette = ArtworkColorExtractor.deterministicPalette(for: work.title + work.id)
        let cover = work.coverURL ?? work.primaryItem.coverURL
        ZStack(alignment: .leading) {
            if let cover, !cover.isEmpty {
                CachedCoverImage(urlString: cover, fallbackSymbol: "book.closed.fill", maxPixelSize: Int(height * 2.4))
                    .frame(width: width, height: height)
            } else {
                LinearGradient(
                    colors: [palette.first ?? accent, (palette.dropFirst().first ?? accent).opacity(0.78)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .overlay(
                    VStack(spacing: 6) {
                        Image(systemName: "text.book.closed.fill")
                            .font(.title3)
                            .foregroundStyle(.white.opacity(0.88))
                        Text(work.title)
                            .font(.system(.caption2, design: .serif).weight(.bold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                            .padding(.horizontal, 6)
                    }
                )
                .frame(width: width, height: height)
            }

            // Pure sourceOver book-spine crease sheen (zero blendMode offscreen passes!)
            LinearGradient(
                colors: [.white.opacity(0.32), .black.opacity(0.18), .clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: 6, height: height)
            .allowsHitTesting(false)
        }
        .frame(width: width, height: height)
        .meineMediaFrame(cornerRadius: 10)
    }

    @ViewBuilder
    private func novelNumberedSpineGrid(_ slice: SourceEditorialPlan.Slice) -> some View {
        let rows = [GridItem(.fixed(76), spacing: 10), GridItem(.fixed(76), spacing: 10)]
        let cardW = min(max(viewportWidth - 60, 250), 312)
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(slice.title)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(rows: rows, spacing: 14) {
                    ForEach(Array(slice.works.enumerated()), id: \.element.id) { idx, work in
                        Button {
                            HapticTap.light()
                            onOpenRoute(Route.entry(for: work))
                        } label: {
                            HStack(spacing: 10) {
                                Text("\(idx + 1)")
                                    .font(.system(.headline, design: .serif).monospacedDigit().weight(.bold))
                                    .foregroundStyle(idx < 3 ? accent : app.theme.secondaryInkColor)
                                    .frame(width: 22)

                                novelBookCoverView(work: work, width: 48, height: 70)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(work.title)
                                        .font(.system(.subheadline, design: .serif).weight(.semibold))
                                        .foregroundStyle(app.theme.inkColor)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)

                                    let sub = work.countBadge?.nonEmpty ?? cleanSubtitle(for: work)
                                    if !sub.isEmpty {
                                        Text(sub)
                                            .font(.caption2)
                                            .foregroundStyle(app.theme.secondaryInkColor)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .frame(width: cardW, height: 76, alignment: .leading)
                            .clipped()
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(TactileCardButtonStyle(pressScale: 0.98))
                        .contextMenu { workContextMenu(work) }
                    }
                }
            }
        }
    }

    // MARK: - 5. Spoken-Word Audio Editorial Components (1:1 Studio Showcase + Narrator Rows)

    @ViewBuilder
    private func spokenAudioStudioSpotlight(_ slice: SourceEditorialPlan.Slice) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(slice.title)

            ForEach(slice.works.prefix(2)) { work in
                let sub = cleanSubtitle(for: work)
                HStack(spacing: 14) {
                    CachedCoverImage(
                        urlString: work.coverURL ?? work.primaryItem.coverURL,
                        fallbackSymbol: "headphones",
                        maxPixelSize: 280
                    )
                    .frame(width: 104, height: 104)
                    .meineMediaFrame(cornerRadius: 18)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(work.title)
                            .font(cardTitleFont(.headline))
                            .foregroundStyle(app.theme.inkColor)
                            .lineLimit(2)

                        if !sub.isEmpty {
                            Text(sub)
                                .font(.caption)
                                .foregroundStyle(app.theme.secondaryInkColor)
                                .lineLimit(1)
                        }

                        if let badge = work.countBadge?.nonEmpty {
                            Text(badge)
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(accent)
                        }

                        HStack(spacing: 6) {
                            Image(systemName: "headphones")
                            Text("Nghe ngay")
                                .compatFontWeight(.semibold)
                        }
                        .font(.caption)
                        .foregroundStyle(app.theme.filledAccentInkColor)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 40)
                        .background(accent, in: Capsule())
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .meineSurface(.scrollCard, cornerRadius: 22, border: app.theme.hairlineBorderColor)
                .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .onTapGesture {
                    HapticTap.light()
                    app.registerTransientSearchItem(sourceID: source.id, item: work.primaryItem)
                    onOpenRoute(Route.entry(for: work))
                }
                .contextMenu { workContextMenu(work) }
            }
        }
    }

    @ViewBuilder
    private func spokenAudioFreshEpisodesList(_ slice: SourceEditorialPlan.Slice) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(slice.title)

            ForEach(slice.works) { work in
                Button {
                    HapticTap.light()
                    onOpenRoute(Route.entry(for: work))
                } label: {
                    HStack(spacing: 12) {
                        CachedCoverImage(
                            urlString: work.coverURL ?? work.primaryItem.coverURL,
                            fallbackSymbol: "waveform",
                            maxPixelSize: 160
                        )
                        .frame(width: 56, height: 56)
                        .meineMediaFrame(cornerRadius: 12)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(work.title)
                                .font(cardTitleFont(.subheadline))
                                .foregroundStyle(app.theme.inkColor)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)

                            let sub = cleanSubtitle(for: work)
                            HStack(spacing: 6) {
                                if !sub.isEmpty {
                                    Text(sub)
                                        .font(.caption)
                                        .foregroundStyle(app.theme.secondaryInkColor)
                                        .lineLimit(1)
                                }
                                if let dur = work.primaryItem.duration, dur > 1 {
                                    Text("· \(TimeCodes.format(dur))")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(accent)
                                }
                            }
                        }

                        Spacer(minLength: 6)

                        Image(systemName: "play.circle.fill")
                            .font(.title2)
                            .foregroundStyle(accent)
                            .frame(width: 44, height: 44)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.985))
                .contextMenu { workContextMenu(work) }
            }
        }
    }

    // MARK: - 6. Music Editorial Components (Chart Banner + 3-Row Swipeable Chart 1..12)

    @ViewBuilder
    private func musicChartBannerSpotlight(_ slice: SourceEditorialPlan.Slice) -> some View {
        let playableTracks = works.filter { !$0.shouldOpenDetailView }.map(\.primaryItem)
        if let topWork = slice.works.first {
            let item = topWork.primaryItem
            let artist = cleanSubtitle(for: topWork)
            HStack(spacing: 14) {
                CachedCoverImage(
                    urlString: topWork.coverURL ?? item.coverURL,
                    fallbackSymbol: "music.note",
                    maxPixelSize: 280
                )
                .frame(width: 98, height: 98)
                .meineMediaFrame(cornerRadius: 18)

                VStack(alignment: .leading, spacing: 6) {
                    Text("#1 · \(topWork.title)")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(app.theme.inkColor)
                        .lineLimit(2)

                    if !artist.isEmpty {
                        Text(artist)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(app.theme.secondaryInkColor)
                            .lineLimit(1)
                    }

                    HStack(spacing: 8) {
                        Button {
                            HapticTap.light()
                            if !playableTracks.isEmpty {
                                onPlayMusicQueue(playableTracks, 0, false)
                            } else {
                                onOpenRoute(Route.entry(for: topWork))
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "play.fill")
                                Text("Phát BXH")
                                    .compatFontWeight(.bold)
                            }
                            .font(.caption)
                            .foregroundStyle(app.theme.filledAccentInkColor)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(accent, in: Capsule())
                            .contentShape(Capsule())
                        }
                        .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))

                        if playableTracks.count > 1 {
                            Button {
                                HapticTap.selection()
                                let randIdx = Int.random(in: 0..<playableTracks.count)
                                onPlayMusicQueue(playableTracks, randIdx, true)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "shuffle")
                                    Text("Trộn")
                                        .compatFontWeight(.semibold)
                                }
                                .font(.caption)
                                .foregroundStyle(app.theme.inkColor)
                                .padding(.horizontal, 13)
                                .frame(minHeight: 44)
                                .background(app.theme.chipUnselectedFill, in: Capsule())
                                .overlay(Capsule().strokeBorder(app.theme.chipBorderColor, lineWidth: 0.75))
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .meineSurface(.scrollCard, cornerRadius: 22, border: app.theme.hairlineBorderColor)
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contextMenu { workContextMenu(topWork) }
        }
    }

    @ViewBuilder
    private func musicThreeRowSwipeableChart(_ slice: SourceEditorialPlan.Slice) -> some View {
        let rows = [
            GridItem(.fixed(62), spacing: 8),
            GridItem(.fixed(62), spacing: 8),
            GridItem(.fixed(62), spacing: 8)
        ]
        let colW = min(max(viewportWidth - 52, 272), 344)
        let chartTracks = slice.works.map(\.primaryItem)

        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(slice.title, countBadge: "1–\(slice.works.count)")

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(rows: rows, spacing: 14) {
                    ForEach(Array(slice.works.enumerated()), id: \.element.id) { idx, work in
                        let item = work.primaryItem
                        let isNowPlaying = app.activeAudioSourceID == source.id && app.activeAudioItem?.id == item.id
                        Button {
                            HapticTap.light()
                            if !work.shouldOpenDetailView {
                                onPlayMusicQueue(chartTracks, idx, false)
                            } else {
                                onOpenRoute(Route.entry(for: work))
                            }
                        } label: {
                            HStack(spacing: 10) {
                                CachedCoverImage(
                                    urlString: work.coverURL ?? item.coverURL,
                                    fallbackSymbol: "music.note",
                                    maxPixelSize: 144
                                )
                                .frame(width: 48, height: 48)
                                .meineMediaFrame(cornerRadius: 10)

                                Text("\(idx + 1)")
                                    .font(.system(.subheadline, design: .rounded).monospacedDigit().weight(.bold))
                                    .foregroundStyle(idx < 3 ? accent : app.theme.secondaryInkColor)
                                    .frame(width: 22, alignment: .center)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(work.title)
                                        .font(.subheadline.weight(isNowPlaying ? .bold : .semibold))
                                        .foregroundStyle(isNowPlaying ? accent : app.theme.inkColor)
                                        .lineLimit(1)

                                    let artist = cleanSubtitle(for: work)
                                    if !artist.isEmpty {
                                        Text(artist)
                                            .font(.caption)
                                            .foregroundStyle(app.theme.secondaryInkColor)
                                            .lineLimit(1)
                                    }
                                }

                                Spacer(minLength: 4)

                                Image(systemName: isNowPlaying ? "waveform" : "play.fill")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(isNowPlaying ? accent : app.theme.secondaryInkColor)
                                    .frame(width: 36, height: 44)
                            }
                            .frame(width: colW, height: 62, alignment: .leading)
                            .clipped()
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(TactileCardButtonStyle(pressScale: 0.985))
                        .contextMenu { workContextMenu(work) }
                    }
                }
            }
        }
    }

    // MARK: - 7. Video Clips & Livestream 16:9 Widescreen Feed Components

    @ViewBuilder
    private func videoClipsWidescreenLead(_ slice: SourceEditorialPlan.Slice) -> some View {
        let leadW = max(240, viewportWidth - 40)
        let leadH = round(leadW * 9.0 / 16.0)
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(slice.title)

            ForEach(slice.works) { work in
                let isLive = work.primaryItem.isLiveChannel
                Button {
                    HapticTap.light()
                    onOpenRoute(Route.entry(for: work))
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        ZStack(alignment: .bottomTrailing) {
                            CachedCoverImage(
                                urlString: work.backdropURL ?? work.coverURL ?? work.primaryItem.coverURL,
                                fallbackSymbol: "play.rectangle.fill",
                                maxPixelSize: 780
                            )
                            .frame(maxWidth: .infinity, minHeight: min(leadH, 240), maxHeight: min(leadH, 240))
                            .clipped()

                            if isLive {
                                liveBroadcastPill
                                    .padding(10)
                            } else if let dur = work.primaryItem.duration, dur > 1 {
                                Text(TimeCodes.format(dur))
                                    .font(.caption2.monospacedDigit().weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .padding(10)
                            } else if let badge = work.countBadge?.nonEmpty {
                                Text(badge)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(.black.opacity(0.75), in: Capsule())
                                    .padding(10)
                            }
                        }
                        .frame(height: min(leadH, 240))
                        .meineMediaFrame(cornerRadius: 18)

                        Text(work.title)
                            .font(cardTitleFont(.headline))
                            .foregroundStyle(app.theme.inkColor)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        let sub = cleanSubtitle(for: work)
                        if !sub.isEmpty {
                            Text(sub)
                                .font(.caption)
                                .foregroundStyle(app.theme.secondaryInkColor)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
                    .contentShape(Rectangle())
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.985))
                .contextMenu { workContextMenu(work) }
            }
        }
    }

    // MARK: - 8. Live TV & IPTV Broadcast Rail & Fitted-Logo Tiles

    private var liveBroadcastPill: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(Color.red)
                .frame(width: 6, height: 6)
            Text("LIVE")
                .font(.caption2.weight(.bold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(.black.opacity(0.72), in: Capsule())
    }

    @ViewBuilder
    private func liveTVFeaturedBroadcastRail(_ slice: SourceEditorialPlan.Slice) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(slice.title)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(slice.works) { work in
                        liveTVChannelCard(work, width: 164, logoHeight: 96)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    @ViewBuilder
    private func liveTVChannelCard(_ work: CatalogWork, width: CGFloat?, logoHeight: CGFloat) -> some View {
        let item = work.primaryItem
        let isFav = app.isFavoriteLiveChannel(item.id)
        Button {
            HapticTap.light()
            onOpenRoute(Route.entry(for: work))
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(hex: "#111622"))

                    if let logo = work.coverURL ?? item.coverURL, !logo.isEmpty {
                        CachedCoverImage(
                            urlString: logo,
                            fallbackSymbol: "tv.fill",
                            contentMode: .fit,
                            maxPixelSize: 280
                        )
                        .padding(10)
                        .frame(maxWidth: .infinity, maxHeight: logoHeight)
                    } else {
                        Image(systemName: "tv.fill")
                            .font(.title2)
                            .foregroundStyle(.white.opacity(0.75))
                    }

                    VStack {
                        HStack {
                            if isFav {
                                Image(systemName: "star.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.yellow)
                                    .padding(6)
                            }
                            Spacer()
                            liveBroadcastPill
                                .padding(6)
                        }
                        Spacer()
                    }
                }
                .frame(width: width, height: logoHeight)
                .meineMediaFrame(cornerRadius: 16)

                Text(work.title)
                    .font(cardTitleFont(.caption))
                    .foregroundStyle(app.theme.inkColor)
                    .lineLimit(1)
                    .frame(maxWidth: width ?? .infinity, alignment: .leading)
            }
            .frame(width: width, alignment: .leading)
            .clipped()
            .contentShape(Rectangle())
        }
        .buttonStyle(workCardButtonStyle(for: work))
        .contextMenu {
            Button {
                app.toggleFavoriteLiveChannel(item.id)
            } label: {
                Label(isFav ? "Bỏ kênh yêu thích" : "Đánh dấu kênh yêu thích", systemImage: isFav ? "star.slash" : "star.fill")
            }
            workContextMenu(work)
        }
    }

    // MARK: - 9. Vertical Shorts 9:16 Reel Spotlight Rail

    @ViewBuilder
    private func shortsVerticalSpotlightRail(_ slice: SourceEditorialPlan.Slice) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(slice.title)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(slice.works) { work in
                        verticalReelCard(work, fixedWidth: 126, fixedHeight: 214)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    @ViewBuilder
    private func verticalReelCard(_ work: CatalogWork, fixedWidth: CGFloat?, fixedHeight: CGFloat) -> some View {
        Button {
            HapticTap.light()
            onOpenRoute(Route.entry(for: work))
        } label: {
            ZStack(alignment: .bottomLeading) {
                CachedCoverImage(
                    urlString: work.coverURL ?? work.primaryItem.coverURL,
                    fallbackSymbol: "play.rectangle.on.rectangle.fill",
                    maxPixelSize: 420
                )
                .frame(width: fixedWidth, height: fixedHeight)
                .frame(maxWidth: fixedWidth == nil ? .infinity : nil)
                .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.82)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 3) {
                    if let badge = work.countBadge?.nonEmpty {
                        Text(badge)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(accent.opacity(0.88), in: Capsule())
                    }
                    Text(work.title)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .padding(9)
            }
            .frame(width: fixedWidth, height: fixedHeight)
            .meineMediaFrame(cornerRadius: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(workCardButtonStyle(for: work))
        .contextMenu { workContextMenu(work) }
    }

    // MARK: - Main Infinite-Scroll Tail Collection (Domain-Authentic Aspect & Density)

    @ViewBuilder
    private func mainCollectionSection(_ activePlan: SourceEditorialPlan) -> some View {
        let items = activePlan.mainWorks
        let forcedAspect = source.design?.posterAspect ?? "auto"
        let forcedLayout = source.design?.defaultLayout ?? "auto"
        let forcedCardStyle = source.design?.cardStyle ?? "auto"

        VStack(alignment: .leading, spacing: 12) {
            if !activePlan.upperSlices.isEmpty {
                sectionHeader(activePlan.mainTitle, countBadge: "\(works.count)")
            }

            if forcedLayout == "trackList" || forcedCardStyle == "compactList" {
                trackListTail(items, showRankNumbers: activePlan.profile == .music && activePlan.upperSlices.isEmpty)
            } else if forcedAspect == "wide" || forcedAspect == "landscape" {
                widescreenGridTail(items)
            } else if forcedAspect == "square" {
                squareGridTail(items)
            } else if forcedAspect == "poster" && ![SourceDomainProfile.cinema, .anime, .manga].contains(activePlan.profile) {
                posterGridTail(items, defaultCols: 2, posterHeight: 214)
            } else {
                switch activePlan.profile {
                case .cinema:
                    posterGridTail(items, defaultCols: 2, posterHeight: 214)
                case .anime:
                    posterGridTail(items, defaultCols: 3, posterHeight: 158)
                case .manga:
                    posterGridTail(items, defaultCols: 3, posterHeight: 162)
                case .novel:
                    novelBookshopTail(items)
                case .spokenAudio:
                    squareGridTail(items)
                case .music:
                    musicTailWithCollectionsAndTracks(items)
                case .videoClips:
                    widescreenGridTail(items)
                case .liveTV:
                    liveTVGroupedGridTail(items)
                case .shorts:
                    shortsGridTail(items)
                }
            }
        }
    }

    @ViewBuilder
    private func posterGridTail(_ list: [CatalogWork], defaultCols: Int, posterHeight: CGFloat) -> some View {
        let cols = adaptiveGridColumns(defaultBase: defaultCols)
        let dense = cols.count >= 3
        LazyVGrid(columns: cols, spacing: dense ? 14 : 18) {
            ForEach(Array(list.enumerated()), id: \.element.id) { idx, work in
                Button {
                    HapticTap.light()
                    onOpenRoute(Route.entry(for: work))
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        ZStack(alignment: .topLeading) {
                            CachedCoverImage(
                                urlString: work.coverURL ?? work.primaryItem.coverURL,
                                fallbackSymbol: work.primaryItem.symbol,
                                maxPixelSize: dense ? 320 : 420
                            )
                            .frame(maxWidth: .infinity, minHeight: posterHeight, maxHeight: posterHeight)
                            .clipped()

                            if let badge = work.countBadge?.nonEmpty {
                                Text(badge)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(.black.opacity(0.68), in: Capsule())
                                    .padding(7)
                            }
                        }
                        .frame(height: posterHeight)
                        .meineMediaFrame(cornerRadius: dense ? 13 : 18)

                        Text(work.title)
                            .font(cardTitleFont(dense ? .caption : .subheadline))
                            .foregroundStyle(app.theme.inkColor)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        let sub = cleanSubtitle(for: work)
                        if !sub.isEmpty {
                            Text(sub)
                                .font(.caption2)
                                .foregroundStyle(app.theme.secondaryInkColor)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
                    .contentShape(Rectangle())
                }
                .buttonStyle(workCardButtonStyle(for: work))
                .contextMenu { workContextMenu(work) }
                .onAppear {
                    handleTailPaginationAppear(at: idx, totalTail: list.count)
                }
            }
        }
    }

    @ViewBuilder
    private func novelBookshopTail(_ list: [CatalogWork]) -> some View {
        if viewportWidth >= 700 {
            let cols = [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)]
            LazyVGrid(columns: cols, spacing: 14) {
                ForEach(Array(list.enumerated()), id: \.element.id) { idx, work in
                    novelBookshopRow(work)
                        .onAppear { handleTailPaginationAppear(at: idx, totalTail: list.count) }
                }
            }
        } else {
            LazyVStack(spacing: 12) {
                ForEach(Array(list.enumerated()), id: \.element.id) { idx, work in
                    novelBookshopRow(work)
                        .onAppear { handleTailPaginationAppear(at: idx, totalTail: list.count) }
                }
            }
        }
    }

    @ViewBuilder
    private func novelBookshopRow(_ work: CatalogWork) -> some View {
        let sub = cleanSubtitle(for: work)
        let summary = work.synopsis?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? (work.genres.isEmpty ? nil : work.genres.prefix(3).joined(separator: " · "))

        Button {
            HapticTap.light()
            onOpenRoute(Route.entry(for: work))
        } label: {
            HStack(alignment: .top, spacing: 12) {
                novelBookCoverView(work: work, width: 60, height: 90)

                VStack(alignment: .leading, spacing: 4) {
                    Text(work.title)
                        .font(.system(.subheadline, design: .serif).weight(.bold))
                        .foregroundStyle(app.theme.inkColor)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 6) {
                        if !sub.isEmpty {
                            Text(sub)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(accent)
                                .lineLimit(1)
                        }
                        if let badge = work.countBadge?.nonEmpty {
                            Text(badge)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(app.theme.secondaryInkColor)
                        }
                    }

                    if let summary {
                        Text(summary)
                            .font(.system(.caption, design: .serif))
                            .foregroundStyle(app.theme.secondaryInkColor)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(workCardButtonStyle(for: work, pressScale: 0.985))
        .contextMenu { workContextMenu(work) }
    }

    @ViewBuilder
    private func squareGridTail(_ list: [CatalogWork]) -> some View {
        let cols = adaptiveGridColumns(defaultBase: 2)
        let sideApprox: CGFloat = viewportWidth >= 700 ? 176 : max(140, (viewportWidth - 54) / 2.0)
        LazyVGrid(columns: cols, spacing: 16) {
            ForEach(Array(list.enumerated()), id: \.element.id) { idx, work in
                Button {
                    HapticTap.light()
                    onOpenRoute(Route.entry(for: work))
                } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        ZStack(alignment: .bottomTrailing) {
                            CachedCoverImage(
                                urlString: work.coverURL ?? work.primaryItem.coverURL,
                                fallbackSymbol: "headphones",
                                maxPixelSize: 360
                            )
                            .frame(maxWidth: .infinity, minHeight: sideApprox, maxHeight: sideApprox)
                            .clipped()

                            if let badge = work.countBadge?.nonEmpty {
                                Text(badge)
                                    .font(.caption2.monospacedDigit().weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(.black.opacity(0.68), in: Capsule())
                                    .padding(7)
                            }
                        }
                        .frame(height: sideApprox)
                        .meineMediaFrame(cornerRadius: 18)

                        Text(work.title)
                            .font(cardTitleFont(.subheadline))
                            .foregroundStyle(app.theme.inkColor)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        let sub = cleanSubtitle(for: work)
                        if !sub.isEmpty {
                            Text(sub)
                                .font(.caption)
                                .foregroundStyle(app.theme.secondaryInkColor)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
                    .contentShape(Rectangle())
                }
                .buttonStyle(workCardButtonStyle(for: work))
                .contextMenu { workContextMenu(work) }
                .onAppear { handleTailPaginationAppear(at: idx, totalTail: list.count) }
            }
        }
    }

    @ViewBuilder
    private func musicTailWithCollectionsAndTracks(_ list: [CatalogWork]) -> some View {
        let collections = list.filter(\.shouldOpenDetailView)
        let tracks = list.filter { !$0.shouldOpenDetailView }

        VStack(alignment: .leading, spacing: 16) {
            if !collections.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(collections) { col in
                            Button {
                                HapticTap.light()
                                onOpenRoute(Route.entry(for: col))
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    CachedCoverImage(
                                        urlString: col.coverURL ?? col.primaryItem.coverURL,
                                        fallbackSymbol: "square.stack.fill",
                                        maxPixelSize: 300
                                    )
                                    .frame(width: 144, height: 144)
                                    .meineMediaFrame(cornerRadius: 16)

                                    Text(col.title)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(app.theme.inkColor)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }
                                .frame(width: 144, alignment: .leading)
                                .clipped()
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(workCardButtonStyle(for: col))
                            .contextMenu { workContextMenu(col) }
                        }
                    }
                }
            }

            let targetRows = tracks.isEmpty ? list : tracks
            trackListTail(targetRows, showRankNumbers: plan.upperSlices.isEmpty)
        }
    }

    @ViewBuilder
    private func trackListTail(_ list: [CatalogWork], showRankNumbers: Bool) -> some View {
        let playableItems = list.filter { !$0.shouldOpenDetailView }.map(\.primaryItem)
        LazyVStack(spacing: 9) {
            ForEach(Array(list.enumerated()), id: \.element.id) { idx, work in
                Button {
                    HapticTap.light()
                    if !work.shouldOpenDetailView,
                       let pIdx = playableItems.firstIndex(where: { $0.id == work.primaryItem.id }) {
                        onPlayMusicQueue(playableItems, pIdx, false)
                    } else {
                        onOpenRoute(Route.entry(for: work))
                    }
                } label: {
                    TrackRowView(
                        index: showRankNumbers ? (idx + 1) : 0,
                        sourceID: source.id,
                        item: work.primaryItem,
                        accent: accent,
                        sourceNameBadge: nil,
                        workOverride: work
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(workCardButtonStyle(for: work, pressScale: 0.985))
                .contextMenu { workContextMenu(work) }
                .onAppear { handleTailPaginationAppear(at: idx, totalTail: list.count) }
            }
        }
    }

    @ViewBuilder
    private func widescreenGridTail(_ list: [CatalogWork]) -> some View {
        let cols = adaptiveGridColumns(defaultBase: 2)
        let colCount = CGFloat(max(2, cols.count))
        let cellW = max(148, (viewportWidth - 40 - (colCount - 1) * 12) / colCount)
        let cellH = round(cellW * 9.0 / 16.0)

        LazyVGrid(columns: cols, spacing: 14) {
            ForEach(Array(list.enumerated()), id: \.element.id) { idx, work in
                let isLive = work.primaryItem.isLiveChannel
                Button {
                    HapticTap.light()
                    onOpenRoute(Route.entry(for: work))
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        ZStack(alignment: .bottomTrailing) {
                            WidescreenSmartBackdrop(
                                backdropURL: work.backdropURL,
                                coverURL: work.coverURL ?? work.primaryItem.coverURL,
                                fallbackSymbol: "play.rectangle.fill",
                                width: cellW,
                                height: cellH,
                                maxPixelSize: 420,
                                requireDistinctBackdrop: false
                            )
                            .frame(maxWidth: .infinity, minHeight: cellH, maxHeight: cellH)
                            .clipped()

                            if isLive {
                                liveBroadcastPill
                                    .padding(6)
                            } else if let dur = work.primaryItem.duration, dur > 1 {
                                Text(TimeCodes.format(dur))
                                    .font(.caption2.monospacedDigit().weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                    .padding(6)
                            } else if let badge = work.countBadge?.nonEmpty {
                                Text(badge)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.black.opacity(0.72), in: Capsule())
                                    .padding(6)
                            }
                        }
                        .frame(height: cellH)
                        .meineMediaFrame(cornerRadius: 14)

                        Text(work.title)
                            .font(cardTitleFont(.caption))
                            .foregroundStyle(app.theme.inkColor)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        let sub = cleanSubtitle(for: work)
                        if !sub.isEmpty {
                            Text(sub)
                                .font(.caption2)
                                .foregroundStyle(app.theme.secondaryInkColor)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
                    .contentShape(Rectangle())
                }
                .buttonStyle(workCardButtonStyle(for: work))
                .contextMenu { workContextMenu(work) }
                .onAppear { handleTailPaginationAppear(at: idx, totalTail: list.count) }
            }
        }
    }

    @ViewBuilder
    private func liveTVGroupedGridTail(_ list: [CatalogWork]) -> some View {
        let groups: [String] = {
            var out: [String] = ["Tất cả"]
            if list.contains(where: { app.isFavoriteLiveChannel($0.primaryItem.id) }) {
                out.append("Yêu thích ★")
            }
            var seen = Set<String>()
            for w in list {
                let g = (w.genres.first ?? CatalogWorkGrouper.stripInternalNoiseTokens(from: w.subtitle))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !g.isEmpty, g.count <= 28, seen.insert(g).inserted {
                    out.append(g)
                    if out.count >= 16 { break }
                }
            }
            return out
        }()

        let filtered: [CatalogWork] = {
            if selectedLiveTVGroup == "Tất cả" { return list }
            if selectedLiveTVGroup == "Yêu thích ★" {
                return list.filter { app.isFavoriteLiveChannel($0.primaryItem.id) }
            }
            return list.filter { w in
                w.genres.contains(selectedLiveTVGroup) || w.subtitle.contains(selectedLiveTVGroup)
            }
        }()

        let cols = adaptiveGridColumns(defaultBase: 3)

        VStack(alignment: .leading, spacing: 12) {
            if groups.count >= 3 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(groups, id: \.self) { grp in
                            let picked = selectedLiveTVGroup == grp
                            Button {
                                HapticTap.selection()
                                selectedLiveTVGroup = grp
                            } label: {
                                Text(grp)
                                    .font(.caption.weight(picked ? .bold : .medium))
                                    .foregroundStyle(picked ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 38)
                                    .background(picked ? AnyShapeStyle(accent) : AnyShapeStyle(app.theme.chipUnselectedFill), in: Capsule())
                                    .overlay(Capsule().strokeBorder(picked ? Color.clear : app.theme.chipBorderColor, lineWidth: 0.7))
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            LazyVGrid(columns: cols, spacing: 12) {
                ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, work in
                    liveTVChannelCard(work, width: nil, logoHeight: 82)
                        .onAppear { handleTailPaginationAppear(at: idx, totalTail: filtered.count) }
                }
            }
        }
    }

    @ViewBuilder
    private func shortsGridTail(_ list: [CatalogWork]) -> some View {
        let cols = adaptiveGridColumns(defaultBase: 3)
        let cardH: CGFloat = viewportWidth >= 700 ? 236 : 196
        LazyVGrid(columns: cols, spacing: 10) {
            ForEach(Array(list.enumerated()), id: \.element.id) { idx, work in
                verticalReelCard(work, fixedWidth: nil, fixedHeight: cardH)
                    .onAppear { handleTailPaginationAppear(at: idx, totalTail: list.count) }
            }
        }
    }

    // MARK: - Pagination & Context Menu Helpers

    private func handleTailPaginationAppear(at tailIdx: Int, totalTail: Int) {
        let upperConsumed = max(0, works.count - totalTail)
        let globalIdx = upperConsumed + tailIdx
        onPrefetchIndex?(globalIdx, works.count)
        if tailIdx >= max(0, totalTail - 4) {
            onNearEnd?()
        }
    }

    @ViewBuilder
    private func workContextMenu(_ work: CatalogWork) -> some View {
        let item = work.primaryItem
        let inVault = app.vault.contains(where: { $0.sourceID == source.id && $0.itemID == item.id })
        Button {
            onOpenRoute(Route.entry(for: work))
        } label: {
            Label(work.shouldOpenDetailView ? "Xem chi tiết" : "Mở ngay", systemImage: "play.circle")
        }
        SourceDownloadContextMenuItems(sourceID: source.id, work: work)
        Divider()
        Button {
            app.toggleVault(sourceID: source.id, item: item)
        } label: {
            Label(inVault ? "Bỏ khỏi Thư viện" : "Lưu vào Thư viện", systemImage: inVault ? "bookmark.slash" : "bookmark")
        }
        Button {
            onAddToPlaylist(source.id, item)
        } label: {
            Label("Thêm vào Danh sách phát", systemImage: "text.badge.plus")
        }
    }
}
