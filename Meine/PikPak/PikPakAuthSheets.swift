import Combine
import SwiftUI
import WebKit

/// Coordinator bridging PikPak API verification requests to a single coalesced human-solved WebView sheet.
/// Never auto-clicks or defeats CAPTCHAs: presents PikPak's own verification page directly to the user,
/// pauses/resumes cleanly if cancelled, and guards against stealing focus while background audio plays.
@MainActor
final class PikPakVerificationCoordinator: ObservableObject {
    static let shared = PikPakVerificationCoordinator()

    struct PendingChallenge: Identifiable {
        let id = UUID()
        let reason: String
        let verificationURL: URL?
    }

    @Published var activeChallenge: PendingChallenge? = nil
    private var waiters: [(id: UUID, continuation: CheckedContinuation<Bool, Never>)] = []

    private init() {}

    /// Presents the PikPak sign-in / verification WebView once for all concurrent callers and waits for the user to finish or cancel.
    func requestHumanVerification(reason: String, verificationURL: URL? = nil) async -> Bool {
        // Never hijack the user's screen if the app is running in the background (e.g. background audio playback)
        if UIApplication.shared.applicationState == .background {
            return false
        }
        let waiterID = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                if Task.isCancelled {
                    cont.resume(returning: false)
                    return
                }
                waiters.append((id: waiterID, continuation: cont))
                if activeChallenge == nil {
                    activeChallenge = PendingChallenge(reason: reason, verificationURL: verificationURL)
                }
            }
        } onCancel: {
            Task { @MainActor in
                self.cancelWaiter(id: waiterID)
            }
        }
    }

    private func cancelWaiter(id: UUID) {
        if let idx = waiters.firstIndex(where: { $0.id == id }) {
            let w = waiters.remove(at: idx)
            w.continuation.resume(returning: false)
        }
        if waiters.isEmpty {
            activeChallenge = nil
        }
    }

    func finish(succeeded: Bool) {
        activeChallenge = nil
        let pending = waiters
        waiters.removeAll()
        for w in pending {
            w.continuation.resume(returning: succeeded)
        }
    }
}

/// Interactive PikPak WebView sign-in & human-verification sheet using PikPak's dedicated persistent `WKWebsiteDataStore`.
/// Installs a read-only observer capturing PikPak's live `Authorization`, `X-Device-Id`, `X-Captcha-Token`,
/// and `localStorage` tokens once the human user finishes logging in or solving PikPak's verification prompt.
struct PikPakWebAuthSheet: View {
    let title: String
    let subtitle: String
    let startURL: URL
    var onComplete: (Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var statusText = "Đăng nhập PikPak"
    @State private var capturedSession = false
    @State private var isLoading = true

    var body: some View {
        CompatNavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: capturedSession ? "checkmark.circle.fill" : "shield.lefthalf.filled")
                        .foregroundStyle(capturedSession ? .green : .blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(subtitle)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                        if statusText != subtitle {
                            Text(statusText)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    Spacer()
                    if isLoading {
                        ProgressView().controlSize(.small)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial)

                PikPakAuthWebViewRepresentable(
                    startURL: startURL,
                    onLoadingChanged: { isLoading = $0 },
                    onSessionCaptured: { label in
                        capturedSession = true
                        statusText = "Đã đồng bộ phiên PikPak (\(label))"
                        HapticTap.medium()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                            onComplete(true)
                            dismiss()
                        }
                    }
                )
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") {
                        onComplete(capturedSession)
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if PikPakAuthSession.shared.hasSignedInSession {
                        Button("Xong") {
                            onComplete(true)
                            dismiss()
                        }
                        .compatFontWeight(.semibold)
                    }
                }
            }
        }
        .interactiveDismissDisabled(false)
        .onDisappear {
            if !capturedSession {
                onComplete(false)
            }
        }
    }
}

/// Thin WeakScriptMessageHandler avoiding `WKUserContentController` retain cycles.
private final class WeakPikPakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

private struct PikPakAuthWebViewRepresentable: UIViewRepresentable {
    let startURL: URL
    let onLoadingChanged: (Bool) -> Void
    let onSessionCaptured: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onLoadingChanged: onLoadingChanged, onSessionCaptured: onSessionCaptured)
    }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = PikPakAuthSession.shared.persistentWebDataStore()
        cfg.allowsInlineMediaPlayback = true

        // Read-only observer for PikPak's web client own `fetch`/`XHR` headers and `localStorage` credentials.
        let observerJS = """
        (function() {
          if (window.__meinePikPakObs) return;
          window.__meinePikPakObs = true;
          function post(payload) {
            try { window.webkit.messageHandlers.meinePikPakAuth.postMessage(payload); } catch(e) {}
          }
          function scanHeaders(headers, url) {
            if (!headers || !url) return;
            var u = String(url);
            if (u.indexOf('mypikpak.com') === -1) return;
            var out = { type: 'headers', url: u };
            function pick(k, v) {
              if (!k || !v) return;
              var lk = String(k).toLowerCase();
              if (lk === 'authorization') out.authorization = String(v);
              else if (lk === 'x-device-id') out.deviceId = String(v);
              else if (lk === 'x-captcha-token') out.captchaToken = String(v);
              else if (lk === 'x-client-id') out.clientId = String(v);
              else if (lk === 'x-client-version') out.clientVersion = String(v);
            }
            try {
              if (headers instanceof Headers) {
                headers.forEach(function(v, k) { pick(k, v); });
              } else if (Array.isArray(headers)) {
                headers.forEach(function(p) { if (p && p.length >= 2) pick(p[0], p[1]); });
              } else if (typeof headers === 'object') {
                Object.keys(headers).forEach(function(k) { pick(k, headers[k]); });
              }
            } catch(e) {}
            if (out.authorization || out.captchaToken || out.deviceId) post(out);
          }
          try {
            var origFetch = window.fetch;
            window.fetch = function(input, init) {
              try {
                var url = (typeof input === 'string') ? input : (input && input.url);
                if (init && init.headers) scanHeaders(init.headers, url);
                else if (input && input.headers) scanHeaders(input.headers, url);
              } catch(e) {}
              return origFetch.apply(this, arguments);
            };
          } catch(e) {}
          try {
            var origOpen = XMLHttpRequest.prototype.open;
            var origSet = XMLHttpRequest.prototype.setRequestHeader;
            XMLHttpRequest.prototype.open = function(m, u) {
              this.__mpURL = u;
              this.__mpHeaders = {};
              return origOpen.apply(this, arguments);
            };
            XMLHttpRequest.prototype.setRequestHeader = function(k, v) {
              if (this.__mpHeaders) this.__mpHeaders[k] = v;
              scanHeaders(this.__mpHeaders, this.__mpURL);
              return origSet.apply(this, arguments);
            };
          } catch(e) {}
          function scanStorage() {
            try {
              var out = { type: 'storage' };
              for (var i = 0; i < localStorage.length; i++) {
                var key = localStorage.key(i);
                if (!key) continue;
                var val = localStorage.getItem(key);
                if (!val) continue;
                var lk = key.toLowerCase();
                if (lk.indexOf('credentials_') === 0 || lk.indexOf('token') !== -1 || lk.indexOf('deviceid') !== -1 || lk.indexOf('captcha') !== -1) {
                  out[key] = val;
                }
              }
              if (Object.keys(out).length > 1) post(out);
            } catch(e) {}
          }
          setInterval(scanStorage, 1200);
          setTimeout(scanStorage, 400);
        })();
        """
        cfg.userContentController.addUserScript(
            WKUserScript(source: observerJS, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        )
        cfg.userContentController.add(WeakPikPakMessageHandler(context.coordinator), name: "meinePikPakAuth")

        let wv = WKWebView(frame: .zero, configuration: cfg)
        MeineSecurityHardening.hardenWebView(wv)
        wv.navigationDelegate = context.coordinator
        wv.allowsBackForwardNavigationGestures = true
        wv.customUserAgent = LiveMangaSourceEngine.browserUA
        wv.load(URLRequest(url: startURL))
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "meinePikPakAuth")
        uiView.stopLoading()
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        private let onLoadingChanged: (Bool) -> Void
        private let onSessionCaptured: (String) -> Void
        private var didNotifyComplete = false

        init(onLoadingChanged: @escaping (Bool) -> Void, onSessionCaptured: @escaping (String) -> Void) {
            self.onLoadingChanged = onLoadingChanged
            self.onSessionCaptured = onSessionCaptured
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            onLoadingChanged(true)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onLoadingChanged(false)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            onLoadingChanged(false)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "meinePikPakAuth",
                  let dict = message.body as? [String: Any] else { return }

            let kind = (dict["type"] as? String) ?? ""
            if kind == "headers" {
                var accessTok: String?
                if let auth = dict["authorization"] as? String {
                    let parts = auth.split(separator: " ", maxSplits: 1)
                    if parts.count == 2 {
                        accessTok = String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
                let devID = dict["deviceId"] as? String
                let captcha = dict["captchaToken"] as? String
                let clientID = dict["clientId"] as? String
                let clientVer = dict["clientVersion"] as? String

                if accessTok != nil || captcha != nil || devID != nil {
                    PikPakAuthSession.shared.updateTokens(
                        accessToken: accessTok,
                        captchaToken: captcha,
                        deviceID: devID,
                        clientID: clientID,
                        clientVersion: clientVer
                    )
                    if !didNotifyComplete, PikPakAuthSession.shared.hasSignedInSession,
                       let cur = PikPakAuthSession.shared.currentSession(),
                       !cur.accessToken.isEmpty {
                        didNotifyComplete = true
                        onSessionCaptured(PikPakAuthSession.shared.accountDisplayLabel)
                    }
                }
            } else if kind == "storage" {
                var foundAccess: String?
                var foundRefresh: String?
                var foundUserID: String?
                var foundDevice: String?
                var foundCaptcha: String?
                var foundEmail: String?

                for (k, rawV) in dict where k != "type" {
                    guard let valStr = rawV as? String, !valStr.isEmpty else { continue }
                    let lk = k.lowercased()
                    if lk == "deviceid" || lk == "x-device-id" {
                        foundDevice = valStr.trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
                    }
                    if valStr.first == "{",
                       let data = valStr.data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                        if let at = obj["access_token"] as? String, !at.isEmpty { foundAccess = at }
                        if let rt = obj["refresh_token"] as? String, !rt.isEmpty { foundRefresh = rt }
                        if let uid = (obj["sub"] as? String) ?? (obj["user_id"] as? String), !uid.isEmpty { foundUserID = uid }
                        if let ct = obj["captcha_token"] as? String, !ct.isEmpty { foundCaptcha = ct }
                        if let em = (obj["email"] as? String) ?? (obj["name"] as? String), !em.isEmpty { foundEmail = em }
                    }
                }
                if foundAccess != nil || foundRefresh != nil || foundCaptcha != nil || foundDevice != nil {
                    PikPakAuthSession.shared.updateTokens(
                        accessToken: foundAccess,
                        refreshToken: foundRefresh,
                        captchaToken: foundCaptcha,
                        deviceID: foundDevice,
                        emailOrLabel: foundEmail,
                        userID: foundUserID
                    )
                    if !didNotifyComplete, foundAccess != nil {
                        didNotifyComplete = true
                        onSessionCaptured(PikPakAuthSession.shared.accountDisplayLabel)
                    }
                }
            }
        }
    }
}

/// Offscreen one-shot session sync using the ALREADY signed-in `PikPakAuthSession.webDataStoreUUID`
/// so expired `X-Captcha-Token` / `access_token` can refresh silently when PikPak does not require a human challenge.
@MainActor
final class PikPakOffscreenTokenRefresher: NSObject, WKScriptMessageHandler {
    private var webView: WKWebView?
    private var continuation: CheckedContinuation<Bool, Never>?
    private var timeoutTask: Task<Void, Never>?

    func refreshTokensSilently(timeoutSeconds: Double = 6.0) async -> Bool {
        guard PikPakAuthSession.shared.hasSignedInSession else { return false }
        return await withCheckedContinuation { cont in
            self.continuation = cont
            let cfg = WKWebViewConfiguration()
            cfg.websiteDataStore = PikPakAuthSession.shared.persistentWebDataStore()
            let js = """
            (function(){
              function post(p){ try { window.webkit.messageHandlers.mpSilent.postMessage(p); } catch(e){} }
              var origFetch = window.fetch;
              window.fetch = function(input, init) {
                try {
                  var u = typeof input === 'string' ? input : (input && input.url) || '';
                  if (u.indexOf('mypikpak.com') !== -1) {
                    var h = (init && init.headers) || (input && input.headers);
                    var out = {};
                    if (h instanceof Headers) { h.forEach(function(v,k){ out[k.toLowerCase()] = v; }); }
                    else if (h && typeof h === 'object') { Object.keys(h).forEach(function(k){ out[k.toLowerCase()] = h[k]; }); }
                    if (out['x-captcha-token'] || out['authorization']) post(out);
                  }
                } catch(e){}
                return origFetch.apply(this, arguments);
              };
            })();
            """
            cfg.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: false))
            cfg.userContentController.add(WeakPikPakMessageHandler(self), name: "mpSilent")
            let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 640), configuration: cfg)
            MeineSecurityHardening.hardenWebView(wv)
            wv.customUserAgent = LiveMangaSourceEngine.browserUA
            self.webView = wv
            if let url = URL(string: "https://mypikpak.com/drive/all") {
                wv.load(URLRequest(url: url))
            }
            self.timeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                self?.finish(false)
            }
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let dict = message.body as? [String: Any] else { return }
        var accessTok: String?
        if let auth = dict["authorization"] as? String {
            let parts = auth.split(separator: " ", maxSplits: 1)
            if parts.count == 2 { accessTok = String(parts[1]) }
        }
        let captcha = dict["x-captcha-token"] as? String
        let device = dict["x-device-id"] as? String
        if captcha != nil || accessTok != nil {
            PikPakAuthSession.shared.updateTokens(
                accessToken: accessTok,
                captchaToken: captcha,
                deviceID: device
            )
            if captcha != nil {
                finish(true)
            }
        }
    }

    private func finish(_ ok: Bool) {
        timeoutTask?.cancel()
        timeoutTask = nil
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "mpSilent")
        webView?.stopLoading()
        webView = nil
        continuation?.resume(returning: ok)
        continuation = nil
    }
}
