import SwiftUI

private final class FollowState: ObservableObject {
    @Published var follow = true
}

struct NativeChatView: View {
    let messages: [ChatMessage]
    let root: URL
    let openFile: (URL) -> Void
    let isGenerating: Bool
    let theme: ReadingTheme
    let fontSize: Int
    let showThinking: Bool
    let onRegenerate: () -> Void
    let onPreviewImage: (NSImage) -> Void
    @StateObject private var state = FollowState()

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(messages) { message in
                        row(message).id(message.id)
                    }
                    Color.clear.frame(height: 150).id("chat-bottom")
                }.padding(.horizontal, 26).padding(.top, 12)
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { _, _ in
                if state.follow { proxy.scrollTo("chat-bottom", anchor: .bottom) }
            }
            .onScrollPhaseChange { _, phase, context in
                if phase == .interacting || phase == .decelerating || phase == .idle {
                    let g = context.geometry
                    state.follow = g.contentSize.height - g.visibleRect.maxY < 28
                }
            }
            .onAppear { proxy.scrollTo("chat-bottom", anchor: .bottom) }
            .overlay(alignment: .leading) {
                ScrollView {
                    VStack(spacing: 3) {
                        ForEach(messages.filter { $0.role == "user" }) { m in
                            Button {
                                state.follow = false
                                withAnimation { proxy.scrollTo(m.id, anchor: .top) }
                            } label: { Circle().fill(.secondary).frame(width: 5,height: 5).padding(3) }
                            .buttonStyle(.plain).help(String(m.markdown.prefix(120)))
                        }
                    }
                }.scrollIndicators(.hidden).fixedSize(horizontal: true, vertical: false).frame(maxHeight: 180)
            }
            .overlay(alignment: .bottomTrailing) {
                if !state.follow {
                    Button { state.follow = true; proxy.scrollTo("chat-bottom", anchor: .bottom) } label: {
                        Image(systemName: "arrow.down").padding(8).liquidGlassInteractiveCapsule()
                    }.buttonStyle(.plain).padding(.bottom, 150).padding(.trailing)
                }
            }
        }.font(.system(size: CGFloat(fontSize)))
        .environment(\.openURL, OpenURLAction { url in
            if url.isFileURL { openFile(url); return .handled }
            return ["https","http","mailto"].contains(url.scheme ?? "") ? .systemAction : .discarded
        })
    }
    private func file(_ path: String) -> URL {
        if let url = URL(string: path), url.isFileURL { return url }
        return URL(fileURLWithPath: path, relativeTo: root).standardizedFileURL
    }
    private func row(_ m: ChatMessage) -> some View {
        let user = m.role == "user"
        let lines = m.markdown.components(separatedBy: "\n")
        let costLine = #"(?:🟢|🔴|🟡)\s*上下文大小"#
        let costs = user ? [] : lines.filter { $0.range(of: costLine, options: .regularExpression) != nil }
        return VStack(alignment: .leading, spacing: 7) {
            if showThinking && !m.thinking.isEmpty {
                DisclosureGroup("思考过程") { Text(m.thinking).textSelection(.enabled) }
            }
            ForEach(m.tools) { tool in
                ToolCard(tool: tool, running: isGenerating && m.id == messages.last?.id && tool.id == m.tools.last?.id, open: { openFile(file($0)) })
            }
            NativeMarkdown(source: costs.isEmpty ? m.markdown : lines.filter { !costs.contains($0) }.joined(separator: "\n"), base: root, preview: onPreviewImage).equatable()
            ForEach(Array(m.images.enumerated()), id: \.offset) { _, path in
                ChatThumbnail(source: path, root: root, preview: onPreviewImage)
            }
            if let cost = costs.last { Text(cost).font(.caption).padding(4).liquidGlassCapsule() }
            if !user && !m.markdown.isEmpty {
                HStack {
                    if let name = m.modelName { Text(name) }
                    if let time = m.elapsedSeconds { Text(String(format: "%.1f s", time)) }
                    Button("复制 Markdown") { copyMarkdown(m.markdown) }
                    if m.id == messages.last?.id && !isGenerating { Button("重新生成", action: onRegenerate) }
                }.font(.caption).foregroundStyle(.secondary)
            }
        }.padding(user ? 10 : 0)
        .background(user ? Color.secondary.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 12))
        .frame(maxWidth: .infinity, alignment: user ? .trailing : .leading)
    }
}
struct ChatThumbnail: View {
    let source: String
    let root: URL
    let preview: (NSImage) -> Void
    private var picture: NSImage? {
        if source.hasPrefix("data:"), let comma = source.firstIndex(of: ","),
           let data = Data(base64Encoded: String(source[source.index(after: comma)...])) { return NSImage(data: data) }
        let url = URL(string: source)
        if let scheme = url?.scheme, scheme != "file" { return nil }
        return NSImage(contentsOf: url?.isFileURL == true ? url! : URL(fileURLWithPath: source, relativeTo: root))
    }
    var body: some View {
        if let image = picture {
            Button { preview(image) } label: {
                Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: 240,maxHeight: 150)
            }.buttonStyle(.plain)
        }
    }
}
private final class DisclosureState: ObservableObject { @Published var expanded = false }
private struct ToolCard: View {
    let tool: ToolActivity
    let running: Bool
    let open: (String) -> Void
    @StateObject private var state = DisclosureState()
    private var active: Bool { running && !["done","completed","failed","error"].contains(tool.status) }
    var body: some View {
        DisclosureGroup(isExpanded: $state.expanded) {
            VStack(alignment: .leading) {
                ForEach(Array(tool.locations.enumerated()), id: \.offset) { _, location in
                    Button(location.path + (location.line.map { ":\($0)" } ?? "")) { open(location.path) }
                }
                ForEach(Array(tool.diffs.enumerated()), id: \.offset) { _, diff in
                    Button(diff.path) { open(diff.path) }
                    if !diff.oldText.isEmpty { Text(diff.oldText).foregroundStyle(.red) }
                    if !diff.newText.isEmpty { Text(diff.newText).foregroundStyle(.green) }
                }
                if !tool.inputPreview.isEmpty { Text(tool.inputPreview) }
                if !tool.output.isEmpty { Text(tool.output) }
            }.textSelection(.enabled)
        } label: { Text(tool.title + " · " + tool.status).lineLimit(1) }
        .onChange(of: active, initial: true) { _, value in state.expanded = value }
    }
}
