import AppKit
import PDFKit
import Quartz
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class DocumentStore: ObservableObject {
    @Published var url: URL?
    @Published var text = ""
    @Published var error: String?
    @Published var mode = 1 // 0: 源码, 1: 预览, 2: 分栏
    private var original: Data?

    var editable: Bool { original != nil }
    var dirty: Bool { original.map { Data(text.utf8) != $0 } ?? false }

    private static let textExtensions: Set<String> = [
        "md", "markdown", "txt", "json", "yaml", "yml", "toml", "xml", "plist",
        "swift", "py", "js", "ts", "tsx", "jsx", "rs", "go", "c", "h", "cpp", "hpp",
        "java", "kt", "sh", "zsh", "bash", "css", "html", "sql", "rb", "php", "env",
        "gitignore", "csv", "log",
    ]

    func open(_ next: URL) {
        if next == url { return }
        if dirty {
            let alert = NSAlert()
            alert.messageText = "保存当前文档的修改？"
            alert.informativeText = url?.lastPathComponent ?? ""
            for title in ["保存", "取消", "放弃修改"] { alert.addButton(withTitle: title) }
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                save()
                if dirty { return }
            case .alertSecondButtonReturn:
                return
            default:
                break
            }
        }
        original = nil
        text = ""
        error = nil
        url = next
        let ext = next.pathExtension.lowercased()
        mode = ["md", "markdown"].contains(ext) ? 1 : 0

        do {
            let values = try next.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true else { return }
            guard (values.fileSize ?? Int.max) <= 4_000_000 else {
                // Large files fall back to QuickLook / read-only preview
                return
            }
            let isKnownText = UTType(filenameExtension: ext)?.conforms(to: .text) == true
                || Self.textExtensions.contains(ext)
                || ext.isEmpty
            guard isKnownText else { return }

            let data = try Data(contentsOf: next)
            if let decoded = String(data: data, encoding: .utf8), !decoded.contains("\0") {
                original = data
                text = decoded
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func save() {
        guard let url, let original, dirty else { return }
        do {
            guard try Data(contentsOf: url) == original else {
                error = "磁盘上的文件已被外部修改，请复制当前改动后重新打开。"
                return
            }
            let data = Data(text.utf8)
            try data.write(to: url, options: .atomic)
            self.original = data
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func pickAndOpenFile(initialDirectory: URL? = nil) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "打开文件"
        panel.directoryURL = url?.deletingLastPathComponent() ?? initialDirectory
        if panel.runModal() == .OK, let selected = panel.url {
            open(selected)
        }
    }
}

// MARK: - Left Sidebar Workspace File Tree

struct WorkspaceFileTreeView: View {
    let rootURL: URL
    let searchQuery: String
    let indexedFiles: [WorkspaceFileCandidate]
    let selectedURL: URL?
    let onOpen: (URL) -> Void

    var body: some View {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            let matches = indexedFiles.filter {
                $0.name.lowercased().contains(q) || $0.relativePath.lowercased().contains(q)
            }
            if matches.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 22))
                        .foregroundStyle(.tertiary)
                    Text("未找到匹配文件")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(matches.prefix(80)) { file in
                            let fileURL = URL(fileURLWithPath: file.path)
                            let isSelected = fileURL == selectedURL
                            Button {
                                onOpen(fileURL)
                            } label: {
                                HStack(spacing: 7) {
                                    Image(systemName: fileIconName(for: fileURL))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                                        .frame(width: 14)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(file.name)
                                            .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                                            .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.86))
                                            .lineLimit(1)
                                        Text(file.relativePath)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, 4)
                                .padding(.horizontal, 8)
                                .contentShape(Rectangle())
                                .background(
                                    isSelected ? Color.primary.opacity(0.08) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                }
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.accentColor)
                        Text(rootURL.lastPathComponent.isEmpty ? rootURL.path : rootURL.lastPathComponent)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .help(rootURL.path)

                    FolderContents(directory: rootURL, selectedURL: selectedURL, open: onOpen)
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
        }
    }
}

private func fileIconName(for url: URL) -> String {
    switch url.pathExtension.lowercased() {
    case "md", "markdown": return "doc.richtext"
    case "pdf": return "doc.text.fill"
    case "ppt", "pptx", "key": return "play.rectangle"
    case "doc", "docx", "pages": return "doc.text"
    case "xls", "xlsx", "numbers", "csv": return "tablecells"
    case "png", "jpg", "jpeg", "gif", "webp", "svg": return "photo"
    case "swift", "py", "js", "ts", "tsx", "jsx", "rs", "go", "json": return "chevron.left.forwardslash.chevron.right"
    default: return "doc"
    }
}

private struct FolderContents: View {
    let directory: URL
    let selectedURL: URL?
    let open: (URL) -> Void

    private static let ignoredNames: Set<String> = [
        ".git", "node_modules", ".build", "build", "dist", ".next",
        "__pycache__", ".venv", "venv", "DerivedData", ".DS_Store", ".project-memory",
    ]

    var body: some View {
        let files = ((try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        )) ?? [])
        .filter { !Self.ignoredNames.contains($0.lastPathComponent) }
        .sorted { a, b in
            let aDir = (try? a.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            let bDir = (try? b.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if aDir != bDir { return aDir }
            return a.lastPathComponent.localizedStandardCompare(b.lastPathComponent) == .orderedAscending
        }

        ForEach(files, id: \.self) { file in
            let info = try? file.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey])
            let isFolder = info?.isDirectory == true && info?.isPackage != true && info?.isSymbolicLink != true
            if isFolder {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 2) {
                        FolderContents(directory: file, selectedURL: selectedURL, open: open)
                    }
                    .padding(.leading, 12)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .frame(width: 14)
                        Text(file.lastPathComponent)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.primary.opacity(0.85))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 3)
                    .padding(.horizontal, 6)
                }
            } else {
                let isSelected = file == selectedURL
                Button {
                    open(file)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: fileIconName(for: file))
                            .font(.system(size: 11.5))
                            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                            .frame(width: 14)
                        Text(file.lastPathComponent)
                            .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                            .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.85))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 8)
                    .contentShape(Rectangle())
                    .background(
                        isSelected ? Color.primary.opacity(0.08) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Right Sidebar Document Preview & Light Editor

struct WorkspacePanel: View {
    @ObservedObject var vm: AppViewModel
    @ObservedObject var store: DocumentStore

    var body: some View {
        VStack(spacing: 0) {
            // Titlebar-aligned header
            HStack(spacing: 8) {
                if let url = store.url {
                    Image(systemName: fileIconName(for: url))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    Text(url.lastPathComponent)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(url.path)
                    if store.dirty {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 6, height: 6)
                            .help("有未保存的修改")
                    }
                } else {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    Text("文档预览")
                        .font(.system(size: 13, weight: .semibold))
                }

                Spacer()

                if store.url != nil, store.editable {
                    Button {
                        store.save()
                    } label: {
                        Text("保存")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(store.dirty ? Color.accentColor : Color.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                    .disabled(!store.dirty)
                    .liquidGlassInteractiveCapsule()
                    .help("保存修改 (⌘S)")
                }

                HStack(spacing: 2) {
                    SidebarToolbarIconButton(
                        systemName: "doc.badge.plus",
                        helpText: "打开文件…"
                    ) {
                        store.pickAndOpenFile(initialDirectory: URL(fileURLWithPath: vm.workspacePath))
                    }
                    if let url = store.url {
                        SidebarToolbarIconButton(
                            systemName: "folder",
                            helpText: "在访达中显示"
                        ) {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                        SidebarToolbarIconButton(
                            systemName: "arrow.up.right.square",
                            helpText: "用默认应用打开"
                        ) {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    SidebarToolbarIconButton(
                        systemName: "xmark",
                        helpText: "关闭文档预览"
                    ) {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            vm.documentPanelVisible = false
                        }
                    }
                }
                .padding(.horizontal, 3)
                .padding(.vertical, 1)
                .liquidGlassInteractiveCapsule()
            }
            .frame(height: 38)
            .padding(.horizontal, 14)

            Divider().opacity(0.45)

            if let url = store.url {
                if store.editable {
                    if ["md", "markdown"].contains(url.pathExtension.lowercased()) {
                        Picker("显示模式", selection: $store.mode) {
                            Text("源码").tag(0)
                            Text("预览").tag(1)
                            Text("分栏").tag(2)
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                    }

                    HSplitView {
                        if store.mode != 1 {
                            TextEditor(text: $store.text)
                                .font(.system(size: 12.5, design: .monospaced))
                                .scrollContentBackground(.hidden)
                                .padding(6)
                        }
                        if store.mode != 0 {
                            MarkdownPreviewPane(source: store.text)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if url.pathExtension.lowercased() == "pdf" {
                    PDFPane(url: url)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    QuickPane(url: url)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "doc.richtext")
                        .font(.system(size: 28))
                        .foregroundStyle(.tertiary)
                    Text("未选择文档")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("在左侧切换至「文件」列表，或点击对话中的文件路径即可在此预览或编辑。")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                    Button {
                        store.pickAndOpenFile(initialDirectory: URL(fileURLWithPath: vm.workspacePath))
                    } label: {
                        Label("打开文件…", systemImage: "doc.badge.plus")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                    .liquidGlassInteractiveCapsule()
                    .padding(.top, 4)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if let error = store.error {
                Text(error)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            }
        }
    }
}

private struct MarkdownPreviewPane: View {
    let source: String

    private enum Block: Identifiable {
        case heading(id: Int, level: Int, text: String)
        case code(id: Int, lang: String, content: String)
        case paragraph(id: Int, text: String)

        var id: Int {
            switch self {
            case .heading(let id, _, _), .code(let id, _, _), .paragraph(let id, _):
                return id
            }
        }
    }

    private var blocks: [Block] {
        var result: [Block] = []
        var nextId = 0
        var inCode = false
        var codeLang = ""
        var codeLines: [String] = []
        var paraLines: [String] = []

        func flushPara() {
            let joined = paraLines.joined(separator: "\n").trimmingCharacters(in: .newlines)
            if !joined.isEmpty {
                result.append(.paragraph(id: nextId, text: joined))
                nextId += 1
            }
            paraLines.removeAll()
        }

        for line in source.components(separatedBy: .newlines) {
            if line.hasPrefix("```") {
                if inCode {
                    result.append(.code(id: nextId, lang: codeLang, content: codeLines.joined(separator: "\n")))
                    nextId += 1
                    codeLines.removeAll()
                    codeLang = ""
                    inCode = false
                } else {
                    flushPara()
                    inCode = true
                    codeLang = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                }
                continue
            }
            if inCode {
                codeLines.append(line)
                continue
            }
            if line.hasPrefix("### ") {
                flushPara()
                result.append(.heading(id: nextId, level: 3, text: String(line.dropFirst(4))))
                nextId += 1
            } else if line.hasPrefix("## ") {
                flushPara()
                result.append(.heading(id: nextId, level: 2, text: String(line.dropFirst(3))))
                nextId += 1
            } else if line.hasPrefix("# ") {
                flushPara()
                result.append(.heading(id: nextId, level: 1, text: String(line.dropFirst(2))))
                nextId += 1
            } else if line.trimmingCharacters(in: .whitespaces).isEmpty {
                flushPara()
            } else {
                paraLines.append(line)
            }
        }
        if inCode && !codeLines.isEmpty {
            result.append(.code(id: nextId, lang: codeLang, content: codeLines.joined(separator: "\n")))
        } else {
            flushPara()
        }
        return result
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(blocks) { block in
                    switch block {
                    case .heading(_, let level, let text):
                        Text(inlineMarkdown(text))
                            .font(.system(size: level == 1 ? 18 : (level == 2 ? 15.5 : 14), weight: .semibold))
                            .textSelection(.enabled)
                            .padding(.top, 4)
                    case .code(_, let lang, let content):
                        VStack(alignment: .leading, spacing: 4) {
                            if !lang.isEmpty {
                                Text(lang)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            Text(content)
                                .font(.system(size: 12, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(9)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                    case .paragraph(_, let text):
                        Text(inlineMarkdown(text))
                            .font(.system(size: 13))
                            .lineSpacing(3.5)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(14)
        }
    }

    private func inlineMarkdown(_ raw: String) -> AttributedString {
        (try? AttributedString(
            markdown: raw,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(raw)
    }
}

private struct PDFPane: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = PDFDocument(url: url)
        view.autoScales = true
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        if view.document?.documentURL != url {
            view.document = PDFDocument(url: url)
        }
    }
}

private struct QuickPane: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .normal) ?? QLPreviewView()
        view.autostarts = true
        view.previewItem = url as NSURL
        return view
    }

    func updateNSView(_ view: QLPreviewView, context: Context) {
        if (view.previewItem as? URL) != url {
            view.previewItem = url as NSURL
        }
    }
}
