import SwiftUI
import UIKit
import WebKit

/// Quality level reported by an embedded web video player (e.g. JWPlayer / HLS.js).
struct WebVideoQualityLevel: Identifiable, Hashable, Sendable {
    let id: Int
    let label: String
    let height: Int
}

/// Two-world (`WKContentWorld.defaultClient` + `WKFrameInfo`) controller bridging an embedded HTML5/JWPlayer
/// video (including cross-origin MSE iframes like `streamfree.vip`) to Meine's native Cinema Player HUD
/// without touching `.page` globals or `MediaSource`/`SourceBuffer`.
@MainActor
@Observable
final class CinemaWebVideoBridge {
    static let bridgeHandlerName = "meineWebBridge"

    var isReady: Bool = false
    var isPlaying: Bool = false
    var isBuffering: Bool = false
    var currentTime: Double = 0
    var duration: Double = 0
    var bufferedEnd: Double = 0
    var playbackRate: Float = 1.0
    var videoWidth: Int = 0
    var videoHeight: Int = 0
    var qualityLevels: [WebVideoQualityLevel] = []
    var activeQualityIndex: Int = -1
    var activeCaptionText: String = ""
    var requiresInteractiveWebControls: Bool = false
    var chromelessEnabled: Bool = true
    var aspectMode: CinemaAspectMode = .fit

    @ObservationIgnored weak var webView: WKWebView?
    @ObservationIgnored var activeFrameInfo: WKFrameInfo?
    @ObservationIgnored var bestFrameScore: Int = -1
    @ObservationIgnored var pendingResumeSeconds: Double?
    @ObservationIgnored var didApplyPendingResume: Bool = false
    @ObservationIgnored var desiredRate: Float = 1.0
    @ObservationIgnored var suppressNativeCaptions: Bool = false
    @ObservationIgnored var onPlaybackEnded: (() -> Void)?
    @ObservationIgnored var onStateUpdated: (() -> Void)?
    @ObservationIgnored var onChallengeDetected: (() -> Void)?
    @ObservationIgnored private var pendingSeekContinuation: CheckedContinuation<Void, Never>?
    @ObservationIgnored private var lastQualityPollAt: Date = .distantPast
    /// v5.46 — "Pristine" mode for anti-tamper MSE embed hosts (`streamfree.vip` / Hydrax / Abyss / short.ink).
    /// Their obfuscated VM freezes `MediaSource`/`SourceBuffer` and silently stops feeding segments (video plays
    /// the first buffered seconds then halts) as soon as it notices foreign DOM/CSS mutations or `.page`-world
    /// calls into its decoy `jwplayer()`. In this mode Meine NEVER touches their DOM/styles/text tracks nor their
    /// page world: control goes exclusively through the native `HTMLMediaElement` API from the isolated
    /// `.defaultClient` world, and aspect/zoom is applied on Meine's own wrapper `<iframe>` from outside.
    @ObservationIgnored var antiTamperPassive: Bool = false
    @ObservationIgnored private var didPassiveAutoKick: Bool = false
    @ObservationIgnored private var lastPassiveAspectSignature: String = ""

    /// True when the active video frame (or the loaded target) belongs to a protected MSE anti-tamper host.
    var isPassiveFrame: Bool {
        if antiTamperPassive { return true }
        if let host = activeFrameInfo?.securityOrigin.host, !host.isEmpty {
            return CinemaWebPlayerView.isMSEWebSocketEmbedHost(host)
        }
        return false
    }

    func resetForNewLoad(resumeAt: Double? = nil) {
        if let cont = pendingSeekContinuation {
            pendingSeekContinuation = nil
            cont.resume()
        }
        isReady = false
        isPlaying = false
        isBuffering = false
        currentTime = max(0, resumeAt ?? 0)
        duration = 0
        bufferedEnd = 0
        videoWidth = 0
        videoHeight = 0
        qualityLevels = []
        activeQualityIndex = -1
        activeCaptionText = ""
        requiresInteractiveWebControls = false
        activeFrameInfo = nil
        bestFrameScore = -1
        pendingResumeSeconds = (resumeAt ?? 0) > 2.0 ? resumeAt : nil
        didApplyPendingResume = false
        lastQualityPollAt = .distantPast
        didPassiveAutoKick = false
        lastPassiveAspectSignature = ""
    }

    func handleBridgeMessage(_ body: [String: Any], frameInfo: WKFrameInfo, webView: WKWebView?) {
        if let webView { self.webView = webView }
        let msgType = (body["type"] as? String) ?? ""

        if msgType == "challenge_detected" {
            if !requiresInteractiveWebControls {
                requiresInteractiveWebControls = true
                applyWebViewInteractivity()
                onChallengeDetected?()
            }
            return
        }

        guard msgType == "state" || msgType == "seeked" || msgType == "ended" else { return }

        let vw = (body["vw"] as? Int) ?? Int((body["vw"] as? Double) ?? 0)
        let vh = (body["vh"] as? Int) ?? Int((body["vh"] as? Double) ?? 0)
        let dur = (body["duration"] as? Double) ?? 0
        let ct = (body["currentTime"] as? Double) ?? 0
        let readyState = (body["readyState"] as? Int) ?? 0

        // Tie-break multiple video frames: prefer largest pixel area + real VOD duration (> 15s),
        // preventing 1x1 tracker or short pre-roll ad elements from hijacking control.
        let areaScore = vw * vh
        let durationBonus = (dur.isFinite && dur > 15) ? 10_000_000 : ((dur.isFinite && dur > 0) ? 1_000_000 : 0)
        let readyBonus = readyState >= 2 ? 500_000 : (readyState >= 1 ? 100_000 : 0)
        let frameScore = durationBonus + readyBonus + areaScore

        let sameFrame: Bool = {
            guard let cur = activeFrameInfo else { return false }
            return cur.isMainFrame == frameInfo.isMainFrame
                && cur.request.url?.absoluteString == frameInfo.request.url?.absoluteString
        }()

        if activeFrameInfo == nil || sameFrame || frameScore > bestFrameScore {
            activeFrameInfo = frameInfo
            bestFrameScore = max(frameScore, sameFrame ? frameScore : bestFrameScore)
        } else if !sameFrame {
            return
        }

        let playing = (body["playing"] as? Bool) ?? false
        let buffering = (body["buffering"] as? Bool) ?? false
        let bufEnd = (body["bufferedEnd"] as? Double) ?? 0
        let rate = Float((body["rate"] as? Double) ?? Double(playbackRate))
        let caption = (body["caption"] as? String) ?? ""

        let becameReady = !isReady && (readyState >= 1 || (dur.isFinite && dur > 0) || ct > 0.05)
        let dimsChanged = vw > 0 && vh > 0 && (vw != videoWidth || vh != videoHeight)
        if vw > 0 && vh > 0 {
            videoWidth = vw
            videoHeight = vh
        }
        if becameReady {
            isReady = true
            applyChromelessAndAspectNow()
            applyWebViewInteractivity()
        } else if dimsChanged && isPassiveFrame {
            applyPassiveWrapperAspect()
        }
        if dur.isFinite && dur > 0 {
            duration = dur
        }
        if ct.isFinite && ct >= 0 {
            currentTime = ct
        }
        if bufEnd.isFinite && bufEnd >= 0 {
            bufferedEnd = bufEnd
        }
        isPlaying = playing
        isBuffering = buffering && !playing
        if rate.isFinite && rate > 0.1 {
            playbackRate = rate
        }
        if activeCaptionText != caption {
            activeCaptionText = caption
        }

        if msgType == "seeked", let cont = pendingSeekContinuation {
            pendingSeekContinuation = nil
            cont.resume()
        }

        // Passive anti-tamper hosts: one native `HTMLMediaElement.play()` kick from the isolated world once the
        // media is ready but still idle (their own player may not autostart inside an iframe). Never `.page` calls.
        if isPassiveFrame, isReady, !playing, !didPassiveAutoKick, readyState >= 2, ct < 0.5, !requiresInteractiveWebControls {
            didPassiveAutoKick = true
            playDOMFallback()
        }

        // Apply saved resume timestamp once the video reports valid metadata/duration
        if !didApplyPendingResume,
           let resume = pendingResumeSeconds,
           resume > 2.0,
           isReady,
           (duration <= 0 || resume < duration - 5.0) {
            didApplyPendingResume = true
            pendingResumeSeconds = nil
            seek(to: resume)
        }

        // Keep user-selected playback rate pinned even if JWPlayer resets rate on play/ABR switch
        if isReady && playing && abs(desiredRate - 1.0) > 0.01 && abs(playbackRate - desiredRate) > 0.04 {
            setRate(desiredRate)
        }

        // Lazily poll JWPlayer / HLS.js quality levels once video is ready (never on passive anti-tamper hosts)
        if isReady && !isPassiveFrame && qualityLevels.isEmpty && Date().timeIntervalSince(lastQualityPollAt) >= 4.0 {
            lastQualityPollAt = Date()
            pollQualityLevels()
        }

        onStateUpdated?()

        if msgType == "ended" || (body["ended"] as? Bool) == true {
            isPlaying = false
            isBuffering = false
            onPlaybackEnded?()
        }
    }

    func applyWebViewInteractivity() {
        guard let webView else { return }
        let interactive = !chromelessEnabled || requiresInteractiveWebControls || !isReady
        webView.isUserInteractionEnabled = interactive
        webView.scrollView.isScrollEnabled = interactive
        webView.scrollView.bounces = interactive
        webView.scrollView.pinchGestureRecognizer?.isEnabled = interactive
    }

    func setChromeless(_ enabled: Bool) {
        chromelessEnabled = enabled
        applyChromelessAndAspectNow()
        applyWebViewInteractivity()
    }

    func setAspectMode(_ mode: CinemaAspectMode) {
        aspectMode = mode
        applyChromelessAndAspectNow()
    }

    func setSuppressNativeCaptions(_ suppress: Bool) {
        suppressNativeCaptions = suppress
        guard let webView, !isPassiveFrame else { return }
        let js = """
        try {
          var v = window.__meinePickVideo ? window.__meinePickVideo() : document.querySelector('video');
          if (v && v.textTracks) {
            for (var i = 0; i < v.textTracks.length; i++) {
              if (suppress && v.textTracks[i].mode === 'showing') {
                v.textTracks[i].mode = 'hidden';
              }
            }
          }
        } catch(e) {}
        """
        webView.callAsyncJavaScript(js, arguments: ["suppress": suppress], in: activeFrameInfo, in: .defaultClient, completionHandler: nil)
    }

    func applyChromelessAndAspectNow() {
        guard let webView else { return }
        let chromeless = chromelessEnabled && !requiresInteractiveWebControls
        let aspectKey: String = {
            switch aspectMode {
            case .fit: return "fit"
            case .smartCrop: return "smartCrop"
            case .fill: return "fill"
            case .stretch: return "stretch"
            case .ratio4x3, .ratio5x4, .ratio16x9, .ratio16x10, .ratio18x9, .ratio21x9, .ratio239x1:
                return aspectMode.rawValue
            }
        }()

        // 1) Toggle full-bleed class on outer wrapper HTML (portrait 16:9 box vs full-screen chromeless)
        let wrapperJS = """
        try {
          if (document.body) {
            if (chromeless) document.body.classList.add('meine-chromeless');
            else document.body.classList.remove('meine-chromeless');
          }
        } catch(e) {}
        """
        webView.callAsyncJavaScript(wrapperJS, arguments: ["chromeless": chromeless], in: nil, in: .defaultClient, completionHandler: nil)

        // Passive anti-tamper hosts: zero in-frame mutations — zoom Meine's own wrapper <iframe> from the outside.
        if isPassiveFrame {
            lastPassiveAspectSignature = ""
            applyPassiveWrapperAspect()
            return
        }

        // 2) Toggle chromeless stylesheet + aspect transform inside the active video frame (0ms, zero reload!)
        let frameJS = """
        try {
          if (typeof window.__meineApplyChromeless === 'function') {
            window.__meineApplyChromeless(chromeless, aspectKey);
          }
        } catch(e) {}
        """
        webView.callAsyncJavaScript(
            frameJS,
            arguments: ["chromeless": chromeless, "aspectKey": aspectKey],
            in: activeFrameInfo,
            in: .defaultClient,
            completionHandler: nil
        )
    }

    /// Computes the fill / smart-crop zoom natively (from reported `videoWidth`/`videoHeight` and the WebView bounds)
    /// and applies it as a CSS transform on Meine's wrapper `<iframe>` in the top-level wrapper document, which a
    /// cross-origin anti-tamper embed can neither observe nor detect (its own viewport size never changes).
    func applyPassiveWrapperAspect() {
        guard let webView else { return }
        let chromeless = chromelessEnabled && !requiresInteractiveWebControls
        let bounds = webView.bounds.size
        var scale: Double = 1.0
        if chromeless, videoWidth > 0, videoHeight > 0, bounds.width > 1, bounds.height > 1 {
            let viewAR = Double(bounds.width / bounds.height)
            let vidAR = Double(videoWidth) / Double(videoHeight)
            let coverOverContain = max(viewAR / vidAR, vidAR / viewAR)
            switch aspectMode {
            case .fit: scale = 1.0
            case .smartCrop: scale = min(coverOverContain, 1.18)
            case .fill, .stretch: scale = coverOverContain
            case .ratio4x3, .ratio5x4, .ratio16x9, .ratio16x10, .ratio18x9, .ratio21x9, .ratio239x1:
                if let explicit = aspectMode.explicitAspectRatio {
                    scale = max(1.0, min(coverOverContain, max(Double(explicit) / vidAR, vidAR / Double(explicit))))
                } else {
                    scale = 1.0
                }
            }
        }
        if !scale.isFinite || scale < 1.0 { scale = 1.0 }
        let signature = String(format: "%.3f|%ld|%.0fx%.0f", scale, chromeless ? 1 : 0, Double(bounds.width), Double(bounds.height))
        guard signature != lastPassiveAspectSignature else { return }
        lastPassiveAspectSignature = signature
        let js = """
        try {
          var frames = document.querySelectorAll('body > iframe');
          for (var i = 0; i < frames.length; i++) {
            var f = frames[i];
            f.style.transformOrigin = '50% 50%';
            f.style.transition = 'transform 0.22s ease';
            f.style.transform = (s > 1.001) ? ('scale(' + s.toFixed(3) + ')') : 'none';
          }
        } catch(e) {}
        """
        webView.callAsyncJavaScript(js, arguments: ["s": scale], in: nil, in: .defaultClient, completionHandler: nil)
    }

    func kickstartAutoplay() {
        guard let webView else { return }
        if isPassiveFrame {
            // Never reach into the anti-tamper page world; the bridge auto-kicks natively once media is ready.
            if activeFrameInfo != nil, !didPassiveAutoKick, isReady {
                didPassiveAutoKick = true
                playDOMFallback()
            }
            return
        }
        // Read/command-only .page invocation for JWPlayer (zero global mutations)
        let jwJS = """
        try {
          if (typeof jwplayer === 'function') {
            var p = jwplayer();
            if (p && typeof p.play === 'function') { p.play(true); return true; }
          }
        } catch(e) {}
        return false;
        """
        webView.callAsyncJavaScript(jwJS, arguments: [:], in: activeFrameInfo, in: .page) { [weak self] result in
            let handled = (try? result.get() as? Bool) ?? false
            if !handled {
                Task { @MainActor [weak self] in
                    self?.playDOMFallback()
                }
            }
        }
    }

    func play() {
        guard let webView else { return }
        isPlaying = true
        if isPassiveFrame {
            playDOMFallback()
            return
        }
        let jwJS = """
        try {
          if (typeof jwplayer === 'function') {
            var p = jwplayer();
            if (p && typeof p.play === 'function') { p.play(true); return true; }
          }
        } catch(e) {}
        return false;
        """
        webView.callAsyncJavaScript(jwJS, arguments: [:], in: activeFrameInfo, in: .page) { [weak self] result in
            let handled = (try? result.get() as? Bool) ?? false
            if !handled {
                Task { @MainActor [weak self] in
                    self?.playDOMFallback()
                }
            }
        }
    }

    private func playDOMFallback() {
        guard let webView else { return }
        let js = """
        try {
          var v = window.__meinePickVideo ? window.__meinePickVideo() : document.querySelector('video');
          if (v) {
            var pr = v.play();
            if (pr && typeof pr.catch === 'function') {
              pr.catch(function() { try { v.muted = true; v.play(); } catch(e2) {} });
            }
          }
        } catch(e) {}
        """
        webView.callAsyncJavaScript(js, arguments: [:], in: activeFrameInfo, in: .defaultClient, completionHandler: nil)
    }

    func pause() {
        guard let webView else { return }
        isPlaying = false
        if isPassiveFrame {
            pauseDOMFallback()
            return
        }
        let jwJS = """
        try {
          if (typeof jwplayer === 'function') {
            var p = jwplayer();
            if (p && typeof p.pause === 'function') { p.pause(true); return true; }
          }
        } catch(e) {}
        return false;
        """
        webView.callAsyncJavaScript(jwJS, arguments: [:], in: activeFrameInfo, in: .page) { [weak self] result in
            let handled = (try? result.get() as? Bool) ?? false
            if !handled {
                Task { @MainActor [weak self] in
                    self?.pauseDOMFallback()
                }
            }
        }
    }

    private func pauseDOMFallback() {
        guard let webView else { return }
        let js = """
        try {
          var v = window.__meinePickVideo ? window.__meinePickVideo() : document.querySelector('video');
          if (v) { v.pause(); }
        } catch(e) {}
        """
        webView.callAsyncJavaScript(js, arguments: [:], in: activeFrameInfo, in: .defaultClient, completionHandler: nil)
    }

    func seek(to seconds: Double) {
        guard let webView else { return }
        let safe = seconds.isFinite ? max(0, seconds) : 0
        currentTime = safe
        if isPassiveFrame {
            seekDOMFallback(to: safe)
            return
        }
        // Prioritize jwplayer().seek(t) so streamfree.vip's custom MSE bytecode provider fetches the target segment cleanly
        let jwJS = """
        try {
          if (typeof jwplayer === 'function') {
            var p = jwplayer();
            if (p && typeof p.seek === 'function') { p.seek(t); return true; }
          }
        } catch(e) {}
        return false;
        """
        webView.callAsyncJavaScript(jwJS, arguments: ["t": safe], in: activeFrameInfo, in: .page) { [weak self] result in
            let handled = (try? result.get() as? Bool) ?? false
            if !handled {
                Task { @MainActor [weak self] in
                    self?.seekDOMFallback(to: safe)
                }
            }
        }
    }

    private func seekDOMFallback(to seconds: Double) {
        guard let webView else { return }
        let js = """
        try {
          var v = window.__meinePickVideo ? window.__meinePickVideo() : document.querySelector('video');
          if (v) { v.currentTime = t; }
        } catch(e) {}
        """
        webView.callAsyncJavaScript(js, arguments: ["t": seconds], in: activeFrameInfo, in: .defaultClient, completionHandler: nil)
    }

    func seekAsync(to seconds: Double) async {
        if let prev = pendingSeekContinuation {
            pendingSeekContinuation = nil
            prev.resume()
        }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            pendingSeekContinuation = cont
            seek(to: seconds)
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                if let pending = self?.pendingSeekContinuation {
                    self?.pendingSeekContinuation = nil
                    pending.resume()
                }
            }
        }
    }

    func setRate(_ rate: Float) {
        let clamped = min(max(rate, 0.25), 3.0)
        desiredRate = clamped
        playbackRate = clamped
        guard let webView else { return }
        if isPassiveFrame {
            let passiveJS = """
            try {
              var v = window.__meinePickVideo ? window.__meinePickVideo() : document.querySelector('video');
              if (v) { v.playbackRate = r; }
            } catch(e) {}
            """
            webView.callAsyncJavaScript(passiveJS, arguments: ["r": Double(clamped)], in: activeFrameInfo, in: .defaultClient, completionHandler: nil)
            return
        }
        let jwJS = """
        try {
          if (typeof jwplayer === 'function') {
            var p = jwplayer();
            if (p && typeof p.setPlaybackRate === 'function') { p.setPlaybackRate(r); }
          }
        } catch(e) {}
        """
        webView.callAsyncJavaScript(jwJS, arguments: ["r": Double(clamped)], in: activeFrameInfo, in: .page, completionHandler: nil)
        let domJS = """
        try {
          var v = window.__meinePickVideo ? window.__meinePickVideo() : document.querySelector('video');
          if (v) { v.playbackRate = r; }
        } catch(e) {}
        """
        webView.callAsyncJavaScript(domJS, arguments: ["r": Double(clamped)], in: activeFrameInfo, in: .defaultClient, completionHandler: nil)
    }

    func pollQualityLevels() {
        guard let webView, !isPassiveFrame else { return }
        let js = """
        try {
          if (typeof jwplayer === 'function') {
            var p = jwplayer();
            if (p && typeof p.getQualityLevels === 'function') {
              var lvls = p.getQualityLevels() || [];
              var cur = typeof p.getCurrentQuality === 'function' ? p.getCurrentQuality() : -1;
              return {
                active: cur,
                levels: lvls.map(function(l, i) {
                  return { id: i, label: String((l && (l.label || (l.height ? (l.height + 'p') : ''))) || ('Mức ' + (i + 1))), height: Number((l && l.height) || 0) };
                })
              };
            }
          }
        } catch(e) {}
        return null;
        """
        webView.callAsyncJavaScript(js, arguments: [:], in: activeFrameInfo, in: .page) { [weak self] result in
            guard let dict = try? result.get() as? [String: Any],
                  let rawLevels = dict["levels"] as? [[String: Any]] else { return }
            let parsed: [WebVideoQualityLevel] = rawLevels.compactMap { row in
                guard let id = row["id"] as? Int, let label = row["label"] as? String else { return nil }
                let h = (row["height"] as? Int) ?? 0
                return WebVideoQualityLevel(id: id, label: label, height: h)
            }
            let active = (dict["active"] as? Int) ?? -1
            Task { @MainActor [weak self] in
                guard let self, parsed.count > 1 else { return }
                self.qualityLevels = parsed
                self.activeQualityIndex = active
            }
        }
    }

    func setQuality(index: Int) {
        activeQualityIndex = index
        guard let webView, !isPassiveFrame else { return }
        let js = """
        try {
          if (typeof jwplayer === 'function') {
            var p = jwplayer();
            if (p && typeof p.setCurrentQuality === 'function') { p.setCurrentQuality(idx); }
          }
        } catch(e) {}
        """
        webView.callAsyncJavaScript(js, arguments: ["idx": index], in: activeFrameInfo, in: .page, completionHandler: nil)
    }

    /// Attempts HTML5 Picture-in-Picture and verifies after 250ms whether iOS WebKit accepted it.
    func requestPictureInPicture() async -> Bool {
        guard let webView else { return false }
        let js = """
        try {
          var v = window.__meinePickVideo ? window.__meinePickVideo() : document.querySelector('video');
          if (!v) return 'no_video';
          if (typeof v.webkitSupportsPresentationMode === 'function' && v.webkitSupportsPresentationMode('picture-in-picture')) {
            var next = (v.webkitPresentationMode === 'picture-in-picture') ? 'inline' : 'picture-in-picture';
            v.webkitSetPresentationMode(next);
            return 'invoked';
          }
          return 'unsupported';
        } catch(e) { return 'error'; }
        """
        _ = try? await webView.callAsyncJavaScript(js, arguments: [:], in: activeFrameInfo, contentWorld: .defaultClient)
        try? await Task.sleep(nanoseconds: 250_000_000)
        let verifyJS = """
        try {
          var v = window.__meinePickVideo ? window.__meinePickVideo() : document.querySelector('video');
          return !!(v && v.webkitPresentationMode === 'picture-in-picture');
        } catch(e) { return false; }
        """
        let active = (try? await webView.callAsyncJavaScript(verifyJS, arguments: [:], in: activeFrameInfo, contentWorld: .defaultClient) as? Bool) ?? false
        return active
    }

    func captureSnapshot() async -> UIImage? {
        guard let webView else { return nil }
        let cfg = WKSnapshotConfiguration()
        cfg.afterScreenUpdates = false
        return await withCheckedContinuation { cont in
            webView.takeSnapshot(with: cfg) { image, _ in
                cont.resume(returning: image)
            }
        }
    }

    /// Passive DOM/CSS/Event observer script injected strictly into `WKContentWorld.defaultClient`
    /// so it is 100% invisible to `.page` MSE anti-tamper VMs (`streamfree.vip` / Hydrax).
    static func buildDefaultClientBridgeJS(chromeless: Bool, aspectKey: String) -> String {
        let chromelessFlag = chromeless ? "true" : "false"
        let escapedAspect = aspectKey.replacingOccurrences(of: "'", with: "")
        return """
        (function(){
          try {
            if (window.__meineClientBridgeInstalled) return;
            window.__meineClientBridgeInstalled = true;

            var handlerName = '\(bridgeHandlerName)';
            var post = function(payload) {
              try {
                if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers[handlerName]) {
                  window.webkit.messageHandlers[handlerName].postMessage(payload);
                }
              } catch(e) {}
            };

            function isChallengeFrame() {
              try {
                var h = (location.hostname || '').toLowerCase();
                if (h.indexOf('challenges.cloudflare') !== -1 || h.indexOf('recaptcha') !== -1 || h.indexOf('hcaptcha') !== -1) return true;
                if (document.querySelector('.cf-turnstile, #cf-challenge-running, iframe[src*="challenges.cloudflare"], iframe[src*="recaptcha"], iframe[src*="hcaptcha"]')) return true;
              } catch(e) {}
              return false;
            }

            if (isChallengeFrame()) {
              post({ type: 'challenge_detected' });
              return;
            }

            var currentChromeless = \(chromelessFlag);
            var currentAspect = '\(escapedAspect)';
            // v5.46 pristine mode: anti-tamper MSE hosts (streamfree / Hydrax / Abyss / short.ink) must never see
            // a single foreign DOM/CSS/text-track mutation — observe & control the native media element only.
            var __meineHost = (location.hostname || '').toLowerCase();
            var passive = (
              __meineHost.indexOf('streamfree.') !== -1 ||
              __meineHost.indexOf('strmfree.') !== -1 ||
              __meineHost.indexOf('hydrax.') !== -1 ||
              __meineHost.indexOf('playhydrax.') !== -1 ||
              __meineHost.indexOf('abyss') !== -1 ||
              __meineHost === 'short.ink' || __meineHost.slice(-10) === '.short.ink' ||
              __meineHost === 'short.icu' || __meineHost.slice(-10) === '.short.icu'
            );

            window.__meinePickVideo = function() {
              var vids = document.querySelectorAll('video');
              if (!vids || !vids.length) return null;
              var best = vids[0];
              var bestScore = -1;
              for (var i = 0; i < vids.length; i++) {
                var v = vids[i];
                var area = (v.videoWidth || 0) * (v.videoHeight || 0);
                var dur = (v.duration && isFinite(v.duration)) ? v.duration : 0;
                var sc = (dur > 15 ? 1e7 : (dur > 0 ? 1e6 : 0)) + (v.readyState >= 2 ? 5e5 : 0) + area;
                if (sc > bestScore) { bestScore = sc; best = v; }
              }
              return best;
            };

            var CHROMELESS_CSS = [
              'html, body { background: #000 !important; margin: 0 !important; padding: 0 !important; overflow: hidden !important; width: 100vw !important; height: 100vh !important; }',
              '.jwplayer, .jw-wrapper, .jw-aspect, .jw-media, .video-js, .plyr, .artplayer-app, .dplayer { width: 100vw !important; height: 100vh !important; max-width: none !important; max-height: none !important; min-width: 100vw !important; min-height: 100vh !important; background: #000 !important; }',
              '.jw-controls, .jw-controls-backdrop, .jw-display, .jw-preview, .jw-title, .jw-overlays, .jw-nextup-container, .jw-captions, .jw-logo, .jw-rightclick, .jw-tooltip, .jw-settings-menu, .vjs-control-bar, .vjs-big-play-button, .vjs-loading-spinner, .vjs-text-track-display, .plyr__controls, .plyr__control--overlaid, .art-bottom, .art-mask, .art-loading, .art-layer-autoPlayback, .dplayer-controller, .dplayer-controller-mask, .dplayer-notice { opacity: 0 !important; visibility: hidden !important; pointer-events: none !important; }',
              'video::-webkit-media-controls, video::-webkit-media-controls-enclosure, video::-webkit-media-controls-panel, video::-webkit-media-controls-start-playback-button { display: none !important; -webkit-appearance: none !important; opacity: 0 !important; }',
              'video { position: fixed !important; inset: 0 !important; width: 100vw !important; height: 100vh !important; max-width: none !important; max-height: none !important; background: #000 !important; z-index: 1 !important; }'
            ].join('\\n');

            function applyVideoAspect(v) {
              if (passive) return;
              if (!v || !currentChromeless) {
                if (v) { v.style.removeProperty('object-fit'); v.style.removeProperty('transform'); }
                return;
              }
              if (currentAspect === 'fill') {
                v.style.setProperty('object-fit', 'cover', 'important');
                v.style.setProperty('transform', 'none', 'important');
              } else if (currentAspect === 'smartCrop') {
                v.style.setProperty('object-fit', 'contain', 'important');
                var vw = window.innerWidth || 1;
                var vh = window.innerHeight || 1;
                var vidW = v.videoWidth || 16;
                var vidH = v.videoHeight || 9;
                var containScale = Math.min(vw / vidW, vh / vidH);
                var coverScale = Math.max(vw / vidW, vh / vidH);
                var ratio = containScale > 0 ? Math.min(coverScale / containScale, 1.18) : 1.0;
                v.style.setProperty('transform', ratio > 1.01 ? ('scale(' + ratio.toFixed(3) + ')') : 'none', 'important');
              } else {
                v.style.setProperty('object-fit', 'contain', 'important');
                v.style.setProperty('transform', 'none', 'important');
              }
            }

            window.__meineApplyChromeless = function(enabled, aspectKey) {
              currentChromeless = !!enabled;
              if (aspectKey) currentAspect = String(aspectKey);
              if (passive) return;
              var existing = document.getElementById('meine-chromeless-css');
              var v = window.__meinePickVideo();
              if (currentChromeless && v) {
                if (!existing) {
                  existing = document.createElement('style');
                  existing.id = 'meine-chromeless-css';
                  existing.textContent = CHROMELESS_CSS;
                  (document.head || document.documentElement).appendChild(existing);
                }
                applyVideoAspect(v);
              } else {
                if (existing && existing.parentNode) existing.parentNode.removeChild(existing);
                if (v) { v.style.removeProperty('object-fit'); v.style.removeProperty('transform'); }
              }
            };

            function readActiveCaption(v) {
              try {
                if (!v || !v.textTracks) return '';
                var parts = [];
                for (var i = 0; i < v.textTracks.length; i++) {
                  var tr = v.textTracks[i];
                  if (!tr || tr.mode === 'disabled') continue;
                  if (currentChromeless && !passive && tr.mode === 'showing') {
                    tr.mode = 'hidden';
                  }
                  var cues = tr.activeCues;
                  if (cues && cues.length) {
                    for (var j = 0; j < cues.length; j++) {
                      var t = cues[j] && cues[j].text ? String(cues[j].text).replace(/<[^>]+>/g, '').trim() : '';
                      if (t) parts.push(t);
                    }
                  }
                }
                return parts.join('\\n');
              } catch(e) { return ''; }
            }

            var lastSentAt = 0;
            function emitState(v, typeOverride, force) {
              if (!v) return;
              var now = Date.now();
              if (!force && (now - lastSentAt) < 210) return;
              lastSentAt = now;
              var bufEnd = 0;
              try {
                if (v.buffered && v.buffered.length > 0) {
                  var ctNow = v.currentTime || 0;
                  for (var bi = 0; bi < v.buffered.length; bi++) {
                    var s = v.buffered.start(bi), e = v.buffered.end(bi);
                    if (ctNow >= s - 1 && ctNow <= e + 1 && e > bufEnd) bufEnd = e;
                  }
                  if (bufEnd === 0) bufEnd = v.buffered.end(v.buffered.length - 1);
                }
              } catch(e) {}
              var dur = (v.duration && isFinite(v.duration)) ? v.duration : 0;
              var ct = (v.currentTime && isFinite(v.currentTime)) ? v.currentTime : 0;
              var playing = !v.paused && !v.ended && v.readyState >= 2;
              var buffering = !v.paused && !v.ended && v.readyState < 3;
              if (currentChromeless && !passive && (v.readyState >= 1 || dur > 0 || ct > 0.05)) {
                window.__meineApplyChromeless(true, currentAspect);
              }
              post({
                type: typeOverride || 'state',
                playing: playing,
                buffering: buffering,
                currentTime: ct,
                duration: dur,
                bufferedEnd: isFinite(bufEnd) ? bufEnd : 0,
                rate: v.playbackRate || 1.0,
                vw: v.videoWidth || 0,
                vh: v.videoHeight || 0,
                readyState: v.readyState || 0,
                ended: !!v.ended,
                caption: readActiveCaption(v)
              });
            }

            function bindVideo(v) {
              if (!v || v.__meineClientBound) return;
              v.__meineClientBound = true;
              var evs = ['loadedmetadata', 'durationchange', 'play', 'playing', 'pause', 'waiting', 'stalled', 'ratechange', 'progress'];
              for (var i = 0; i < evs.length; i++) {
                (function(evName) {
                  v.addEventListener(evName, function() {
                    emitState(v, 'state', evName !== 'progress');
                  }, true);
                })(evs[i]);
              }
              v.addEventListener('timeupdate', function() { emitState(v, 'state', false); }, true);
              v.addEventListener('seeked', function() { emitState(v, 'seeked', true); }, true);
              v.addEventListener('ended', function() { emitState(v, 'ended', true); }, true);
              if (v.readyState >= 1 || v.currentTime > 0) {
                emitState(v, 'state', true);
              }
            }

            function scan() {
              if (isChallengeFrame()) {
                post({ type: 'challenge_detected' });
                return;
              }
              var vids = document.querySelectorAll('video');
              for (var i = 0; i < vids.length; i++) bindVideo(vids[i]);
            }

            scan();
            if (typeof MutationObserver !== 'undefined' && document.documentElement) {
              var mo = new MutationObserver(function() { scan(); });
              mo.observe(document.documentElement, { childList: true, subtree: true });
            }
            window.addEventListener('resize', function() {
              var v = window.__meinePickVideo();
              if (v && currentChromeless && !passive) applyVideoAspect(v);
            });
          } catch(e) {}
        })();
        """
    }
}

/// Full-bleed inline WKWebView video player matching vBook Android's `type: "webview"` playback spec,
/// upgraded in v5.45 with chromeless `WKContentWorld.defaultClient` bridge so Meine renders its full native Cinema HUD on top.
struct CinemaWebPlayerView: UIViewRepresentable {
    static let ios18MobileSafariUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1"
    private static let snifferHandlerName = "meineWebStreamSniffer"

    let candidate: VBookUpstreamEngine.VBookWebPlayerCandidate
    let reloadToken: Int
    @Binding var isLoading: Bool
    var bridge: CinemaWebVideoBridge? = nil
    var chromeless: Bool = true
    var aspectMode: CinemaAspectMode = .fit
    var onPromoteToNativeStream: ((URL, [String: String]) -> Void)? = nil

    init(
        candidate: VBookUpstreamEngine.VBookWebPlayerCandidate,
        reloadToken: Int,
        isLoading: Binding<Bool>,
        bridge: CinemaWebVideoBridge? = nil,
        chromeless: Bool = true,
        aspectMode: CinemaAspectMode = .fit,
        onPromoteToNativeStream: ((URL, [String: String]) -> Void)? = nil
    ) {
        self.candidate = candidate
        self.reloadToken = reloadToken
        self._isLoading = isLoading
        self.bridge = bridge
        self.chromeless = chromeless
        self.aspectMode = aspectMode
        self.onPromoteToNativeStream = onPromoteToNativeStream
    }

    /// Enforces genuine iOS 18 Mobile Safari User-Agent whenever candidate headers supply a mismatched desktop/Android/Chrome UA
    /// so `navigator.userAgent`, `navigator.platform === "iPhone"`, and `window.ManagedMediaSource` match 100% (unblocking Hydrax `streamfree.vip`).
    static func effectiveMobileSafariUserAgent(from headers: [String: String]) -> String {
        let rawUA = (headers["User-Agent"] ?? headers["user-agent"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawUA.isEmpty else { return ios18MobileSafariUA }
        let mismatchTokens = ["Android", "Windows", "X11", "Linux", "Chrome/", "CrOS", "Macintosh"]
        if mismatchTokens.contains(where: { rawUA.range(of: $0, options: .caseInsensitive) != nil }) {
            return ios18MobileSafariUA
        }
        return rawUA
    }

    static func isGoogleDriveHost(_ host: String) -> Bool {
        let low = host.lowercased()
        return low == "drive.google.com"
            || low.hasSuffix(".drive.google.com")
            || low == "docs.google.com"
            || low.hasSuffix(".docs.google.com")
    }

    static func isYouTubeHost(_ host: String) -> Bool {
        let low = host.lowercased()
        return low == "youtube.com"
            || low.hasSuffix(".youtube.com")
            || low == "youtube-nocookie.com"
            || low.hasSuffix(".youtube-nocookie.com")
            || low == "youtu.be"
    }

    static func isMSEWebSocketEmbedHost(_ host: String) -> Bool {
        let low = host.lowercased()
        return low.contains("streamfree.")
            || low.contains("strmfree.")
            || low.contains("hydrax.")
            || low.contains("playhydrax.")
            || low.contains("abyss")
            || low == "short.ink"
            || low.hasSuffix(".short.ink")
            || low == "short.icu"
            || low.hasSuffix(".short.icu")
    }

    static func shouldOmitAutoplayMutation(for url: URL, existingQueryItems: [URLQueryItem]) -> Bool {
        if !existingQueryItems.isEmpty {
            return true
        }
        let host = (url.host ?? "").lowercased()
        if isGoogleDriveHost(host)
            || isMSEWebSocketEmbedHost(host)
            || host == "ok.ru"
            || host.hasSuffix(".ok.ru") {
            return true
        }
        return false
    }

    private static func brandStem(forHost rawHost: String) -> String {
        var h = rawHost.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        for prefix in ["www.", "m.", "mobile.", "play.", "watch.", "phim."] where h.hasPrefix(prefix) {
            h = String(h.dropFirst(prefix.count))
            break
        }
        let parts = h.split(separator: ".").map(String.init)
        guard parts.count >= 2 else { return h }
        let twoPartTLDs: Set<String> = ["co.uk", "com.vn", "net.vn", "org.vn", "io.vn", "id.vn", "com.cn", "co.jp", "co.kr", "com.tw", "com.hk", "dpdns.org"]
        let lastTwo = "\(parts[parts.count - 2]).\(parts[parts.count - 1])"
        if twoPartTLDs.contains(lastTwo), parts.count >= 3 {
            return parts[parts.count - 3]
        }
        return parts[parts.count - 2]
    }

    static func shouldWrapInIframe(embedURL: URL, baseURL: URL?) -> Bool {
        guard let embedHost = embedURL.host?.lowercased(), !embedHost.isEmpty else { return false }
        let pathLow = embedURL.path.lowercased()

        // Tier A — Force Direct Top-Level URLRequest (hosts/routes that reject <iframe> via X-Frame-Options / CSP or ITP cookie partitioning)
        if isGoogleDriveHost(embedHost) {
            return false
        }
        let isExplicitEmbedPath = pathLow.contains("/embed")
            || pathLow.contains("/player")
            || pathLow.contains("iframe")
            || pathLow.contains("/plugins/video.php")

        if isYouTubeHost(embedHost) {
            return pathLow.contains("/embed") || embedHost == "youtu.be"
        }
        if embedHost.contains("facebook.com") || embedHost == "fb.watch" || embedHost.hasSuffix(".fb.com") {
            return pathLow.contains("/plugins/video.php")
        }
        if embedHost.contains("tiktok.com") {
            return pathLow.contains("/embed")
        }
        if embedHost == "vimeo.com" || embedHost.hasSuffix(".vimeo.com") {
            return embedHost == "player.vimeo.com" || pathLow.contains("/video/") && embedHost.hasPrefix("player.")
        }
        if embedHost.contains("dailymotion.com") {
            return pathLow.contains("/embed")
        }

        // Tier B — Force Iframe Wrapper (MSE/WebSocket & dedicated third-party embed servers requiring Sec-Fetch-Dest: iframe / window !== top)
        if isMSEWebSocketEmbedHost(embedHost)
            || embedHost.contains("123embed")
            || embedHost == "ok.ru"
            || embedHost.hasSuffix(".ok.ru")
            || embedHost.contains("vidsrc")
            || embedHost.contains("2embed")
            || embedHost.contains("multiembed")
            || embedHost.contains("filemoon")
            || embedHost.contains("voe.sx")
            || embedHost.contains("dood")
            || embedHost.contains("d000d")
            || embedHost.contains("streamtape")
            || embedHost.contains("mixdrop")
            || embedHost.contains("streamwish")
            || embedHost.contains("vidhide")
            || embedHost.contains("luluvdo")
            || embedHost.contains("hglink")
            || embedHost.contains("vtbe")
            || embedHost == "player.vimeo.com" {
            return true
        }
        if isExplicitEmbedPath {
            return true
        }

        // Full watch-page routes (even when mirror TLD rotated, e.g. rophim.red -> rophim.soy/xem-phim/..., baprangtv.com/phim/...)
        let isFullWatchPageRoute = pathLow.contains("/xem-phim")
            || pathLow.hasPrefix("/phim/")
            || pathLow.contains("/watch")
            || pathLow.contains("/tap-")
            || pathLow.contains("/episode")
            || pathLow.hasPrefix("/reel/")
            || pathLow.hasPrefix("/reels/")
            || pathLow.hasPrefix("/shorts/")
        if isFullWatchPageRoute {
            return false
        }

        // Tier C — Cross-origin check: same brand across TLD mirrors stays top-level; distinct third-party embed host wraps in <iframe>
        if let baseHost = baseURL?.host?.lowercased(), !baseHost.isEmpty {
            let normEmbed = embedHost.hasPrefix("www.") ? String(embedHost.dropFirst(4)) : embedHost
            let normBase = baseHost.hasPrefix("www.") ? String(baseHost.dropFirst(4)) : baseHost
            if normEmbed != normBase && brandStem(forHost: normEmbed) != brandStem(forHost: normBase) {
                return true
            }
        }
        return false
    }

    /// Detects `X-Frame-Options` or `Content-Security-Policy: frame-ancestors` headers that block child `<iframe>` rendering in WebKit.
    static func isIframeBlockedByResponseHeaders(response: HTTPURLResponse, wrapperOrigin: URL?) -> Bool {
        let respHost = (response.url?.host ?? "").lowercased()
        let wrapHost = (wrapperOrigin?.host ?? "").lowercased()
        let sameOrigin = !respHost.isEmpty
            && respHost == wrapHost
            && (response.url?.scheme ?? "").lowercased() == (wrapperOrigin?.scheme ?? "").lowercased()

        for (rawK, rawV) in response.allHeaderFields {
            let key = String(describing: rawK).lowercased()
            let val = String(describing: rawV).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if key == "x-frame-options" {
                if val.contains("deny") { return true }
                if val.contains("sameorigin") && !sameOrigin { return true }
            } else if key == "content-security-policy" {
                for directive in val.split(separator: ";") {
                    let trimmed = directive.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard trimmed.hasPrefix("frame-ancestors") else { continue }
                    let tokens = trimmed.dropFirst("frame-ancestors".count)
                        .split(whereSeparator: \.isWhitespace)
                        .map(String.init)
                    guard !tokens.isEmpty else { continue }
                    if tokens.contains("*") || tokens.contains("https:") || tokens.contains("https://*") {
                        continue
                    }
                    if tokens.contains("'none'") { return true }
                    if tokens == ["'self'"] && !sameOrigin { return true }
                    let allowsWrapper = tokens.contains { tok in
                        if tok == "'self'" { return sameOrigin }
                        let cleanTok = tok
                            .replacingOccurrences(of: "https://", with: "")
                            .replacingOccurrences(of: "http://", with: "")
                            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                        if cleanTok.hasPrefix("*.") {
                            let suffix = String(cleanTok.dropFirst(2))
                            return wrapHost == suffix || wrapHost.hasSuffix(".\(suffix)")
                        }
                        return !wrapHost.isEmpty && cleanTok == wrapHost
                    }
                    if !allowsWrapper { return true }
                }
            }
        }
        return false
    }

    /// Always produces a valid `https://` origin URL for `loadHTMLString(..., baseURL:)` (falling back to `https://\(targetHost)/`).
    static func validHTTPSRefererOriginURL(rawReferer: String?, fallbackTargetURL: URL?) -> URL {
        if let raw = rawReferer?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty,
           let parsed = URL(string: raw),
           let host = parsed.host?.lowercased(),
           !host.isEmpty {
            if parsed.scheme?.lowercased() == "https", let port = parsed.port {
                if let built = URL(string: "https://\(host):\(port)/") {
                    return built
                }
            }
            if let built = URL(string: "https://\(host)/") {
                return built
            }
        }
        if let targetHost = fallbackTargetURL?.host?.lowercased(),
           !targetHost.isEmpty,
           let built = URL(string: "https://\(targetHost)/") {
            return built
        }
        return URL(string: "https://localhost/")!
    }

    static func isBlockedAdOrRedirectURL(_ url: URL) -> Bool {
        let scheme = (url.scheme ?? "").lowercased()
        let allowedSchemes: Set<String> = ["https", "http", "about", "blob", "data"]
        guard allowedSchemes.contains(scheme) else { return true }
        guard let host = url.host?.lowercased(), !host.isEmpty else { return false }
        let blockedTokens: [String] = [
            "apps.apple.com", "itunes.apple.com", "play.google.com",
            "doubleclick.net", "googlesyndication.com", "googleadservices.com", "adservice.google",
            "popads.", "popcash.", "propellerads.", "onclickads.", "exoclick.", "juicyads.",
            "trafficjunky.", "tsyndicate.", "adsterra.", "hilltopads.", "clickadu.", "galaksion.",
            "bet88", "8xbet", "fb88", "fun88", "kubet", "jun88", "new88", "hi88",
            "789bet", "shbet", "f8bet", "go88", "sunwin", "rikvip", "1xbet", "okvip", "mb66"
        ]
        if blockedTokens.contains(where: { host.contains($0) }) {
            return true
        }
        return false
    }

    static func isVerticalShortEmbed(_ raw: String) -> Bool {
        let low = raw.lowercased()
        return low.contains("/shorts/") || low.contains("tiktok.com") || low.contains("91porna")
    }

    static func buildWrapperHTML(
        innerHTML: String,
        isVerticalShort: Bool = false,
        referrerPolicy: String = "unsafe-url",
        chromeless: Bool = true
    ) -> String {
        let bodyClassAttr = chromeless ? #" class="meine-chromeless""# : ""
        let portraitRule: String = isVerticalShort
            ? """
            @media (orientation: portrait) {
                iframe, video {
                    width: 100% !important; height: 100% !important;
                }
            }
            """
            : """
            @media (orientation: portrait) {
                body:not(.meine-chromeless) {
                    padding-bottom: env(safe-area-inset-bottom, 0px);
                    box-sizing: border-box;
                }
                body:not(.meine-chromeless) iframe,
                body:not(.meine-chromeless) video {
                    width: 100% !important;
                    height: auto !important;
                    aspect-ratio: 16 / 9;
                    max-height: 100% !important;
                    flex: 0 0 auto;
                }
                body.meine-chromeless iframe,
                body.meine-chromeless video {
                    width: 100% !important;
                    height: 100% !important;
                    aspect-ratio: auto !important;
                }
            }
            """
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover">
        <meta name="referrer" content="\(referrerPolicy)">
        <style>
        html, body {
            margin: 0; padding: 0; width: 100%; height: 100%;
            background: #000 !important; overflow: hidden;
            display: flex; align-items: center; justify-content: center;
        }
        iframe, video {
            width: 100%; height: 100%; border: 0; background: #000;
        }
        \(portraitRule)
        </style>
        </head>
        <body\(bodyClassAttr)>\(innerHTML)</body>
        </html>
        """
    }

    static func buildIframeTag(for urlString: String) -> String {
        var finalURL = urlString
        let parsedURL = URL(string: urlString)
        if let parsed = parsedURL,
           var comps = URLComponents(string: urlString) {
            let items = comps.queryItems ?? []
            if !shouldOmitAutoplayMutation(for: parsed, existingQueryItems: items) {
                let hasAutoplay = items.contains { $0.name.caseInsensitiveCompare("autoplay") == .orderedSame }
                let signedKeys: Set<String> = ["sig", "signature", "token", "hash", "md5", "expires", "policy", "key", "auth"]
                let isPreSigned = items.contains { signedKeys.contains($0.name.lowercased()) }
                if !hasAutoplay && !isPreSigned {
                    var updated = items
                    updated.append(URLQueryItem(name: "autoplay", value: "1"))
                    comps.queryItems = updated
                    if let built = comps.string {
                        finalURL = built
                    }
                }
            }
        }
        let isYT = isYouTubeHost(parsedURL?.host ?? "")
        let refPolicy = isYT ? "strict-origin-when-cross-origin" : "unsafe-url"
        let escaped = finalURL
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        return #"<iframe src="\#(escaped)" referrerpolicy="\#(refPolicy)" allow="autoplay; fullscreen; encrypted-media; picture-in-picture" allowfullscreen></iframe>"#
    }

    private static func candidateRefererString(from candidate: VBookUpstreamEngine.VBookWebPlayerCandidate) -> String? {
        if let r = candidate.headers["Referer"], !r.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return r
        }
        if let r = candidate.headers["referer"], !r.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return r
        }
        return candidate.baseURL
    }

    private static func refererOriginString(from rawReferer: String?) -> String? {
        guard let raw = rawReferer?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty,
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              let host = url.host?.lowercased(),
              (scheme == "https" || scheme == "http") else {
            return nil
        }
        if let port = url.port {
            return "\(scheme)://\(host):\(port)/"
        }
        return "\(scheme)://\(host)/"
    }

    private static func jsStringLiteral(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty,
              let data = try? JSONEncoder().encode(raw),
              let encoded = String(data: data, encoding: .utf8) else {
            return "\"\""
        }
        return encoded
    }

    static func buildDocumentStartBootstrapJS(expectedRefererOrigin: String?) -> String {
        let refLiteral = jsStringLiteral(expectedRefererOrigin)
        return """
        (function(){
          try {
            var host = (location.hostname || '').toLowerCase();
            // v5.46 pristine mode: on anti-tamper MSE hosts leave ZERO footprint in the page world —
            // no globals, no listeners, no attribute writes (their VM halts segment delivery when it notices).
            var isPristineHost = (
              host.indexOf('streamfree.') !== -1 ||
              host.indexOf('strmfree.') !== -1 ||
              host.indexOf('hydrax.') !== -1 ||
              host.indexOf('playhydrax.') !== -1 ||
              host.indexOf('abyss') !== -1 ||
              host === 'short.ink' || host.slice(-10) === '.short.ink' ||
              host === 'short.icu' || host.slice(-10) === '.short.icu'
            );
            if (isPristineHost) return;

            if (window.__meineMediaBootstrapInstalled) return;
            window.__meineMediaBootstrapInstalled = true;

            if (window !== window.top) {
              try {
                if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(snifferHandlerName)) {
                  window.webkit.messageHandlers.\(snifferHandlerName).postMessage({
                    type: 'subframe_boot',
                    pageURL: String(location.href || ''),
                    isTurnstile: host.indexOf('challenges.cloudflare.com') !== -1
                  });
                }
              } catch (e) {}
            }

            var isProtectedMSEHost = (
              host.indexOf('streamfree.') !== -1 ||
              host.indexOf('strmfree.') !== -1 ||
              host.indexOf('hydrax.') !== -1 ||
              host.indexOf('playhydrax.') !== -1 ||
              host.indexOf('abyss') !== -1 ||
              host === 'short.ink' || host.slice(-10) === '.short.ink' ||
              host === 'short.icu' || host.slice(-10) === '.short.icu'
            );

            // One-shot initial auto-unmute so Mobile Safari autoplay never leaves embedded videos silent,
            // while respecting any subsequent manual mute taps by the user!
            function autoUnmuteVideoOnce(video) {
              if (!video || video.__meineUnmutedOnce) return;
              video.__meineUnmutedOnce = true;
              try {
                if (video.muted || video.volume === 0) {
                  video.muted = false;
                  video.removeAttribute('muted');
                  if (video.volume === 0) { video.volume = 1.0; }
                }
              } catch (e) {}
            }

            function applyInlineVideoAttrs(el) {
              if (!el || el.nodeType !== 1) return;
              try {
                el.playsInline = true;
                el.setAttribute('playsinline', '');
                el.setAttribute('webkit-playsinline', '');
                el.disableRemotePlayback = true;
                el.setAttribute('disableremoteplayback', '');
              } catch (e) {}
              if (!el.__meineUnmuteHooked) {
                el.__meineUnmuteHooked = true;
                el.addEventListener('play', function() { autoUnmuteVideoOnce(el); }, true);
                el.addEventListener('playing', function() { autoUnmuteVideoOnce(el); }, true);
              }
            }

            document.addEventListener('play', function(ev) {
              var t = ev && ev.target;
              if (t && (t.tagName || '').toLowerCase() === 'video') {
                applyInlineVideoAttrs(t);
                autoUnmuteVideoOnce(t);
              }
            }, true);
            document.addEventListener('playing', function(ev) {
              var t = ev && ev.target;
              if (t && (t.tagName || '').toLowerCase() === 'video') {
                applyInlineVideoAttrs(t);
                autoUnmuteVideoOnce(t);
              }
            }, true);

            // CRITICAL: On protected MSE/WebSocket embed hosts (streamfree / Hydrax / Abyss / short.ink),
            // NEVER assign window.MediaSource = window.ManagedMediaSource (Object.freeze anti-tamper checks!)
            // and NEVER monkey-patch Document.prototype.referrer / createElement / HTMLMediaElement.prototype / fetch / XHR!
            if (isProtectedMSEHost) {
              var scanLite = function(root) {
                try {
                  if (!root || !root.querySelectorAll) return;
                  var vids = root.querySelectorAll('video');
                  for (var i = 0; i < vids.length; i++) { applyInlineVideoAttrs(vids[i]); }
                } catch (e) {}
              };
              if (typeof MutationObserver !== 'undefined') {
                var moLite = new MutationObserver(function(muts) {
                  for (var i = 0; i < muts.length; i++) {
                    var added = muts[i].addedNodes;
                    if (!added) continue;
                    for (var j = 0; j < added.length; j++) {
                      var n = added[j];
                      if (!n || n.nodeType !== 1) continue;
                      if ((n.tagName || '').toLowerCase() === 'video') applyInlineVideoAttrs(n);
                      else scanLite(n);
                    }
                  }
                });
                if (document.documentElement) {
                  moLite.observe(document.documentElement, { childList: true, subtree: true });
                  scanLite(document.documentElement);
                } else {
                  document.addEventListener('DOMContentLoaded', function() {
                    if (document.documentElement) {
                      moLite.observe(document.documentElement, { childList: true, subtree: true });
                      scanLite(document.documentElement);
                    }
                  }, { once: true });
                }
              }
              return;
            }

            function maskNativeFn(patched, orig) {
              try {
                Object.defineProperty(patched, 'toString', {
                  value: function() { return Function.prototype.toString.call(orig); },
                  configurable: true
                });
              } catch (e) {}
              return patched;
            }

            // 1) Polyfill MediaSource -> ManagedMediaSource on standard embeds when MediaSource is absent
            if (typeof window.MediaSource === 'undefined' && typeof window.ManagedMediaSource !== 'undefined') {
              try { window.MediaSource = window.ManagedMediaSource; } catch (e) {}
            }

            // 2) Preserve expected document.referrer when top-level navigation omits or strips it
            var expectedRef = \(refLiteral);
            if (expectedRef && (!document.referrer || document.referrer === '')) {
              try {
                var origRefGetter = Object.getOwnPropertyDescriptor(Document.prototype, 'referrer');
                Object.defineProperty(Document.prototype, 'referrer', {
                  configurable: true,
                  get: function() {
                    var realRef = origRefGetter && origRefGetter.get ? origRefGetter.get.call(this) : '';
                    return (realRef && realRef.length > 0) ? realRef : expectedRef;
                  }
                });
              } catch (e) {}
            }

            // 3) Ranked Master-Preserving Stream Recognizer + [native code] fetch/XHR sniffer + Promotion Messenger
            var bestStreamURL = '';
            var bestStreamScore = 0;
            var bestStreamHeaders = {};
            var promotedOnce = false;
            var sawCustomDecrypt = (host.indexOf('vax.local') !== -1);

            try {
              if (window.crypto && window.crypto.subtle && typeof window.crypto.subtle.decrypt === 'function') {
                var origDecrypt = window.crypto.subtle.decrypt;
                window.crypto.subtle.decrypt = maskNativeFn(function() {
                  sawCustomDecrypt = true;
                  return origDecrypt.apply(this, arguments);
                }, origDecrypt);
              }
            } catch (e) {}

            var adTokenRx = /(\\/ads?\\/|preroll|midroll|postroll|vast|imasdk|doubleclick|googlesyndication|adsterra|exoclick|popads|blankvd\\.mp4|example\\.com\\/qa\\.mp4)/i;
            var childVariantRx = /(chunklist|[_\\/-](?:240|360|480|720|1080|1440|2160)p|audio[_-]|sub[_-]|subtitles?\\/|segment)/i;

            function scoreCandidateURL(cleanURL, forceHLS) {
              var low = cleanURL.toLowerCase();
              if (adTokenRx.test(low) || low.indexOf('vax.local') !== -1) return 0;
              var isHLS = forceHLS || /\\.m3u8(?:$|[?#&])/i.test(low) || low.indexOf('format=m3u8') !== -1;
              if (isHLS) {
                if (/master[^\\/]*\\.m3u8/i.test(low)) return 100;
                return childVariantRx.test(low) ? 72 : 88;
              }
              if (/\\.(?:mp4|m4v|mov)(?:$|[?#&])/i.test(low) ||
                  low.indexOf('googlevideo.com/videoplayback') !== -1 ||
                  low.indexOf('mime=video/') !== -1) {
                return 60;
              }
              return 0;
            }

            function normalizeStreamCandidate(raw, forceHLS) {
              if (!raw || typeof raw !== 'string') return '';
              var s = raw.trim();
              if (!s || s.indexOf('blob:') === 0 || s.indexOf('data:') === 0 || s.indexOf('javascript:') === 0) return '';
              try { s = new URL(s, document.baseURI || location.href).href; } catch (e) {}
              if (!/^https?:\\/\\//i.test(s)) return '';
              return scoreCandidateURL(s, !!forceHLS) > 0 ? s : '';
            }

            function recordCandidate(raw, extraHeaders, forceHLS) {
              var clean = normalizeStreamCandidate(raw, forceHLS);
              if (!clean) return '';
              var sc = scoreCandidateURL(clean, !!forceHLS);
              if (sc > 0 && sc >= bestStreamScore) {
                // Never let an equal-scored or lower-scored child variant overwrite an already captured master/primary HLS manifest
                if (bestStreamScore >= 88 && sc <= bestStreamScore && childVariantRx.test(clean.toLowerCase())) {
                  return clean;
                }
                bestStreamURL = clean;
                bestStreamScore = sc;
                if (extraHeaders && typeof extraHeaders === 'object') {
                  var copy = {};
                  for (var hk in extraHeaders) {
                    if (Object.prototype.hasOwnProperty.call(extraHeaders, hk) && extraHeaders[hk]) {
                      copy[hk] = String(extraHeaders[hk]);
                    }
                  }
                  bestStreamHeaders = copy;
                }
              }
              return clean;
            }

            try {
              if (typeof window.fetch === 'function') {
                var origFetch = window.fetch;
                window.fetch = maskNativeFn(function(input, init) {
                  var reqU = '';
                  var reqH = {};
                  try {
                    reqU = typeof input === 'string' ? input : (input && (typeof input.url === 'string' ? input.url : (typeof input.href === 'string' ? input.href : '')));
                    if (init && init.headers && typeof init.headers === 'object') {
                      if (typeof init.headers.forEach === 'function') {
                        init.headers.forEach(function(v, k) {
                          if (/^(authorization|x-)/i.test(k)) reqH[k] = String(v);
                        });
                      } else {
                        for (var k in init.headers) {
                          if (Object.prototype.hasOwnProperty.call(init.headers, k) && /^(authorization|x-)/i.test(k)) {
                            reqH[k] = String(init.headers[k]);
                          }
                        }
                      }
                    }
                    if (reqU) recordCandidate(reqU, reqH, false);
                  } catch (e) {}
                  var p = origFetch.apply(this, arguments);
                  try {
                    if (p && typeof p.then === 'function') {
                      p.then(function(resp) {
                        try {
                          if (!resp || !resp.headers || typeof resp.headers.get !== 'function') return;
                          var ct = (resp.headers.get('content-type') || '').toLowerCase();
                          if (ct.indexOf('mpegurl') !== -1) {
                            recordCandidate(resp.url || reqU, reqH, true);
                          }
                        } catch (e2) {}
                      }, function() {});
                    }
                  } catch (e) {}
                  return p;
                }, origFetch);
              }
            } catch (e) {}

            try {
              var origOpen = XMLHttpRequest.prototype.open;
              var origSetHeader = XMLHttpRequest.prototype.setRequestHeader;
              var origSend = XMLHttpRequest.prototype.send;
              if (origOpen && origSend) {
                XMLHttpRequest.prototype.open = maskNativeFn(function(method, url) {
                  this.__meineU = (typeof url === 'string') ? url : (url && url.href ? url.href : String(url || ''));
                  this.__meineH = {};
                  return origOpen.apply(this, arguments);
                }, origOpen);
                if (origSetHeader) {
                  XMLHttpRequest.prototype.setRequestHeader = maskNativeFn(function(k, v) {
                    try {
                      if (this.__meineH && /^(authorization|x-)/i.test(k)) {
                        this.__meineH[String(k)] = String(v);
                      }
                    } catch (e) {}
                    return origSetHeader.apply(this, arguments);
                  }, origSetHeader);
                }
                XMLHttpRequest.prototype.send = maskNativeFn(function() {
                  try {
                    var selfXhr = this;
                    if (selfXhr.__meineU) recordCandidate(selfXhr.__meineU, selfXhr.__meineH, false);
                    selfXhr.addEventListener('readystatechange', function() {
                      try {
                        if (selfXhr.readyState === 2) {
                          var ct = (selfXhr.getResponseHeader('content-type') || '').toLowerCase();
                          if (ct.indexOf('mpegurl') !== -1) {
                            recordCandidate(selfXhr.responseURL || selfXhr.__meineU, selfXhr.__meineH, true);
                          }
                        }
                      } catch (e2) {}
                    });
                  } catch (e) {}
                  return origSend.apply(this, arguments);
                }, origSend);
              }
            } catch (e) {}

            function reportPromotion(url, reason) {
              if (promotedOnce) return;
              if (url) recordCandidate(url);
              var chosen = bestStreamURL || normalizeStreamCandidate(url, false);
              if (!chosen) return;
              promotedOnce = true;
              try {
                if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(snifferHandlerName)) {
                  window.webkit.messageHandlers.\(snifferHandlerName).postMessage({
                    url: chosen,
                    headers: bestStreamHeaders || {},
                    reason: reason || 'fallback',
                    pageURL: String(location.href || '')
                  });
                }
              } catch (e) {}
            }

            // 4) Unlock iPhone ManagedMediaSource + auto-unmute + native stream promotion watchdog
            function prepareVideoElement(el) {
              if (!el || el.nodeType !== 1) return el;
              applyInlineVideoAttrs(el);

              if (!el.__meineVideoHooked) {
                el.__meineVideoHooked = true;
                var stallTimer = null;
                var clearStall = function() {
                  if (stallTimer) { clearTimeout(stallTimer); stallTimer = null; }
                };
                var resolveElStream = function() {
                  var direct = recordCandidate(el.currentSrc) || recordCandidate(el.src);
                  if (!direct) {
                    var sources = el.querySelectorAll ? el.querySelectorAll('source[src]') : [];
                    for (var i = 0; i < sources.length; i++) {
                      direct = recordCandidate(sources[i].getAttribute('src') || sources[i].src);
                      if (direct) break;
                    }
                  }
                  return bestStreamURL || direct;
                };
                var armStallWatchdog = function() {
                  clearStall();
                  stallTimer = setTimeout(function() {
                    try {
                      var stream = resolveElStream();
                      if (stream && (el.currentTime || 0) === 0 && (el.readyState < 2 || el.error || el.networkState === 3)) {
                        reportPromotion(stream, 'stalled_6s');
                      }
                    } catch (e) {}
                  }, 6000);
                };

                el.addEventListener('error', function() {
                  var stream = resolveElStream();
                  if (stream) { reportPromotion(stream, 'video_error'); }
                }, true);
                el.addEventListener('stalled', function() {
                  if ((el.currentTime || 0) === 0) { armStallWatchdog(); }
                }, true);
                el.addEventListener('loadstart', function() {
                  resolveElStream();
                  if ((el.currentTime || 0) === 0) { armStallWatchdog(); }
                }, true);
                el.addEventListener('playing', function() {
                  if ((el.currentTime || 0) > 0 || el.readyState >= 3) { clearStall(); }
                }, true);
                el.addEventListener('timeupdate', function() {
                  var ct = el.currentTime || 0;
                  if (ct > 0.05) { clearStall(); }
                  // Safe blob: HLS promotion once real content plays past 0.35s without custom WebCrypto segment decryption
                  if (!promotedOnce && !sawCustomDecrypt && bestStreamScore >= 72 && bestStreamURL && ct > 0.35) {
                    var cSrc = String(el.currentSrc || el.src || '');
                    var vw = el.videoWidth || 0;
                    if (cSrc.indexOf('blob:') === 0 && (vw >= 240 || vw === 0)) {
                      reportPromotion(bestStreamURL, 'blob_hls_verified');
                    }
                  }
                }, true);
              }
              return el;
            }

            var origCreateElement = Document.prototype.createElement;
            if (origCreateElement) {
              Document.prototype.createElement = maskNativeFn(function(tagName) {
                var el = origCreateElement.apply(this, arguments);
                if (tagName && String(tagName).toLowerCase() === 'video') {
                  prepareVideoElement(el);
                }
                return el;
              }, origCreateElement);
            }

            if (typeof HTMLMediaElement !== 'undefined') {
              var origLoad = HTMLMediaElement.prototype.load;
              if (origLoad) {
                HTMLMediaElement.prototype.load = maskNativeFn(function() {
                  prepareVideoElement(this);
                  recordCandidate(this.currentSrc || this.src);
                  return origLoad.apply(this, arguments);
                }, origLoad);
              }
              var origPlay = HTMLMediaElement.prototype.play;
              if (origPlay) {
                HTMLMediaElement.prototype.play = maskNativeFn(function() {
                  prepareVideoElement(this);
                  recordCandidate(this.currentSrc || this.src);
                  return origPlay.apply(this, arguments);
                }, origPlay);
              }
              var srcDesc = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'src');
              if (srcDesc && srcDesc.set) {
                Object.defineProperty(HTMLMediaElement.prototype, 'src', {
                  configurable: true,
                  enumerable: srcDesc.enumerable,
                  get: srcDesc.get,
                  set: function(val) {
                    prepareVideoElement(this);
                    recordCandidate(val);
                    return srcDesc.set.call(this, val);
                  }
                });
              }
            }

            var origSetAttr = Element.prototype.setAttribute;
            if (origSetAttr) {
              Element.prototype.setAttribute = maskNativeFn(function(name, value) {
                if (name && String(name).toLowerCase() === 'src') {
                  var tag = (this.tagName || '').toLowerCase();
                  if (tag === 'video' || tag === 'source') {
                    if (tag === 'video') prepareVideoElement(this);
                    else if (this.parentElement && (this.parentElement.tagName || '').toLowerCase() === 'video') {
                      prepareVideoElement(this.parentElement);
                    }
                    recordCandidate(String(value || ''));
                  }
                }
                return origSetAttr.apply(this, arguments);
              }, origSetAttr);
            }

            recordCandidate(location.href);

            var scanExisting = function(root) {
              try {
                if (!root || !root.querySelectorAll) return;
                var vids = root.querySelectorAll('video');
                for (var i = 0; i < vids.length; i++) { prepareVideoElement(vids[i]); }
              } catch (e) {}
            };

            if (typeof MutationObserver !== 'undefined') {
              var mo = new MutationObserver(function(muts) {
                for (var i = 0; i < muts.length; i++) {
                  var added = muts[i].addedNodes;
                  if (!added) continue;
                  for (var j = 0; j < added.length; j++) {
                    var n = added[j];
                    if (!n || n.nodeType !== 1) continue;
                    var t = (n.tagName || '').toLowerCase();
                    if (t === 'video') prepareVideoElement(n);
                    else if (t === 'source') {
                      recordCandidate(n.getAttribute('src') || n.src);
                      if (n.parentElement && (n.parentElement.tagName || '').toLowerCase() === 'video') {
                        prepareVideoElement(n.parentElement);
                      }
                    } else {
                      scanExisting(n);
                    }
                  }
                }
              });
              if (document.documentElement) {
                mo.observe(document.documentElement, { childList: true, subtree: true });
                scanExisting(document.documentElement);
              } else {
                document.addEventListener('DOMContentLoaded', function() {
                  if (document.documentElement) {
                    mo.observe(document.documentElement, { childList: true, subtree: true });
                    scanExisting(document.documentElement);
                  }
                }, { once: true });
              }
            }
          } catch (e) {}
        })();
        """
    }

    private static var backdropUserScript: WKUserScript {
        let backdropJS = """
        (function(){
          try {
            var host = (location.hostname || '').toLowerCase();
            if (host.indexOf('challenges.cloudflare') !== -1 || host.indexOf('accounts.google') !== -1 || host.indexOf('recaptcha') !== -1 || host.indexOf('hcaptcha') !== -1) return;
            if (host.indexOf('streamfree.') !== -1 || host.indexOf('strmfree.') !== -1 || host.indexOf('hydrax.') !== -1 || host.indexOf('abyss') !== -1 || host === 'short.ink' || host.slice(-10) === '.short.ink' || host === 'short.icu' || host.slice(-10) === '.short.icu') return;
            var isTop = (window === window.top);
            var hasVideo = !!document.querySelector('video, .jwplayer, .plyr, .artplayer-app, .video-js, #player');
            if (!isTop && !hasVideo) return;
            var st = document.createElement('style');
            st.textContent = 'html, body { background-color: #000 !important; }';
            (document.head || document.documentElement).appendChild(st);
          } catch(e) {}
        })();
        """
        return WKUserScript(source: backdropJS, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
    }

    private static func aspectKey(for mode: CinemaAspectMode) -> String {
        switch mode {
        case .fit: return "fit"
        case .smartCrop: return "smartCrop"
        case .fill: return "fill"
        case .stretch: return "stretch"
        case .ratio4x3, .ratio5x4, .ratio16x9, .ratio16x10, .ratio18x9, .ratio21x9, .ratio239x1:
            return mode.rawValue
        }
    }

    /// True when the candidate targets (or inline-embeds) an anti-tamper MSE host that requires pristine mode.
    static func candidateIsProtectedEmbed(_ candidate: VBookUpstreamEngine.VBookWebPlayerCandidate) -> Bool {
        if let raw = candidate.url?.trimmingCharacters(in: .whitespacesAndNewlines),
           let host = URL(string: raw)?.host, isMSEWebSocketEmbedHost(host) {
            return true
        }
        if let html = candidate.html?.lowercased(), !html.isEmpty {
            let markers = ["streamfree.", "strmfree.", "hydrax.", "playhydrax.", "abyss", "short.ink", "short.icu"]
            if markers.contains(where: { html.contains($0) }) { return true }
        }
        return false
    }

    private static func refreshUserScripts(
        on controller: WKUserContentController,
        expectedRefererOrigin: String?,
        chromeless: Bool,
        aspectMode: CinemaAspectMode,
        pristine: Bool = false
    ) {
        controller.removeAllUserScripts()
        // Pristine (anti-tamper) loads: no page-world scripts at all — only the isolated `.defaultClient` observer.
        if !pristine {
            controller.addUserScript(
                WKUserScript(
                    source: buildDocumentStartBootstrapJS(expectedRefererOrigin: expectedRefererOrigin),
                    injectionTime: .atDocumentStart,
                    forMainFrameOnly: false
                )
            )
            controller.addUserScript(backdropUserScript)
        }
        controller.addUserScript(
            WKUserScript(
                source: CinemaWebVideoBridge.buildDefaultClientBridgeJS(
                    chromeless: chromeless,
                    aspectKey: aspectKey(for: aspectMode)
                ),
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: false,
                in: .defaultClient
            )
        )
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(isLoading: $isLoading, bridge: bridge, onPromoteToNativeStream: onPromoteToNativeStream)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsPictureInPictureMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.preferences.isElementFullscreenEnabled = true

        let refererStr = Self.candidateRefererString(from: candidate)
        let pristine = Self.candidateIsProtectedEmbed(candidate)
        Self.refreshUserScripts(
            on: config.userContentController,
            expectedRefererOrigin: Self.refererOriginString(from: refererStr) ?? refererStr,
            chromeless: chromeless,
            aspectMode: aspectMode,
            pristine: pristine
        )
        let proxy = WeakScriptMessageProxy(delegate: context.coordinator)
        context.coordinator.snifferProxy = proxy
        // The page-world sniffer handler exposes `window.webkit.messageHandlers` to every frame's page world —
        // a classic in-app-WebView fingerprint. Only register it for non-protected loads (see `loadCandidate`).
        config.userContentController.add(proxy, contentWorld: .defaultClient, name: CinemaWebVideoBridge.bridgeHandlerName)

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        context.coordinator.webView = webView
        context.coordinator.bridge = bridge
        bridge?.webView = webView
        bridge?.chromelessEnabled = chromeless
        bridge?.aspectMode = aspectMode
        bridge?.applyWebViewInteractivity()

        webView.customUserAgent = Self.effectiveMobileSafariUserAgent(from: candidate.headers)

        loadCandidate(into: webView, coordinator: context.coordinator)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onPromoteToNativeStream = onPromoteToNativeStream
        context.coordinator.webView = webView
        context.coordinator.bridge = bridge
        bridge?.webView = webView
        if let bridge {
            if bridge.chromelessEnabled != chromeless {
                bridge.setChromeless(chromeless)
            }
            if bridge.aspectMode != aspectMode {
                bridge.setAspectMode(aspectMode)
            }
        }
        let key = "\(candidate.url ?? "")|\(candidate.html ?? "")|\(reloadToken)"
        if context.coordinator.lastLoadedKey != key {
            loadCandidate(into: webView, coordinator: context.coordinator)
        }
    }

    private func loadCandidate(into webView: WKWebView, coordinator: Coordinator) {
        let key = "\(candidate.url ?? "")|\(candidate.html ?? "")|\(reloadToken)"
        coordinator.cancelSubframeWatchdog()
        coordinator.lastLoadedKey = key
        coordinator.didPromoteCurrentKey = false
        coordinator.didAttemptIframe403Fallback = false
        coordinator.didAttemptTopLevelFromIframeFallback = false
        coordinator.didReceiveSubframeBoot = false
        coordinator.activeCandidateHeaders = candidate.headers
        let preserveResume = bridge?.pendingResumeSeconds
        bridge?.resetForNewLoad(resumeAt: preserveResume)
        bridge?.webView = webView
        bridge?.chromelessEnabled = chromeless
        bridge?.aspectMode = aspectMode
        bridge?.applyWebViewInteractivity()

        let enforcedUA = Self.effectiveMobileSafariUserAgent(from: candidate.headers)
        if webView.customUserAgent != enforcedUA {
            webView.customUserAgent = enforcedUA
        }

        let refererStr = Self.candidateRefererString(from: candidate)
        let rawRefererURL = refererStr.flatMap(URL.init(string:))
        coordinator.expectedReferer = refererStr

        let pristine = Self.candidateIsProtectedEmbed(candidate)
        bridge?.antiTamperPassive = pristine
        let ucc = webView.configuration.userContentController
        let wantsSniffer = !pristine
        if wantsSniffer != coordinator.snifferRegistered {
            if wantsSniffer, let proxy = coordinator.snifferProxy {
                ucc.add(proxy, name: Self.snifferHandlerName)
            } else {
                ucc.removeScriptMessageHandler(forName: Self.snifferHandlerName)
            }
            coordinator.snifferRegistered = wantsSniffer
        }

        let targetURLFromCandidate: URL? = {
            guard let urlStr = candidate.url?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !urlStr.isEmpty else { return nil }
            return URL(string: urlStr)
        }()
        let validHTTPSOrigin = Self.validHTTPSRefererOriginURL(
            rawReferer: refererStr,
            fallbackTargetURL: targetURLFromCandidate
        )
        coordinator.fallbackBaseURL = validHTTPSOrigin

        Self.refreshUserScripts(
            on: webView.configuration.userContentController,
            expectedRefererOrigin: Self.refererOriginString(from: refererStr) ?? validHTTPSOrigin.absoluteString,
            chromeless: chromeless,
            aspectMode: aspectMode,
            pristine: pristine
        )

        DispatchQueue.main.async {
            coordinator.isLoading.wrappedValue = true
        }

        // 1) Explicit inline HTML (e.g. Phim AI Hot YouTube iframe)
        if let rawHTML = candidate.html, !rawHTML.isEmpty {
            coordinator.pendingEmbedURL = nil
            coordinator.isLoadedViaIframeWrapper = true
            coordinator.wrapperBaseURL = validHTTPSOrigin
            coordinator.allowNextWrapperMainFrameLoad = true
            webView.scrollView.contentInset = .zero
            let isVert = Self.isVerticalShortEmbed(rawHTML)
            let isYT = rawHTML.lowercased().contains("youtube.com") || rawHTML.lowercased().contains("youtu.be")
            let refPolicy = isYT ? "strict-origin-when-cross-origin" : "unsafe-url"
            let fullHTML = rawHTML.lowercased().contains("<html")
                ? rawHTML
                : Self.buildWrapperHTML(innerHTML: rawHTML, isVerticalShort: isVert, referrerPolicy: refPolicy, chromeless: chromeless)
            webView.loadHTMLString(fullHTML, baseURL: validHTTPSOrigin)
            return
        }

        guard let targetURL = targetURLFromCandidate else {
            coordinator.pendingEmbedURL = nil
            coordinator.isLoadedViaIframeWrapper = false
            coordinator.wrapperBaseURL = nil
            coordinator.allowNextWrapperMainFrameLoad = false
            DispatchQueue.main.async { coordinator.isLoading.wrappedValue = false }
            return
        }

        coordinator.pendingEmbedURL = targetURL

        // 2) Cross-origin & iframe-only embed hosts (streamfree.vip / Hydrax / Abyss / YouTube embed / Vidsrc / etc.):
        //    Load via loadHTMLString(iframeWrapper, baseURL: validHTTPSOrigin) ON THE FIRST LOAD (never wait for HTTP 403!).
        if Self.shouldWrapInIframe(embedURL: targetURL, baseURL: rawRefererURL) {
            let urlStr = targetURL.absoluteString
            let isVert = Self.isVerticalShortEmbed(urlStr)
            let isYT = Self.isYouTubeHost(targetURL.host ?? "")
            let isMSEHost = Self.isMSEWebSocketEmbedHost(targetURL.host ?? "")
            let refPolicy = isYT ? "strict-origin-when-cross-origin" : "unsafe-url"
            let iframeHTML = Self.buildWrapperHTML(
                innerHTML: Self.buildIframeTag(for: urlStr),
                isVerticalShort: isVert,
                referrerPolicy: refPolicy,
                chromeless: chromeless && !isMSEHost
            )
            coordinator.isLoadedViaIframeWrapper = true
            coordinator.wrapperBaseURL = validHTTPSOrigin
            coordinator.allowNextWrapperMainFrameLoad = true
            webView.scrollView.contentInset = .zero
            webView.loadHTMLString(iframeHTML, baseURL: validHTTPSOrigin)
            if !isMSEHost {
                coordinator.armSubframeWatchdog(for: targetURL, expectedKey: key)
            }
            return
        }

        // 3) Direct top-level URLRequest for Google Drive & full watch pages (zero 52pt vertical offset so 100vh/fixed players align cleanly).
        coordinator.loadTopLevelDirectRequest(targetURL: targetURL, into: webView, enforcedUA: enforcedUA)
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.cancelSubframeWatchdog()
        uiView.stopLoading()
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: Self.snifferHandlerName)
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: CinemaWebVideoBridge.bridgeHandlerName, contentWorld: .defaultClient)
        uiView.configuration.userContentController.removeAllUserScripts()
        uiView.loadHTMLString("", baseURL: nil)
        uiView.navigationDelegate = nil
        uiView.uiDelegate = nil
        if coordinator.bridge?.webView === uiView {
            coordinator.bridge?.webView = nil
        }
    }

    private final class WeakScriptMessageProxy: NSObject, WKScriptMessageHandler {
        weak var delegate: WKScriptMessageHandler?

        init(delegate: WKScriptMessageHandler) {
            self.delegate = delegate
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            delegate?.userContentController(userContentController, didReceive: message)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        let isLoading: Binding<Bool>
        weak var bridge: CinemaWebVideoBridge?
        var onPromoteToNativeStream: ((URL, [String: String]) -> Void)?
        weak var webView: WKWebView?
        var lastLoadedKey: String = ""
        var pendingEmbedURL: URL?
        var fallbackBaseURL: URL?
        var expectedReferer: String?
        var activeCandidateHeaders: [String: String] = [:]
        var isLoadedViaIframeWrapper = false
        var wrapperBaseURL: URL?
        var allowNextWrapperMainFrameLoad = false
        var didAttemptIframe403Fallback = false
        var didAttemptTopLevelFromIframeFallback = false
        var didReceiveSubframeBoot = false
        var didPromoteCurrentKey = false
        var snifferProxy: WKScriptMessageHandler?
        var snifferRegistered = false
        private var subframeWatchdogWorkItem: DispatchWorkItem?

        init(
            isLoading: Binding<Bool>,
            bridge: CinemaWebVideoBridge?,
            onPromoteToNativeStream: ((URL, [String: String]) -> Void)?
        ) {
            self.isLoading = isLoading
            self.bridge = bridge
            self.onPromoteToNativeStream = onPromoteToNativeStream
        }

        func cancelSubframeWatchdog() {
            subframeWatchdogWorkItem?.cancel()
            subframeWatchdogWorkItem = nil
        }

        func armSubframeWatchdog(for targetURL: URL, expectedKey: String) {
            cancelSubframeWatchdog()
            let work = DispatchWorkItem { [weak self] in
                guard let self,
                      self.lastLoadedKey == expectedKey,
                      self.isLoadedViaIframeWrapper,
                      !self.didReceiveSubframeBoot,
                      !self.didAttemptTopLevelFromIframeFallback,
                      let wv = self.webView else { return }
                self.fallbackFromIframeToTopLevel(targetURL: targetURL, on: wv)
            }
            subframeWatchdogWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: work)
        }

        func loadTopLevelDirectRequest(targetURL: URL, into webView: WKWebView, enforcedUA: String? = nil) {
            cancelSubframeWatchdog()
            isLoadedViaIframeWrapper = false
            wrapperBaseURL = nil
            allowNextWrapperMainFrameLoad = false
            webView.scrollView.contentInset = .zero

            let ua = enforcedUA ?? webView.customUserAgent ?? CinemaWebPlayerView.effectiveMobileSafariUserAgent(from: activeCandidateHeaders)
            var req = URLRequest(url: targetURL)
            req.timeoutInterval = 25
            for (k, v) in activeCandidateHeaders {
                let low = k.lowercased()
                if low == "user-agent" { continue }
                if low == "accept-encoding", v.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "identity" {
                    continue
                }
                req.setValue(v, forHTTPHeaderField: k)
            }
            req.setValue(ua, forHTTPHeaderField: "User-Agent")
            if req.value(forHTTPHeaderField: "Referer") == nil, let expectedReferer, !expectedReferer.isEmpty {
                req.setValue(expectedReferer, forHTTPHeaderField: "Referer")
            }
            webView.load(req)
        }

        func fallbackFromIframeToTopLevel(targetURL: URL, on webView: WKWebView) {
            guard !didAttemptTopLevelFromIframeFallback else { return }
            didAttemptTopLevelFromIframeFallback = true
            cancelSubframeWatchdog()
            DispatchQueue.main.async { [weak self, weak webView] in
                guard let self, let webView else { return }
                self.isLoading.wrappedValue = true
                self.loadTopLevelDirectRequest(targetURL: targetURL, into: webView)
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == CinemaWebVideoBridge.bridgeHandlerName {
                if let dict = message.body as? [String: Any] {
                    let frameInfo = message.frameInfo
                    let wv = message.webView ?? self.webView
                    Task { @MainActor [weak self] in
                        self?.bridge?.handleBridgeMessage(dict, frameInfo: frameInfo, webView: wv)
                    }
                }
                return
            }

            guard message.name == CinemaWebPlayerView.snifferHandlerName else { return }

            if let dict = message.body as? [String: Any],
               let msgType = dict["type"] as? String,
               msgType == "subframe_boot" {
                didReceiveSubframeBoot = true
                cancelSubframeWatchdog()
                if (dict["isTurnstile"] as? Bool) == true {
                    Task { @MainActor [weak self] in
                        guard let bridge = self?.bridge else { return }
                        if !bridge.requiresInteractiveWebControls {
                            bridge.requiresInteractiveWebControls = true
                            bridge.applyWebViewInteractivity()
                            bridge.onChallengeDetected?()
                        }
                    }
                    if isLoadedViaIframeWrapper,
                       !didAttemptTopLevelFromIframeFallback,
                       let targetURL = pendingEmbedURL,
                       !CinemaWebPlayerView.isMSEWebSocketEmbedHost(targetURL.host ?? ""),
                       let wv = message.webView ?? self.webView {
                        // Cross-origin Turnstile inside an iframe is blocked by WebKit ITP; escalate to top-level immediately!
                        fallbackFromIframeToTopLevel(targetURL: targetURL, on: wv)
                    }
                }
                return
            }

            guard !didPromoteCurrentKey,
                  onPromoteToNativeStream != nil else { return }
            let rawURLStr: String
            var pageURLStr: String?
            var sniffedHeaders: [String: String] = [:]
            if let dict = message.body as? [String: Any], let u = dict["url"] as? String {
                rawURLStr = u.trimmingCharacters(in: .whitespacesAndNewlines)
                pageURLStr = (dict["pageURL"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                if let hMap = dict["headers"] as? [String: String] {
                    sniffedHeaders = hMap
                }
            } else if let s = message.body as? String {
                rawURLStr = s.trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                return
            }
            guard !rawURLStr.isEmpty,
                  let streamURL = URL(string: rawURLStr),
                  let scheme = streamURL.scheme?.lowercased(),
                  (scheme == "https" || scheme == "http"),
                  !CinemaWebPlayerView.isBlockedAdOrRedirectURL(streamURL),
                  !LiveMangaSourceEngine.isBlockedSentinelStreamURL(rawURLStr) else {
                return
            }

            didPromoteCurrentKey = true
            let wv = message.webView ?? self.webView
            let activeUA = wv?.customUserAgent ?? CinemaWebPlayerView.effectiveMobileSafariUserAgent(from: activeCandidateHeaders)
            let activePageRef: String = {
                if let p = pageURLStr, p.hasPrefix("http") { return p }
                if let cur = wv?.url?.absoluteString, cur.hasPrefix("http") { return cur }
                return expectedReferer ?? streamURL.absoluteString
            }()
            var baseHeadersSnapshot = activeCandidateHeaders
            for (hk, hv) in sniffedHeaders where !hv.isEmpty {
                baseHeadersSnapshot[hk] = hv
            }
            let promoteCallback = onPromoteToNativeStream
            let keyAtCapture = lastLoadedKey

            guard let cookieStore = wv?.configuration.websiteDataStore.httpCookieStore else {
                promoteStream(
                    streamURL: streamURL,
                    cookiePairs: [],
                    referer: activePageRef,
                    userAgent: activeUA,
                    baseHeaders: baseHeadersSnapshot,
                    expectedKey: keyAtCapture,
                    callback: promoteCallback
                )
                return
            }

            let targetHost = (streamURL.host ?? "").lowercased()
            let pageHost = (URL(string: activePageRef)?.host ?? "").lowercased()
            cookieStore.getAllCookies { [weak self] cookies in
                let now = Date()
                var pairs: [String] = []
                var seenNames = Set<String>()
                for cookie in cookies {
                    if let exp = cookie.expiresDate, exp <= now { continue }
                    let dom = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                    guard !dom.isEmpty else { continue }
                    let matchesStream = !targetHost.isEmpty && (targetHost == dom || targetHost.hasSuffix(".\(dom)"))
                    let matchesPage = !pageHost.isEmpty && (pageHost == dom || pageHost.hasSuffix(".\(dom)"))
                    if matchesStream || matchesPage {
                        if seenNames.insert(cookie.name).inserted {
                            pairs.append("\(cookie.name)=\(cookie.value)")
                        }
                        HTTPCookieStorage.shared.setCookie(cookie)
                    }
                }
                DispatchQueue.main.async {
                    self?.promoteStream(
                        streamURL: streamURL,
                        cookiePairs: pairs,
                        referer: activePageRef,
                        userAgent: activeUA,
                        baseHeaders: baseHeadersSnapshot,
                        expectedKey: keyAtCapture,
                        callback: promoteCallback
                    )
                }
            }
        }

        private func promoteStream(
            streamURL: URL,
            cookiePairs: [String],
            referer: String,
            userAgent: String,
            baseHeaders: [String: String],
            expectedKey: String,
            callback: ((URL, [String: String]) -> Void)?
        ) {
            guard expectedKey == lastLoadedKey, let callback else { return }
            var merged: [String: String] = [:]
            func setHeaderCaseInsensitive(_ key: String, _ val: String) {
                for existing in Array(merged.keys) where existing.caseInsensitiveCompare(key) == .orderedSame {
                    merged.removeValue(forKey: existing)
                }
                merged[key] = val
            }
            for (k, v) in baseHeaders where !v.isEmpty {
                if k.caseInsensitiveCompare("Accept-Encoding") == .orderedSame,
                   v.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "identity" {
                    continue
                }
                setHeaderCaseInsensitive(k, v)
            }
            setHeaderCaseInsensitive("User-Agent", userAgent)
            if !referer.isEmpty {
                setHeaderCaseInsensitive("Referer", referer)
                if let refURL = URL(string: referer), let sch = refURL.scheme, let h = refURL.host {
                    let orig = refURL.port.map { "\(sch)://\(h):\($0)" } ?? "\(sch)://\(h)"
                    setHeaderCaseInsensitive("Origin", orig)
                }
            }
            if !cookiePairs.isEmpty {
                setHeaderCaseInsensitive("Cookie", cookiePairs.joined(separator: "; "))
            }
            if let host = streamURL.host?.lowercased(), !host.isEmpty {
                CloudHTTPAuthRegistry.shared.register(
                    host: host,
                    headers: merged,
                    allowHTTP: streamURL.scheme?.lowercased() == "http"
                )
            }
            CloudHTTPAuthRegistry.shared.register(urlPrefix: streamURL.absoluteString, headers: merged)
            callback(streamURL, merged)
        }

        private func matchesWrapperBaseOrigin(_ url: URL) -> Bool {
            guard let base = wrapperBaseURL else { return false }
            let s1 = (url.scheme ?? "").lowercased()
            let s2 = (base.scheme ?? "").lowercased()
            let h1 = (url.host ?? "").lowercased()
            let h2 = (base.host ?? "").lowercased()
            guard s1 == s2, !h1.isEmpty, h1 == h2, url.port == base.port else { return false }
            let p = url.path
            return (p.isEmpty || p == "/") && (url.query == nil || url.query?.isEmpty == true)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let reqURL = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            // 1) Block ad/gambling/app-store redirect schemes & known malicious ad domains
            if CinemaWebPlayerView.isBlockedAdOrRedirectURL(reqURL) {
                decisionHandler(.cancel)
                return
            }
            // 2) Block target="_blank" popup navigations
            if navigationAction.targetFrame == nil {
                decisionHandler(.cancel)
                return
            }
            // 3) When loaded via <iframe> wrapper, lock the main frame strictly to `wrapperBaseURL`
            //    so `window.top.location` / `<a target="_top">` ad hijacks are 100% cancelled without needing `sandbox`!
            if isLoadedViaIframeWrapper, navigationAction.targetFrame?.isMainFrame == true {
                let scheme = (reqURL.scheme ?? "").lowercased()
                if scheme == "about" || scheme == "data" {
                    decisionHandler(.allow)
                    return
                }
                if allowNextWrapperMainFrameLoad && matchesWrapperBaseOrigin(reqURL) {
                    allowNextWrapperMainFrameLoad = false
                    decisionHandler(.allow)
                    return
                }
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse,
            decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
        ) {
            // Layer 1 (0ms): If an iframe-wrapped child frame returns X-Frame-Options: DENY/SAMEORIGIN or CSP frame-ancestors blocking our wrapper,
            // cancel the blocked subframe immediately and reload the target URL as a direct top-level URLRequest!
            if !navigationResponse.isForMainFrame,
               isLoadedViaIframeWrapper,
               !didAttemptTopLevelFromIframeFallback,
               let http = navigationResponse.response as? HTTPURLResponse,
               let targetURL = pendingEmbedURL {
                let respHost = (http.url?.host ?? "").lowercased()
                let targetHost = (targetURL.host ?? "").lowercased()
                let isPrimarySubframe = respHost == targetHost
                    || respHost.hasSuffix(".\(targetHost)")
                    || targetHost.hasSuffix(".\(respHost)")
                    || !didReceiveSubframeBoot
                if isPrimarySubframe && CinemaWebPlayerView.isIframeBlockedByResponseHeaders(response: http, wrapperOrigin: wrapperBaseURL) {
                    decisionHandler(.cancel)
                    fallbackFromIframeToTopLevel(targetURL: targetURL, on: webView)
                    return
                }
            }

            // Backup 1-shot iframe wrapper fallback if a direct top-level load returns HTTP 403 on a non-Drive host
            if navigationResponse.isForMainFrame,
               !isLoadedViaIframeWrapper,
               !didAttemptIframe403Fallback,
               !didAttemptTopLevelFromIframeFallback,
               let http = navigationResponse.response as? HTTPURLResponse,
               http.statusCode == 403,
               let targetURL = pendingEmbedURL,
               let host = targetURL.host,
               !CinemaWebPlayerView.isGoogleDriveHost(host) {
                didAttemptIframe403Fallback = true
                decisionHandler(.cancel)
                let baseURL = fallbackBaseURL ?? CinemaWebPlayerView.validHTTPSRefererOriginURL(
                    rawReferer: expectedReferer,
                    fallbackTargetURL: targetURL
                )
                let urlStr = targetURL.absoluteString
                let isVert = CinemaWebPlayerView.isVerticalShortEmbed(urlStr)
                let isYT = CinemaWebPlayerView.isYouTubeHost(host)
                let refPolicy = isYT ? "strict-origin-when-cross-origin" : "unsafe-url"
                let isMSEHost = CinemaWebPlayerView.isMSEWebSocketEmbedHost(host)
                let chromelessNow = MainActor.assumeIsolated { self.bridge?.chromelessEnabled ?? true }
                let iframeHTML = CinemaWebPlayerView.buildWrapperHTML(
                    innerHTML: CinemaWebPlayerView.buildIframeTag(for: urlStr),
                    isVerticalShort: isVert,
                    referrerPolicy: refPolicy,
                    chromeless: chromelessNow && !isMSEHost
                )
                isLoadedViaIframeWrapper = true
                wrapperBaseURL = baseURL
                allowNextWrapperMainFrameLoad = true
                DispatchQueue.main.async {
                    webView.scrollView.contentInset = .zero
                    webView.loadHTMLString(iframeHTML, baseURL: baseURL)
                }
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            DispatchQueue.main.async { self.isLoading.wrappedValue = true }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.isLoading.wrappedValue = false
            }
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 700_000_000)
                guard let bridge = self?.bridge, !bridge.isPlaying, !bridge.requiresInteractiveWebControls else { return }
                bridge.kickstartAutoplay()
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            let nsErr = error as NSError
            if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled && (didAttemptIframe403Fallback || didAttemptTopLevelFromIframeFallback || isLoadedViaIframeWrapper) {
                return
            }
            DispatchQueue.main.async { self.isLoading.wrappedValue = false }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let nsErr = error as NSError
            if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled && (didAttemptIframe403Fallback || didAttemptTopLevelFromIframeFallback || isLoadedViaIframeWrapper) {
                return
            }
            DispatchQueue.main.async { self.isLoading.wrappedValue = false }
        }

        // Block popup ad windows cleanly
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            nil
        }
    }
}
