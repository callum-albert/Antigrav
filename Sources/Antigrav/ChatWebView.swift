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

        let htmlURL = Bundle.main.url(forResource: "chat", withExtension: "html")
            ?? Bundle.module.url(forResource: "chat", withExtension: "html")
        if let htmlURL {
            webView.loadFileURL(htmlURL, allowingReadAccessTo: htmlURL.deletingLastPathComponent())
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.scheduleSync(
            messages: messages,
            isGenerating: isGenerating,
            theme: theme.rawValue,
            fontSize: fontSize
        )
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        private var isLoaded = false
        private var pendingWork: DispatchWorkItem?
        private var lastPayload: (messages: [ChatMessage], isGenerating: Bool, theme: String, fontSize: Int)?

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            if let p = lastPayload {
                pushToWeb(messages: p.messages, isGenerating: p.isGenerating, theme: p.theme, fontSize: p.fontSize)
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

            if action == "copy", let text = body["text"] as? String {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(text, forType: .string)
            } else if action == "open", let raw = body["url"] as? String, let url = URL(string: raw) {
                NSWorkspace.shared.open(url)
            }
        }

        func scheduleSync(messages: [ChatMessage], isGenerating: Bool, theme: String, fontSize: Int) {
            lastPayload = (messages, isGenerating, theme, fontSize)
            guard isLoaded else { return }

            pendingWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pushToWeb(messages: messages, isGenerating: isGenerating, theme: theme, fontSize: fontSize)
            }
            pendingWork = work
            // Subtle 40ms debounce for silky 25fps streaming updates without DOM thrashing
            DispatchQueue.main.asyncAfter(deadline: .now() + (isGenerating ? 0.04 : 0.0), execute: work)
        }

        private func pushToWeb(messages: [ChatMessage], isGenerating: Bool, theme: String, fontSize: Int) {
            guard let webView else { return }
            struct Payload: Encodable {
                let messages: [ChatMessage]
                let isGenerating: Bool
                let theme: String
                let fontSize: Int
            }
            let payload = Payload(
                messages: messages,
                isGenerating: isGenerating,
                theme: theme,
                fontSize: fontSize
            )
            guard let data = try? JSONEncoder().encode(payload),
                  let json = String(data: data, encoding: .utf8)
            else { return }

            webView.evaluateJavaScript("window.renderState(\(json));", completionHandler: nil)
        }
    }
}
