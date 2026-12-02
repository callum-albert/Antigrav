import SwiftUI
import Quartz
import PDFKit
import UniformTypeIdentifiers

final class DocumentStore: ObservableObject {
    @Published var url: URL?
    @Published var text = ""
    @Published var error: String?
    @Published var mode = 0
    private var original: Data?
    var editable: Bool { original != nil }
    var dirty: Bool { original.map { Data(text.utf8) != $0 } ?? false }

    func open(_ next: URL) {
        if next == url { return }
        if dirty {
            let alert = NSAlert()
            alert.messageText = "保存当前文档的修改？"
            for title in ["保存", "取消", "放弃修改"] { alert.addButton(withTitle: title) }
            switch alert.runModal() {
            case .alertFirstButtonReturn: save(); if dirty { return }
            case .alertSecondButtonReturn: return
            default: break
            }
        }
        original = nil
        text = ""
        error = nil
        url = next
        mode = 0
        do {
            let values = try next.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true, (values.fileSize ?? Int.max) <= 4_000_000,
                  UTType(filenameExtension: next.pathExtension)?.conforms(to: .text) == true ||
                  ["md","json","yaml","toml","ts","tsx","jsx","rs","go",""].contains(next.pathExtension.lowercased()) else { return }
            let data = try Data(contentsOf: next)
            if let decoded = String(data: data, encoding: .utf8), !decoded.contains("\0") {
                original = data
                text = decoded
            }
        } catch { self.error = error.localizedDescription }
    }

    func save() {
        guard let url, let original, dirty else { return }
        do {
            guard try Data(contentsOf: url) == original else {
                error = "磁盘上的文件已更改。请复制当前修改后重新打开文件。"
                return
            }
            let data = Data(text.utf8)
            try data.write(to: url, options: .atomic)
            self.original = data
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}

private struct FolderContents: View {
    let directory: URL
    let open: (URL) -> Void
    var body: some View {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey,.isPackageKey,.isSymbolicLinkKey], options: [.skipsHiddenFiles])) ?? []
        ForEach(files.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }, id: \.self) { file in
            let info = try? file.resourceValues(forKeys: [.isDirectoryKey,.isPackageKey,.isSymbolicLinkKey])
            if info?.isDirectory == true && info?.isPackage != true && info?.isSymbolicLink != true {
                DisclosureGroup(file.lastPathComponent) { FolderContents(directory: file, open: open) }
            } else {
                Button(file.lastPathComponent) { open(file) }.buttonStyle(.plain)
            }
        }
    }
}

struct WorkspacePanel: View {
    @ObservedObject var vm: AppViewModel
    @ObservedObject var store: DocumentStore
    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("工作区文件").font(.headline)
                Spacer()
                Button { vm.documentPanelVisible = false } label: { Image(systemName: "xmark") }
            }
            List { FolderContents(directory: URL(fileURLWithPath: vm.workspacePath), open: store.open) }
                .frame(maxHeight: store.url == nil ? .infinity : 170)
            if let url = store.url {
                HStack {
                    Text(url.lastPathComponent).lineLimit(1).help(url.path)
                    Spacer()
                    Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: { Image(systemName: "folder") }.help("在访达中显示")
                    Button { NSWorkspace.shared.open(url) } label: { Image(systemName: "arrow.up.right.square") }.help("用默认应用打开")
                }
                if store.editable {
                    if ["md","markdown"].contains(url.pathExtension.lowercased()) {
                        Picker("显示", selection: $store.mode) {
                            Text("源码").tag(0); Text("预览").tag(1); Text("分栏").tag(2)
                        }.pickerStyle(.segmented)
                    }
                    HSplitView {
                        if store.mode != 1 { TextEditor(text: $store.text).font(.system(.body, design: .monospaced)) }
                        if store.mode != 0 { ScrollView { NativeMarkdown(source: store.text, base: url.deletingLastPathComponent(), preview: { vm.previewImage = $0 }).frame(maxWidth: .infinity, alignment: .leading) } }
                    }
                    Button("保存") { store.save() }.disabled(!store.dirty)
                } else if url.pathExtension.lowercased() == "pdf" { PDFPane(url: url).id(url) }
                else { QuickPane(url: url).id(url) }
            }
            if let error = store.error { Text(error).foregroundStyle(.red) }
        }.padding(10)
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
    func updateNSView(_ view: PDFView, context: Context) {}
}

private struct QuickPane: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .normal)!
        view.previewItem = url as NSURL
        return view
    }
    func updateNSView(_ view: QLPreviewView, context: Context) {}
}
