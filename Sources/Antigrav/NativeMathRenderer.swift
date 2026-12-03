import AppKit
import SwiftMath
import SwiftUI
import WebKit

// MARK: - Native LaTeX Cache & Renderer (SwiftMath)

@MainActor
final class NativeMathCache {
    static let shared = NativeMathCache()

    private struct CacheKey: Hashable {
        let latex: String
        let fontSize: CGFloat
        let isDisplay: Bool
        let colorHex: UInt32
    }

    struct RenderedMath {
        let image: NSImage
        let descent: CGFloat
    }

    private var cache: [CacheKey: RenderedMath] = [:]
    private let maxEntries = 500

    func render(
        latex: String,
        fontSize: CGFloat,
        isDisplay: Bool,
        color: NSColor
    ) -> RenderedMath? {
        let srgb = color.usingColorSpace(.sRGB) ?? color
        let r = UInt32(max(0, min(255, Int(srgb.redComponent * 255))))
        let g = UInt32(max(0, min(255, Int(srgb.greenComponent * 255))))
        let b = UInt32(max(0, min(255, Int(srgb.blueComponent * 255))))
        let hex = (r << 16) | (g << 8) | b

        let key = CacheKey(latex: latex, fontSize: fontSize, isDisplay: isDisplay, colorHex: hex)
        if let cached = cache[key] {
            return cached
        }

        let mathImage = MTMathImage(
            latex: latex,
            fontSize: fontSize,
            textColor: color,
            labelMode: isDisplay ? .display : .text,
            textAlignment: isDisplay ? .center : .left
        )
        let (error, image) = mathImage.asImage()
        guard error == nil, let image else {
            return nil
        }

        // Estimate baseline descent from rendered image height vs font cap-height
        let descent = max(2.0, (image.size.height - fontSize * 0.72) * 0.45)

        let rendered = RenderedMath(image: image, descent: descent)
        if cache.count >= maxEntries {
            cache.removeAll(keepingCapacity: true)
        }
        cache[key] = rendered
        return rendered
    }

    func renderImage(
        latex: String,
        fontSize: CGFloat,
        isDisplay: Bool,
        color: NSColor
    ) -> NSImage? {
        render(latex: latex, fontSize: fontSize, isDisplay: isDisplay, color: color)?.image
    }
}

struct NativeMathBlockView: View {
    let latex: String
    let fontSize: CGFloat
    let textColor: NSColor
    let borderColor: Color
    let bgColor: Color

    @StateObject private var copiedBox = ViewStateBox(false)

    var body: some View {
        let rendered = NativeMathCache.shared.renderImage(
            latex: latex,
            fontSize: fontSize * 1.12,
            isDisplay: true,
            color: textColor
        )

        ZStack(alignment: .topTrailing) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    Spacer(minLength: 0)
                    if let img = rendered {
                        Image(nsImage: img)
                            .interpolation(.high)
                            .padding(.vertical, 12)
                            .padding(.horizontal, 18)
                    } else {
                        Text("$$\(latex)$$")
                            .font(.system(size: fontSize * 0.92, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(12)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minWidth: 120)
            }
            .frame(maxWidth: .infinity)
            .background(bgColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 1)
            )

            Button {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(latex, forType: .string)
                copiedBox.value = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                    copiedBox.value = false
                }
            } label: {
                Image(systemName: copiedBox.value ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(6)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(6)
            .help("复制 LaTeX 公式")
        }
    }
}

// MARK: - On-Demand Mermaid Diagram Renderer (Lazy Offscreen Cache)

@MainActor
final class MermaidImageCache {
    static let shared = MermaidImageCache()

    private struct Key: Hashable {
        let codeHash: Int
        let isDark: Bool
    }

    private var cache: [Key: NSImage] = [:]

    func cachedImage(for code: String, isDark: Bool) -> NSImage? {
        cache[Key(codeHash: code.hashValue, isDark: isDark)]
    }

    func store(_ image: NSImage, for code: String, isDark: Bool) {
        if cache.count > 64 { cache.removeAll(keepingCapacity: true) }
        cache[Key(codeHash: code.hashValue, isDark: isDark)] = image
    }
}

struct NativeMermaidBlockView: View {
    let code: String
    let isDark: Bool
    let borderColor: Color
    let bgColor: Color

    @StateObject private var renderedImageBox = ViewStateBox<NSImage?>(nil)
    @StateObject private var showSourceBox = ViewStateBox(false)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Mermaid")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(showSourceBox.value ? "图表" : "源码") {
                    showSourceBox.value.toggle()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)

            if showSourceBox.value {
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(code)
                        .font(.system(size: 12.5, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(10)
                }
            } else if let img = renderedImageBox.value ?? MermaidImageCache.shared.cachedImage(for: code, isDark: isDark) {
                ScrollView(.horizontal, showsIndicators: false) {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxHeight: 420)
                        .padding(10)
                }
            } else {
                OffscreenMermaidRenderer(code: code, isDark: isDark) { img in
                    MermaidImageCache.shared.store(img, for: code, isDark: isDark)
                    self.renderedImageBox.value = img
                }
                .frame(height: 1)
                .opacity(0.01)

                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在渲染图表…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(12)
            }
        }
        .background(bgColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(borderColor, lineWidth: 1)
        )
    }
}

private struct OffscreenMermaidRenderer: NSViewRepresentable {
    let code: String
    let isDark: Bool
    let onRendered: (NSImage) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onRendered: onRendered) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(context.coordinator, name: "mermaidDone")
        let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 600), configuration: config)
        wv.setValue(false, forKey: "drawsBackground")
        let escaped = (try? JSONEncoder().encode(code)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
        let theme = isDark ? "dark" : "default"
        let html = """
        <!doctype html><html><head><meta charset="utf-8"/>
        <script src="https://cdn.jsdelivr.net/npm/mermaid@11.4.0/dist/mermaid.min.js"></script>
        </head><body style="margin:0;background:transparent;">
        <div id="m" class="mermaid"></div>
        <script>
        (async function(){
          try {
            mermaid.initialize({ startOnLoad: false, theme: '\(theme)', securityLevel: 'loose' });
            const { svg } = await mermaid.render('g', \(escaped));
            document.getElementById('m').innerHTML = svg;
            const svgEl = document.querySelector('#m svg');
            const rect = svgEl ? svgEl.getBoundingClientRect() : { width: 600, height: 300 };
            window.webkit.messageHandlers.mermaidDone.postMessage({ w: Math.ceil(rect.width), h: Math.ceil(rect.height) });
          } catch (e) {}
        })();
        </script></body></html>
        """
        wv.loadHTMLString(html, baseURL: nil)
        context.coordinator.webView = wv
        return wv
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKScriptMessageHandler {
        weak var webView: WKWebView?
        let onRendered: (NSImage) -> Void

        init(onRendered: @escaping (NSImage) -> Void) {
            self.onRendered = onRendered
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let wv = webView,
                  let dict = message.body as? [String: Any],
                  let w = dict["w"] as? CGFloat,
                  let h = dict["h"] as? CGFloat,
                  w > 0, h > 0 else { return }
            let config = WKSnapshotConfiguration()
            config.rect = CGRect(x: 0, y: 0, width: min(w + 20, 1400), height: min(h + 20, 1000))
            wv.takeSnapshot(with: config) { [weak self] image, _ in
                if let image {
                    DispatchQueue.main.async {
                        self?.onRendered(image)
                    }
                }
            }
        }
    }
}
