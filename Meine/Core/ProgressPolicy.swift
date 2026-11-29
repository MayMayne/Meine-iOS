import Foundation

struct ResumeDecision: Equatable, Sendable {
    enum Action: Equatable, Sendable {
        case resume(from: Duration, toast: String)
        case restart
        case restoreMangaPaged(Int)
        case restoreWebtoon(yOffset: Double)
        case restoreNovel(chapterID: String, paragraphIndex: Int)
        case restoreMusic(seconds: Double, trackID: String, repeatMode: RepeatMode, shuffle: Bool)
        case none
    }
    var action: Action
}

enum ResumePolicy {
    static let autosaveInterval: TimeInterval = 5.0
    static let minResumeSeconds: TimeInterval = 10
    static let completionRatio: Double = 0.90

    static func decide(snapshot: ProgressSnapshot, nowPlayingDuration: Duration?) -> ResumeDecision {
        switch snapshot.payload {
        case .cinema(let current, let storedDuration, let completed):
            let duration = nowPlayingDuration ?? storedDuration
            let currentSeconds = seconds(current)
            let durationSeconds = seconds(duration)
            let ratio = durationSeconds > 0 ? currentSeconds / durationSeconds : 0
            if completed || ratio >= completionRatio {
                return ResumeDecision(action: .restart)
            }
            if currentSeconds > minResumeSeconds {
                let toast = "Đã tiếp tục phát từ \(TimeCodes.format(current))"
                return ResumeDecision(action: .resume(from: current, toast: toast))
            }
            return ResumeDecision(action: .restart)
        case .music(let seconds, let trackID, let repeatMode, let shuffle):
            return ResumeDecision(action: .restoreMusic(seconds: seconds, trackID: trackID, repeatMode: repeatMode, shuffle: shuffle))
        case .mangaPaged(let page, _):
            return ResumeDecision(action: .restoreMangaPaged(page))
        case .mangaWebtoon(let yOffset):
            return ResumeDecision(action: .restoreWebtoon(yOffset: yOffset))
        case .novel(let chapterID, let paragraphIndex, _):
            return ResumeDecision(action: .restoreNovel(chapterID: chapterID, paragraphIndex: paragraphIndex))
        }
    }

    static func musicResumeToast(seconds: Double, duration: Double) -> String? {
        guard seconds > minResumeSeconds else { return nil }
        if duration > 0 && seconds / duration >= completionRatio { return nil }
        return "Đã tiếp tục phát từ \(TimeCodes.format(seconds))"
    }

    static func markCompleted(current: Double, duration: Double) -> Bool {
        guard duration > 0 else { return false }
        return current / duration >= completionRatio
    }

    private static func seconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}

enum TimeCodes {
    static func format(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%02d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    static func format(_ duration: Duration) -> String {
        let parts = duration.components
        let seconds = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
        return format(seconds)
    }
}

enum EdgeDeadzone {
    static let margin: CGFloat = 24
    static let tan60: CGFloat = 1.732

    static func brightnessZone(width: CGFloat) -> ClosedRange<CGFloat> {
        let upper = max(margin, width * 0.35)
        return margin ... upper
    }

    static func volumeZone(width: CGFloat) -> ClosedRange<CGFloat> {
        let upper = max(margin, width - margin)
        let lower = min(upper, width * 0.65)
        return lower ... upper
    }

    static func isVerticalLock(dx: CGFloat, dy: CGFloat) -> Bool {
        abs(dy) > abs(dx) * tan60
    }
}

enum AudioSessionPolicy: Equatable, Sendable {
    case videoExclusive
    case music
    case ttsSolo
    case ttsDuckedMusic
}

protocol AudioSessionCoordinating: AnyObject, Sendable {
    func request(_ policy: AudioSessionPolicy) async
}

enum PhoneticMiddleware {
    static let bundled: [String: String] = [
        "ko": "không",
        "k": "không",
        "kh": "không",
        "dc": "được",
        "đc": "được",
        "mk": "mình",
        "mik": "mình",
        "t": "tao",
        "m": "mày",
        "vs": "với",
        "j": "gì",
        "r": "rồi",
        "ntn": "như thế nào",
        "cx": "cũng",
        "mn": "mọi người",
        "ng": "người",
        "bn": "bạn",
        "sp": "sư phụ",
        "đt": "điện thoại"
    ]

    static func rewrite(_ raw: String, customRules: [PhoneticRule] = []) -> String {
        var text = raw
        // Apply multi-word / proper noun custom rules first (case-insensitive boundary match)
        for rule in customRules where !rule.source.isEmpty {
            let escaped = NSRegularExpression.escapedPattern(for: rule.source)
            let pattern = "(?i)(?<![\\p{L}\\p{N}])\(escaped)(?![\\p{L}\\p{N}])"
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(location: 0, length: (text as NSString).length)
                text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: NSRegularExpression.escapedTemplate(for: rule.replacement))
            }
        }
        let pattern = #"\b[\p{L}\p{N}]+\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let ns = text as NSString
        var output = text
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).reversed()
        for match in matches {
            let word = ns.substring(with: match.range)
            let key = word.lowercased()
            guard let mapped = bundled[key] else { continue }
            let replacement = word.first?.isUppercase == true ? mapped.capitalized : mapped
            if let range = Range(match.range, in: output) {
                output.replaceSubrange(range, with: replacement)
            }
        }
        return output
    }
}

enum ReplayGainDSP {
    /// Target integrated loudness per EBU R128 (-14 LUFS consumer mobile target).
    static let targetLUFS: Float = -14.0

    /// Converts an estimated RMS amplitude (0...1) into a clamped linear gain factor
    /// approximating EBU R128 loudness normalization without clipping.
    static func linearGain(rms: Float, peak: Float = 0.98) -> Float {
        guard rms > 0.0001 else { return 1.0 }
        let estimatedLUFS = 20.0 * log10f(rms) - 0.691
        let deltaDB = min(12.0, max(-12.0, targetLUFS - estimatedLUFS))
        var gain = powf(10.0, deltaDB / 20.0)
        if peak > 0.001, gain * peak > 0.98 {
            gain = 0.98 / peak
        }
        return min(max(gain, 0.2), 2.5)
    }

    static func dBGain(rms: Float, peak: Float = 0.98) -> Float {
        let g = linearGain(rms: rms, peak: peak)
        return 20.0 * log10f(max(g, 0.001))
    }
}
