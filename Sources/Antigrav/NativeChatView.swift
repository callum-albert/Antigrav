import AppKit
import SwiftUI

final class ViewStateBox<Value>: ObservableObject {
    @Published var value: Value
    init(_ value: Value) { self.value = value }
}

// MARK: - Theme Palette

private struct ChatThemePalette {
    let isDark: Bool
    let isWarm: Bool
    let textPrimary: Color
    let textNSColor: NSColor
    let textSecondary: Color
    let userBubbleBg: Color
    let userBubbleBorder: Color
    let codeBg: Color
    let codeHeaderBg: Color
    let quoteBg: Color
    let border: Color
    let accent: Color

    static func resolve(_ theme: ReadingTheme, systemScheme: ColorScheme) -> ChatThemePalette {
        let dark: Bool
        let warm: Bool
        switch theme {
        case .system:
            dark = (systemScheme == .dark)
            warm = false
        case .light:
            dark = false
            warm = false
        case .dark:
            dark = true
            warm = false
        case .warm:
            dark = false
            warm = true
        }

        if warm {
            return ChatThemePalette(
                isDark: false,
                isWarm: true,
                textPrimary: Color(red: 0.173, green: 0.149, blue: 0.118),
                textNSColor: NSColor(calibratedRed: 0.173, green: 0.149, blue: 0.118, alpha: 1),
                textSecondary: Color(red: 0.435, green: 0.396, blue: 0.329),
                userBubbleBg: Color(red: 0.918, green: 0.875, blue: 0.761),
                userBubbleBorder: Color(red: 0.851, green: 0.784, blue: 0.624),
                codeBg: Color(red: 0.945, green: 0.914, blue: 0.827),
                codeHeaderBg: Color(red: 0.910, green: 0.871, blue: 0.773),
                quoteBg: Color(red: 0.935, green: 0.902, blue: 0.812),
                border: Color(red: 0.886, green: 0.843, blue: 0.722),
                accent: Color(red: 0.604, green: 0.357, blue: 0.145)
            )
        } else if dark {
            return ChatThemePalette(
                isDark: true,
                isWarm: false,
                textPrimary: Color(red: 0.949, green: 0.949, blue: 0.969),
                textNSColor: NSColor(calibratedWhite: 0.94, alpha: 1),
                textSecondary: Color(red: 0.596, green: 0.596, blue: 0.616),
                userBubbleBg: Color.white.opacity(0.08),
                userBubbleBorder: Color.white.opacity(0.12),
                codeBg: Color(red: 0.110, green: 0.122, blue: 0.149),
                codeHeaderBg: Color(red: 0.137, green: 0.153, blue: 0.192),
                quoteBg: Color.white.opacity(0.04),
                border: Color.white.opacity(0.10),
                accent: Color(red: 0.039, green: 0.518, blue: 1.0)
            )
        } else {
            return ChatThemePalette(
                isDark: false,
                isWarm: false,
                textPrimary: Color(red: 0.114, green: 0.114, blue: 0.122),
                textNSColor: NSColor(calibratedWhite: 0.12, alpha: 1),
                textSecondary: Color(red: 0.431, green: 0.431, blue: 0.451),
                userBubbleBg: Color.black.opacity(0.045),
                userBubbleBorder: Color.black.opacity(0.08),
                codeBg: Color(red: 0.957, green: 0.961, blue: 0.969),
                codeHeaderBg: Color(red: 0.925, green: 0.933, blue: 0.949),
                quoteBg: Color(red: 0.969, green: 0.973, blue: 0.980),
                border: Color.black.opacity(0.08),
                accent: Color.accentColor
            )
        }
    }
}

// MARK: - Main NativeChatView

struct NativeChatView: View {
    let messages: [ChatMessage]
    let renderTick: Int
    let isGenerating: Bool
    let theme: ReadingTheme
    let fontSize: Int
    let showThinking: Bool
    var onRegenerate: (() -> Void)? = nil
    var onPreviewImage: ((NSImage) -> Void)? = nil
    var onOpenFile: ((URL) -> Void)? = nil

    @Environment(\.colorScheme) private var systemScheme
    @StateObject private var isNearBottomBox = ViewStateBox(true)
    @StateObject private var lastAutoScrollTimeBox = ViewStateBox(Date.distantPast)

    private var palette: ChatThemePalette {
        ChatThemePalette.resolve(theme, systemScheme: systemScheme)
    }

    private var lastAssistantId: String? {
        messages.last(where: { $0.role == "assistant" })?.id
    }

    private var userTurns: [ChatMessage] {
        messages.filter { $0.role == "user" }
    }

    var body: some View {
        let pal = palette
        let baseFont = CGFloat(fontSize)

        ScrollViewReader { proxy in
            ZStack(alignment: .trailing) {
                if messages.isEmpty {
                    VStack(spacing: 10) {
                        Spacer()
                        Image(systemName: "sparkles")
                            .font(.system(size: 32, weight: .medium))
                            .foregroundStyle(pal.accent.opacity(0.85))
                            .padding(.bottom, 2)
                        Text("Antigrav")
                            .font(.system(size: 28, weight: .semibold, design: .rounded))
                            .tracking(-0.7)
                            .foregroundStyle(pal.textPrimary)
                        Text("原生 macOS · 高性能渲染 Markdown、LaTeX 公式、Mermaid 图表与代码 Diff")
                            .font(.system(size: 13.5))
                            .foregroundStyle(pal.textSecondary)
                        Spacer()
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.bottom, 80)
                } else {
                    ScrollView {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        ForEach(messages) { msg in
                            let isLastMsg = (msg.id == messages.last?.id)
                            let isLiveTurn = isGenerating && isLastMsg && msg.role == "assistant"
                            let isLastAsst = (msg.id == lastAssistantId)

                            NativeMessageRow(
                                message: msg,
                                isLiveTurn: isLiveTurn,
                                isLastAssistant: isLastAsst,
                                showThinking: showThinking,
                                fontSize: baseFont,
                                palette: pal,
                                onRegenerate: onRegenerate,
                                onPreviewImage: onPreviewImage,
                                onOpenFile: onOpenFile
                            )
                            .id(msg.id)
                        }

                        Color.clear
                            .frame(height: 1)
                            .id("CHAT_BOTTOM_ANCHOR")
                            .onAppear { isNearBottomBox.value = true }
                            .onDisappear { isNearBottomBox.value = false }
                    }
                    .frame(maxWidth: 1160, alignment: .leading)
                    .padding(.leading, 28)
                    .padding(.trailing, userTurns.count >= 2 ? 36 : 28)
                    .padding(.top, 16)
                    .padding(.bottom, 128)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: renderTick) { _, _ in
                    guard isGenerating, isNearBottomBox.value else { return }
                    let now = Date()
                    if now.timeIntervalSince(lastAutoScrollTimeBox.value) >= 0.08 {
                        lastAutoScrollTimeBox.value = now
                        proxy.scrollTo("CHAT_BOTTOM_ANCHOR", anchor: .bottom)
                    }
                }
                .onChange(of: messages.count) { _, _ in
                    if isNearBottomBox.value || isGenerating {
                        DispatchQueue.main.async {
                            withAnimation(.easeOut(duration: 0.18)) {
                                proxy.scrollTo("CHAT_BOTTOM_ANCHOR", anchor: .bottom)
                            }
                        }
                    }
                }

                // Right-side Turn Rail
                if userTurns.count >= 2 {
                    TurnRailView(turns: userTurns, palette: pal) { targetId in
                        withAnimation(.easeInOut(duration: 0.22)) {
                            proxy.scrollTo(targetId, anchor: .top)
                        }
                    }
                    .padding(.trailing, 8)
                }

                // Floating Scroll-to-Bottom Pill
                if !isNearBottomBox.value && !messages.isEmpty {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            Button {
                                isNearBottomBox.value = true
                                withAnimation(.easeOut(duration: 0.22)) {
                                    proxy.scrollTo("CHAT_BOTTOM_ANCHOR", anchor: .bottom)
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "arrow.down")
                                        .font(.system(size: 11, weight: .semibold))
                                    Text("回到底部")
                                        .font(.system(size: 11.5, weight: .medium))
                                }
                                .foregroundStyle(pal.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .liquidGlassInteractiveCapsule()
                            }
                            .buttonStyle(.plain)
                            Spacer()
                        }
                        .padding(.bottom, 108)
                    }
                }
                } // else (!messages.isEmpty)
            }
        }
    }
}

// MARK: - Turn Rail

private struct TurnRailView: View {
    let turns: [ChatMessage]
    let palette: ChatThemePalette
    let onSelect: (String) -> Void

    @StateObject private var hoveredIdBox = ViewStateBox<String?>(nil)

    var body: some View {
        VStack(spacing: 6) {
            ForEach(Array(turns.enumerated()), id: \.element.id) { idx, turn in
                let isHovered = hoveredIdBox.value == turn.id
                Button {
                    onSelect(turn.id)
                } label: {
                    Capsule()
                        .fill(isHovered ? palette.accent : palette.textSecondary.opacity(0.38))
                        .frame(width: isHovered ? 12 : 6, height: 6)
                        .animation(.easeOut(duration: 0.12), value: isHovered)
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hoveredIdBox.value = hovering ? turn.id : (hoveredIdBox.value == turn.id ? nil : hoveredIdBox.value)
                }
                .help("第 \(idx + 1) 轮：\(turn.markdown.prefix(40))")
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 5)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(palette.border, lineWidth: 0.7))
    }
}

// MARK: - Message Row

private struct NativeMessageRow: View {
    let message: ChatMessage
    let isLiveTurn: Bool
    let isLastAssistant: Bool
    let showThinking: Bool
    let fontSize: CGFloat
    let palette: ChatThemePalette
    var onRegenerate: (() -> Void)?
    var onPreviewImage: ((NSImage) -> Void)?
    var onOpenFile: ((URL) -> Void)?

    @StateObject private var copiedMessageBox = ViewStateBox(false)

    var body: some View {
        if message.role == "user" {
            userMessageView
        } else {
            assistantMessageView
        }
    }

    private var userMessageView: some View {
        HStack {
            Spacer(minLength: 60)
            VStack(alignment: .trailing, spacing: 8) {
                if !message.images.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(message.images, id: \.self) { src in
                            NativeMessageImageView(source: src, maxHeight: 160, onPreview: onPreviewImage)
                        }
                    }
                }
                if !message.markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(message.markdown)
                        .font(.system(size: fontSize))
                        .foregroundStyle(palette.textPrimary)
                        .textSelection(.enabled)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(palette.userBubbleBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(palette.userBubbleBorder, lineWidth: 1)
                        )
                }
            }
        }
    }

    private var assistantMessageView: some View {
        let parsed = MarkdownBlockCache.shared.parse(
            messageId: message.id,
            rawMarkdown: message.markdown,
            isStreaming: isLiveTurn
        )

        return VStack(alignment: .leading, spacing: 10) {
            if showThinking && !message.thinking.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ThinkingBlockView(
                    thinking: message.thinking,
                    isLive: isLiveTurn && message.markdown.isEmpty,
                    fontSize: fontSize,
                    palette: palette
                )
            }

            if !message.tools.isEmpty {
                ToolActivitySectionView(
                    tools: message.tools,
                    fontSize: fontSize,
                    palette: palette,
                    onOpenFile: onOpenFile
                )
            }

            if !parsed.blocks.isEmpty {
                VStack(alignment: .leading, spacing: 13) {
                    ForEach(parsed.blocks) { block in
                        NativeBlockView(
                            block: block,
                            fontSize: fontSize,
                            palette: palette,
                            onPreviewImage: onPreviewImage,
                            onOpenFile: onOpenFile
                        )
                    }
                }
            } else if isLiveTurn && message.tools.isEmpty && message.thinking.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在思考…")
                        .font(.system(size: fontSize - 1))
                        .foregroundStyle(palette.textSecondary)
                }
                .padding(.vertical, 4)
            }

            if !isLiveTurn && (!message.markdown.isEmpty || !message.tools.isEmpty) {
                messageFooter(tokcostLine: parsed.lastTokcostLine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func messageFooter(tokcostLine: String?) -> some View {
        HStack(spacing: 8) {
            if let model = message.modelName, !model.isEmpty {
                Text(model)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(palette.codeBg, in: Capsule())
            }

            if let elapsed = message.elapsedSeconds, elapsed > 0 {
                Text(formatElapsed(elapsed))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(palette.textSecondary)
            }

            if let tokcost = tokcostLine, !tokcost.isEmpty {
                TokcostPillView(line: tokcost, palette: palette)
            }

            Spacer()

            Button {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(message.markdown, forType: .string)
                copiedMessageBox.value = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                    copiedMessageBox.value = false
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: copiedMessageBox.value ? "checkmark" : "doc.on.doc")
                    Text(copiedMessageBox.value ? "已复制" : "复制")
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.textSecondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
            }
            .buttonStyle(.plain)

            if isLastAssistant, let onRegenerate {
                Button(action: onRegenerate) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                        Text("重新生成")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 2)
    }

    private func formatElapsed(_ sec: Double) -> String {
        if sec < 60 { return String(format: "%.1fs", sec) }
        let m = Int(sec) / 60
        let s = Int(sec.rounded()) % 60
        return "\(m)m \(s)s"
    }
}

// MARK: - Tokcost Pill

private struct TokcostPillView: View {
    let line: String
    let palette: ChatThemePalette

    var body: some View {
        let segs = line.components(separatedBy: "·")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        if !segs.isEmpty {
            HStack(spacing: 5) {
                ForEach(Array(segs.enumerated()), id: \.offset) { idx, seg in
                    if idx > 0 {
                        Text("·")
                            .foregroundStyle(palette.textSecondary.opacity(0.6))
                    }
                    let color: Color = seg.contains("🔴")
                        ? .red
                        : (seg.contains("🟢") ? .green : (seg.contains("🟡") ? .orange : palette.textSecondary))
                    let clean = seg.replacingOccurrences(of: "🔴", with: "")
                        .replacingOccurrences(of: "🟢", with: "")
                        .replacingOccurrences(of: "🟡", with: "")
                        .trimmingCharacters(in: .whitespaces)
                    Text(clean)
                        .foregroundStyle(color)
                }
            }
            .font(.system(size: 10.5, weight: .medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 2.5)
            .background(palette.codeBg, in: Capsule())
        }
    }
}

// MARK: - Thinking & Tool Activity

private struct ThinkingBlockView: View {
    let thinking: String
    let isLive: Bool
    let fontSize: CGFloat
    let palette: ChatThemePalette

    @StateObject private var expandedBox = ViewStateBox(false)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) { expandedBox.value.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "brain")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.accent)
                    Text(isLive ? "正在深度思考…" : "思考过程")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                    Spacer()
                    Image(systemName: expandedBox.value ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expandedBox.value {
                Text(thinking)
                    .font(.system(size: max(12, fontSize - 2)))
                    .foregroundStyle(palette.textSecondary)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
            }
        }
        .background(palette.quoteBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        )
    }
}

private struct ToolActivitySectionView: View {
    let tools: [ToolActivity]
    let fontSize: CGFloat
    let palette: ChatThemePalette
    var onOpenFile: ((URL) -> Void)?

    @StateObject private var expandedBox = ViewStateBox(false)

    private var activeTool: ToolActivity? {
        tools.last(where: {
            let s = $0.status.lowercased()
            return s != "completed" && s != "success" && s != "done" && s != "failed" && s != "error"
        })
    }

    private var summaryColor: Color {
        if activeTool != nil { return .orange }
        if tools.contains(where: { let s = $0.status.lowercased(); return s == "failed" || s == "error" }) {
            return .red
        }
        return .green
    }

    private var summaryTitle: String {
        if let active = activeTool {
            let name = active.title.isEmpty ? active.kind : active.title
            return "正在执行：\(name)（\(tools.count) 步）"
        }
        return "执行步骤（\(tools.count) 步）"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) { expandedBox.value.toggle() }
            } label: {
                HStack(spacing: 7) {
                    Circle()
                        .fill(summaryColor)
                        .frame(width: 7, height: 7)
                    Text(summaryTitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: expandedBox.value ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expandedBox.value {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(tools) { tool in
                        ToolActivityCardView(
                            tool: tool,
                            fontSize: fontSize,
                            palette: palette,
                            onOpenFile: onOpenFile
                        )
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
        }
        .background(palette.quoteBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        )
    }
}

private struct ToolActivityCardView: View {
    let tool: ToolActivity
    let fontSize: CGFloat
    let palette: ChatThemePalette
    var onOpenFile: ((URL) -> Void)?

    @StateObject private var expandedBox = ViewStateBox(false)

    private var statusColor: Color {
        switch tool.status.lowercased() {
        case "completed", "success", "done": return .green
        case "failed", "error": return .red
        default: return .orange
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { expandedBox.value.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                    Text(tool.title.isEmpty ? tool.kind : tool.title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    if !tool.kind.isEmpty && tool.kind != tool.title {
                        Text(tool.kind)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(palette.textSecondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(palette.codeBg, in: RoundedRectangle(cornerRadius: 4))
                    }
                    Spacer()
                    Image(systemName: expandedBox.value ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !tool.locations.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(tool.locations.enumerated()), id: \.offset) { _, loc in
                            Button {
                                let url = URL(fileURLWithPath: loc.path)
                                if let onOpenFile, FileManager.default.fileExists(atPath: url.path) {
                                    onOpenFile(url)
                                } else {
                                    NSWorkspace.shared.open(url)
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "doc.text")
                                        .font(.system(size: 10))
                                    Text(URL(fileURLWithPath: loc.path).lastPathComponent + (loc.line.map { ":\($0)" } ?? ""))
                                        .font(.system(size: 11, design: .monospaced))
                                }
                                .foregroundStyle(palette.accent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(palette.codeBg, in: RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, expandedBox.value ? 2 : 8)
                }
            }

            if expandedBox.value {
                VStack(alignment: .leading, spacing: 8) {
                    if !tool.inputPreview.isEmpty {
                        Text(tool.inputPreview)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(palette.textSecondary)
                            .textSelection(.enabled)
                    }
                    if !tool.output.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            Text(tool.output)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                                .textSelection(.enabled)
                        }
                        .frame(maxHeight: 220)
                    }
                    ForEach(Array(tool.diffs.enumerated()), id: \.offset) { _, diff in
                        ToolDiffView(diff: diff, palette: palette)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
        }
        .background(palette.quoteBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        )
    }
}

private struct ToolDiffView: View {
    let diff: ToolDiff
    let palette: ChatThemePalette

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(diff.path)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(palette.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 1) {
                    if !diff.oldText.isEmpty {
                        ForEach(Array(diff.oldText.components(separatedBy: "\n").prefix(60).enumerated()), id: \.offset) { _, line in
                            Text("- \(line)")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(Color.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.red.opacity(0.10))
                        }
                    }
                    if !diff.newText.isEmpty {
                        ForEach(Array(diff.newText.components(separatedBy: "\n").prefix(60).enumerated()), id: \.offset) { _, line in
                            Text("+ \(line)")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(Color.green)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.green.opacity(0.10))
                        }
                    }
                }
            }
            .padding(6)
            .background(palette.codeBg, in: RoundedRectangle(cornerRadius: 6))
        }
    }
}

// MARK: - Block Views

private struct NativeBlockView: View {
    let block: NativeMarkdownBlock
    let fontSize: CGFloat
    let palette: ChatThemePalette
    var onPreviewImage: ((NSImage) -> Void)?
    var onOpenFile: ((URL) -> Void)?

    var body: some View {
        switch block {
        case .heading(_, let level, let runs):
            let scale: CGFloat = switch level {
            case 1: 1.44
            case 2: 1.25
            case 3: 1.12
            case 4: 1.04
            default: 1.0
            }
            InlineRunsView(
                runs: runs,
                fontSize: fontSize * scale,
                isHeading: true,
                palette: palette,
                onPreviewImage: onPreviewImage,
                onOpenFile: onOpenFile
            )
            .padding(.top, level == 1 ? 12 : (level == 2 ? 10 : 6))
            .padding(.bottom, level <= 2 ? 2 : 0)

        case .paragraph(_, let runs):
            InlineRunsView(
                runs: runs,
                fontSize: fontSize,
                isHeading: false,
                palette: palette,
                onPreviewImage: onPreviewImage,
                onOpenFile: onOpenFile
            )

        case .codeBlock(_, let language, let code):
            NativeCodeBlockView(
                language: language,
                code: code,
                fontSize: max(12, fontSize - 1.5),
                palette: palette
            )

        case .mathBlock(_, let latex):
            NativeMathBlockView(
                latex: latex,
                fontSize: fontSize,
                textColor: palette.textNSColor,
                borderColor: palette.border,
                bgColor: palette.codeBg
            )

        case .mermaid(_, let code):
            NativeMermaidBlockView(
                code: code,
                isDark: palette.isDark,
                borderColor: palette.border,
                bgColor: palette.codeBg
            )

        case .table(_, let alignments, let headers, let rows):
            NativeTableView(
                alignments: alignments,
                headers: headers,
                rows: rows,
                fontSize: fontSize,
                palette: palette,
                onPreviewImage: onPreviewImage,
                onOpenFile: onOpenFile
            )

        case .blockquote(_, let blocks):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(palette.accent.opacity(0.65))
                    .frame(width: 3)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(blocks) { child in
                        NativeBlockView(
                            block: child,
                            fontSize: fontSize,
                            palette: palette,
                            onPreviewImage: onPreviewImage,
                            onOpenFile: onOpenFile
                        )
                    }
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.quoteBg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

        case .list(_, let ordered, let startIndex, let items):
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    HStack(alignment: .top, spacing: 8) {
                        if let checked = item.checkbox {
                            Image(systemName: checked ? "checkmark.square.fill" : "square")
                                .font(.system(size: fontSize - 1))
                                .foregroundStyle(checked ? palette.accent : palette.textSecondary)
                                .padding(.top, 3)
                        } else if ordered {
                            Text("\(startIndex + idx).")
                                .font(.system(size: fontSize, weight: .medium))
                                .foregroundStyle(palette.textSecondary)
                                .frame(minWidth: 22, alignment: .trailing)
                        } else {
                            Text("•")
                                .font(.system(size: fontSize, weight: .bold))
                                .foregroundStyle(palette.textSecondary.opacity(0.85))
                                .frame(width: 14, alignment: .center)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(item.blocks) { child in
                                NativeBlockView(
                                    block: child,
                                    fontSize: fontSize,
                                    palette: palette,
                                    onPreviewImage: onPreviewImage,
                                    onOpenFile: onOpenFile
                                )
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(.leading, 4)

        case .image(_, let source, _):
            NativeMessageImageView(source: source, maxHeight: 340, onPreview: onPreviewImage)

        case .thematicBreak:
            Divider()
                .overlay(palette.border)
                .padding(.vertical, 4)
        }
    }
}

// MARK: - Inline Runs Renderer (Text + Inline Code + Links + Inline LaTeX)

private struct InlineRunsView: View {
    let runs: [InlineRun]
    let fontSize: CGFloat
    let isHeading: Bool
    let palette: ChatThemePalette
    var onPreviewImage: ((NSImage) -> Void)?
    var onOpenFile: ((URL) -> Void)?

    var body: some View {
        let hasImages = runs.contains {
            if case .image = $0 { return true }
            return false
        }

        if !hasImages {
            buildRichText()
                .lineSpacing(isHeading ? fontSize * 0.28 : fontSize * 0.52)
                .tracking(isHeading ? -0.025 * fontSize : 0)
                .textSelection(.enabled)
                .environment(\.openURL, OpenURLAction { url in
                    if url.isFileURL, let onOpenFile, FileManager.default.fileExists(atPath: url.path) {
                        onOpenFile(url)
                        return .handled
                    }
                    return .systemAction
                })
        } else {
            VStack(alignment: .leading, spacing: 8) {
                buildRichText()
                    .lineSpacing(isHeading ? fontSize * 0.28 : fontSize * 0.52)
                    .tracking(isHeading ? -0.025 * fontSize : 0)
                    .textSelection(.enabled)
                ForEach(Array(runs.enumerated()), id: \.offset) { _, run in
                    if case .image(let src, _) = run {
                        NativeMessageImageView(source: src, maxHeight: 280, onPreview: onPreviewImage)
                    }
                }
            }
        }
    }

    private func buildRichText() -> Text {
        var result = Text("")
        for run in runs {
            switch run {
            case .text(let str, let style):
                let displayStr = style.isCode ? "\u{200A}\(str)\u{200A}" : str
                var attr = AttributedString(displayStr)
                if style.isCode {
                    let monoSize = max(11.5, fontSize * 0.87)
                    attr.font = Font(NSFont(name: "SFMono-Regular", size: monoSize) ?? NSFont.monospacedSystemFont(ofSize: monoSize, weight: .regular))
                    attr.backgroundColor = palette.codeBg
                } else {
                    let weight: NSFont.Weight = (isHeading || style.isBold) ? .semibold : .regular
                    let fontName = (isHeading || style.isBold) ? "SFProText-Semibold" : "SFProText-Regular"
                    let baseNS = NSFont(name: fontName, size: fontSize) ?? NSFont.systemFont(ofSize: fontSize, weight: weight)
                    var font = Font(baseNS)
                    if style.isItalic { font = font.italic() }
                    attr.font = font
                }
                if style.isStrikethrough {
                    attr.strikethroughStyle = .single
                }
                if let url = style.linkURL {
                    attr.link = url
                    attr.foregroundColor = palette.accent
                    attr.underlineStyle = .single
                } else {
                    attr.foregroundColor = palette.textPrimary
                }
                result = result + Text(attr)

            case .math(let latex):
                if let rendered = NativeMathCache.shared.render(
                    latex: latex,
                    fontSize: fontSize * 0.96,
                    isDisplay: false,
                    color: palette.textNSColor
                ) {
                    result = result + Text(Image(nsImage: rendered.image)).baselineOffset(-rendered.descent)
                } else {
                    var attr = AttributedString("\u{200A}\(latex)\u{200A}")
                    attr.font = .system(size: max(11.5, fontSize * 0.88), design: .monospaced)
                    attr.foregroundColor = palette.textPrimary
                    attr.backgroundColor = palette.codeBg
                    result = result + Text(attr)
                }

            case .lineBreak:
                result = result + Text("\n")

            case .image:
                break
            }
        }
        return result
    }
}

// MARK: - Code Block View

private struct NativeCodeBlockView: View {
    let language: String
    let code: String
    let fontSize: CGFloat
    let palette: ChatThemePalette

    @StateObject private var copiedBox = ViewStateBox(false)

    var body: some View {
        let highlighted = NativeSyntaxHighlighter.shared.highlight(
            code: code,
            language: language,
            fontSize: fontSize,
            isDark: palette.isDark,
            isWarm: palette.isWarm
        )

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "code" : language)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                Button {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(code, forType: .string)
                    copiedBox.value = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        copiedBox.value = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copiedBox.value ? "checkmark" : "doc.on.doc")
                        Text(copiedBox.value ? "已复制" : "复制代码")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(palette.codeHeaderBg)

            Divider().overlay(palette.border)

            ScrollView(.horizontal, showsIndicators: false) {
                Text(highlighted)
                    .lineSpacing(4.5)
                    .tracking(0.1)
                    .textSelection(.enabled)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(palette.codeBg)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        )
    }
}

// MARK: - Native GFM Table View

private struct NativeTableView: View {
    let alignments: [TableColumnAlignment]
    let headers: [[InlineRun]]
    let rows: [[[InlineRun]]]
    let fontSize: CGFloat
    let palette: ChatThemePalette
    var onPreviewImage: ((NSImage) -> Void)?
    var onOpenFile: ((URL) -> Void)?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                if !headers.isEmpty {
                    GridRow {
                        ForEach(Array(headers.enumerated()), id: \.offset) { colIdx, cellRuns in
                            InlineRunsView(
                                runs: cellRuns,
                                fontSize: max(12, fontSize - 1),
                                isHeading: true,
                                palette: palette,
                                onPreviewImage: onPreviewImage,
                                onOpenFile: onOpenFile
                            )
                            .frame(minWidth: 80, alignment: swiftUIAlignment(colIdx))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(palette.codeHeaderBg)
                        }
                    }
                    Divider().overlay(palette.border)
                }

                ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { colIdx, cellRuns in
                            InlineRunsView(
                                runs: cellRuns,
                                fontSize: max(12, fontSize - 1),
                                isHeading: false,
                                palette: palette,
                                onPreviewImage: onPreviewImage,
                                onOpenFile: onOpenFile
                            )
                            .frame(minWidth: 80, alignment: swiftUIAlignment(colIdx))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(rowIdx % 2 == 1 ? palette.quoteBg : Color.clear)
                        }
                    }
                    if rowIdx < rows.count - 1 {
                        Divider().overlay(palette.border.opacity(0.6))
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(palette.border, lineWidth: 1)
            )
        }
    }

    private func swiftUIAlignment(_ col: Int) -> Alignment {
        guard col < alignments.count else { return .leading }
        switch alignments[col] {
        case .center: return .center
        case .right: return .trailing
        default: return .leading
        }
    }
}

// MARK: - Local / Data URL Image View

private struct NativeMessageImageView: View {
    let source: String
    let maxHeight: CGFloat
    var onPreview: ((NSImage) -> Void)?

    @StateObject private var nsImageBox = ViewStateBox<NSImage?>(nil)

    var body: some View {
        Group {
            if let img = nsImageBox.value {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxHeight: maxHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .onTapGesture {
                        onPreview?(img)
                    }
            } else {
                EmptyView()
            }
        }
        .task(id: source) {
            nsImageBox.value = Self.loadImage(from: source)
        }
    }

    private static func loadImage(from src: String) -> NSImage? {
        if src.hasPrefix("data:"), let comma = src.firstIndex(of: ",") {
            let b64 = String(src[src.index(after: comma)...])
            if let data = Data(base64Encoded: b64) {
                return NSImage(data: data)
            }
            return nil
        }
        if src.hasPrefix("file://"), let url = URL(string: src) {
            return NSImage(contentsOf: url)
        }
        if src.hasPrefix("/") {
            return NSImage(contentsOfFile: src)
        }
        if let url = URL(string: src), url.scheme == "http" || url.scheme == "https" {
            if let data = try? Data(contentsOf: url) {
                return NSImage(data: data)
            }
        }
        return nil
    }
}
