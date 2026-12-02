import AppKit
import SwiftUI
import WebKit

final class LocalImageSchemeHandler: NSObject, WKURLSchemeHandler {
    private let allowedExts: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "svg", "bmp", "ico", "tif", "tiff",
    ]

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let rawPath = comps.queryItems?.first(where: { $0.name == "path" })?.value
        else {
            urlSchemeTask.didFailWithError(NSError(domain: "Antigrav", code: 400))
            return
        }

        let cleaned: String
        if rawPath.hasPrefix("file://"), let fileURL = URL(string: rawPath) {
            cleaned = fileURL.path
        } else {
            cleaned = rawPath.removingPercentEncoding ?? rawPath
        }

        let fileURL = URL(fileURLWithPath: cleaned)
        guard allowedExts.contains(fileURL.pathExtension.lowercased()),
              let data = try? Data(contentsOf: fileURL)
        else {
            urlSchemeTask.didFailWithError(NSError(domain: "Antigrav", code: 404))
            return
        }

        let mimeMap = [
            "png": "image/png",
            "jpg": "image/jpeg",
            "jpeg": "image/jpeg",
            "gif": "image/gif",
            "webp": "image/webp",
            "svg": "image/svg+xml",
            "bmp": "image/bmp",
        ]
        let mime = mimeMap[fileURL.pathExtension.lowercased()] ?? "application/octet-stream"
        let response = URLResponse(
            url: url,
            mimeType: mime,
            expectedContentLength: data.count,
            textEncodingName: nil
        )
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
}

struct ChatWebView: NSViewRepresentable {
    let messages: [ChatMessage]
    let renderTick: Int
    let isGenerating: Bool
    let theme: ReadingTheme
    let fontSize: Int
    let showThinking: Bool
    var onRegenerate: (() -> Void)? = nil
    var onPreviewImage: ((NSImage) -> Void)? = nil
    var onOpenFile: ((URL) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(LocalImageSchemeHandler(), forURLScheme: "antigravlocal")
        config.userContentController.add(context.coordinator, name: "antigrav")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.allowsBackForwardNavigationGestures = false

        context.coordinator.webView = webView
        context.coordinator.onRegenerate = onRegenerate
        context.coordinator.onPreviewImage = onPreviewImage
        context.coordinator.onOpenFile = onOpenFile
        context.coordinator.onOpenFile = onOpenFile

        let htmlURL = Bundle.main.url(forResource: "chat", withExtension: "html")
            ?? Bundle.module.url(forResource: "chat", withExtension: "html")
        if let htmlURL {
            webView.loadFileURL(htmlURL, allowingReadAccessTo: htmlURL.deletingLastPathComponent())
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.onRegenerate = onRegenerate
        context.coordinator.onPreviewImage = onPreviewImage
        context.coordinator.onOpenFile = onOpenFile
        context.coordinator.syncIfNeeded(
            messages: messages,
            renderTick: renderTick,
            isGenerating: isGenerating,
            theme: theme.rawValue,
            fontSize: fontSize,
            showThinking: showThinking
        )
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        var onRegenerate: (() -> Void)?
        var onPreviewImage: ((NSImage) -> Void)?
        var onOpenFile: ((URL) -> Void)?

        private var isLoaded = false
        private var pendingWork: DispatchWorkItem?

        private struct SyncFingerprint: Equatable {
            let renderTick: Int
            let isGenerating: Bool
            let theme: String
            let fontSize: Int
            let showThinking: Bool
        }

        private var lastFingerprint: SyncFingerprint?
        private var lastSyncedTheme: String?
        private var lastSyncedFontSize: Int?
        private var lastSyncedShowThinking: Bool?
        private var lastSyncedMessageIds: [String] = []
        private var latestSnapshot: (messages: [ChatMessage], isGenerating: Bool, theme: String, fontSize: Int, showThinking: Bool)?

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            lastSyncedMessageIds = []
            if let s = latestSnapshot {
                pushFullState(
                    messages: s.messages,
                    isGenerating: s.isGenerating,
                    theme: s.theme,
                    fontSize: s.fontSize,
                    showThinking: s.showThinking
                )
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any],
                  let action = body["action"] as? String
            else { return }

            switch action {
            case "copy":
                if let text = body["text"] as? String {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(text, forType: .string)
                }
            case "open":
                if let raw = body["url"] as? String {
                    if raw.hasPrefix("/") {
                        let url = URL(fileURLWithPath: raw)
                        if (body["reveal"] as? Bool) == true {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        } else if let onOpenFile, FileManager.default.fileExists(atPath: url.path) {
                            onOpenFile(url)
                        } else {
                            NSWorkspace.shared.open(url)
                        }
                    } else if let url = URL(string: raw) {
                        if url.isFileURL, let onOpenFile, FileManager.default.fileExists(atPath: url.path) {
                            onOpenFile(url)
                        } else {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            case "regenerate":
                onRegenerate?()
            case "previewImage":
                if let src = body["src"] as? String {
                    handlePreviewImage(src)
                }
            default:
                break
            }
        }

        private func handlePreviewImage(_ src: String) {
            if src.hasPrefix("data:"),
               let comma = src.firstIndex(of: ",") {
                let b64 = String(src[src.index(after: comma)...])
                if let data = Data(base64Encoded: b64), let img = NSImage(data: data) {
                    onPreviewImage?(img)
                }
                return
            }
            if src.hasPrefix("antigravlocal://"),
               let comps = URLComponents(string: src),
               let rawPath = comps.queryItems?.first(where: { $0.name == "path" })?.value {
                let path = rawPath.hasPrefix("file://")
                    ? (URL(string: rawPath)?.path ?? rawPath)
                    : (rawPath.removingPercentEncoding ?? rawPath)
                if let img = NSImage(contentsOfFile: path) {
                    onPreviewImage?(img)
                }
            }
        }

        func syncIfNeeded(
            messages: [ChatMessage],
            renderTick: Int,
            isGenerating: Bool,
            theme: String,
            fontSize: Int,
            showThinking: Bool
        ) {
            let fp = SyncFingerprint(
                renderTick: renderTick,
                isGenerating: isGenerating,
                theme: theme,
                fontSize: fontSize,
                showThinking: showThinking
            )
            // Zero-cost fast path: skip completely if typing/hovering/timer tick didn't touch chat state
            guard fp != lastFingerprint else { return }
            lastFingerprint = fp
            latestSnapshot = (messages, isGenerating, theme, fontSize, showThinking)
            guard isLoaded else { return }

            pendingWork?.cancel()

            // Fast delta path when streaming into the last message
            let currentIds = messages.map(\.id)
            let canDeltaPatch = isGenerating
                && !messages.isEmpty
                && currentIds == lastSyncedMessageIds
                && theme == lastSyncedTheme
                && fontSize == lastSyncedFontSize
                && showThinking == lastSyncedShowThinking

            let delay: TimeInterval = canDeltaPatch ? 0.032 : 0.0
            let work = DispatchWorkItem { [weak self] in
                guard let self, let snap = self.latestSnapshot else { return }
                let snapIds = snap.messages.map(\.id)
                if snap.isGenerating
                    && !snap.messages.isEmpty
                    && snapIds == self.lastSyncedMessageIds
                    && snap.theme == self.lastSyncedTheme
                    && snap.fontSize == self.lastSyncedFontSize
                    && snap.showThinking == self.lastSyncedShowThinking,
                   let lastMsg = snap.messages.last {
                    self.pushDeltaLastMessage(lastMsg, isGenerating: snap.isGenerating, showThinking: snap.showThinking)
                } else {
                    self.pushFullState(
                        messages: snap.messages,
                        isGenerating: snap.isGenerating,
                        theme: snap.theme,
                        fontSize: snap.fontSize,
                        showThinking: snap.showThinking
                    )
                }
            }
            pendingWork = work
            if delay > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            } else {
                work.perform()
            }
        }

        private func pushDeltaLastMessage(_ message: ChatMessage, isGenerating: Bool, showThinking: Bool) {
            guard let webView else { return }
            struct DeltaPayload: Encodable {
                let message: ChatMessage
                let isGenerating: Bool
                let showThinking: Bool
            }
            guard let data = try? JSONEncoder().encode(DeltaPayload(message: message, isGenerating: isGenerating, showThinking: showThinking)),
                  let json = String(data: data, encoding: .utf8)
            else { return }
            webView.evaluateJavaScript("window.patchLastMessage(\(json));", completionHandler: nil)
        }

        private func pushFullState(messages: [ChatMessage], isGenerating: Bool, theme: String, fontSize: Int, showThinking: Bool) {
            guard let webView else { return }
            struct Payload: Encodable {
                let messages: [ChatMessage]
                let isGenerating: Bool
                let theme: String
                let fontSize: Int
                let showThinking: Bool
            }
            let payload = Payload(
                messages: messages,
                isGenerating: isGenerating,
                theme: theme,
                fontSize: fontSize,
                showThinking: showThinking
            )
            guard let data = try? JSONEncoder().encode(payload),
                  let json = String(data: data, encoding: .utf8)
            else { return }

            lastSyncedMessageIds = messages.map(\.id)
            lastSyncedTheme = theme
            lastSyncedFontSize = fontSize
            lastSyncedShowThinking = showThinking
            webView.evaluateJavaScript("window.renderState(\(json));", completionHandler: nil)
        }
    }
}
