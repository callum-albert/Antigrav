import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension View {
    @ViewBuilder
    func liquidGlassSurface(cornerRadius: CGFloat = 20) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            self
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                )
        }
        #else
        self
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            )
        #endif
    }

    @ViewBuilder
    func liquidGlassCapsule() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular, in: Capsule())
        } else {
            self
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
        }
        #else
        self
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
        #endif
    }
}

struct ContentView: View {
    @ObservedObject var vm: AppViewModel
    @ObservedObject var updater: UpdateManager

    var body: some View {
        NavigationSplitView(columnVisibility: $vm.columnVisibility) {
            sidebarView
                .navigationSplitViewColumnWidth(min: 230, ideal: 268, max: 340)
        } detail: {
            detailView
        }
        .preferredColorScheme(vm.preferredColorScheme)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .navigationTitle(vm.activeSessionTitle)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    vm.createNewSession()
                } label: {
                    Label("新建对话", systemImage: "square.and.pencil")
                }
                .keyboardShortcut("n", modifiers: .command)
                .help("新建对话 (⌘N)")

                Menu {
                    Picker("阅读主题", selection: $vm.readingTheme) {
                        ForEach(ReadingTheme.allCases) { theme in
                            Text(theme.label).tag(theme)
                        }
                    }
                    Divider()
                    Button("放大字号（\(vm.fontSize)pt）") {
                        vm.fontSize = min(24, vm.fontSize + 1)
                    }
                    Button("缩小字号（\(vm.fontSize)pt）") {
                        vm.fontSize = max(12, vm.fontSize - 1)
                    }
                    Button("重置字号（15pt）") {
                        vm.fontSize = 15
                    }
                } label: {
                    Label("阅读外观", systemImage: "textformat.size")
                }
                .help("阅读主题与字号")

                Button {
                    vm.refreshSessions()
                } label: {
                    Label("刷新会话", systemImage: "arrow.clockwise")
                }
                .help("刷新会话列表")

                Menu {
                    Text("Antigrav v\(UpdateManager.currentVersion)")
                    Divider()
                    Button {
                        Task { @MainActor in
                            await updater.checkForUpdates(manual: true)
                        }
                    } label: {
                        Label("立即检查更新", systemImage: "arrow.down.circle")
                    }
                    Toggle("启动时自动检查更新", isOn: $updater.autoCheckEnabled)
                    Button {
                        updater.openReleasesPage()
                    } label: {
                        Label("查看 GitHub Releases", systemImage: "globe")
                    }
                } label: {
                    Label("检查更新", systemImage: updateToolbarIcon)
                }
                .help("版本与更新通道")
            }
        }
    }

    private var updateToolbarIcon: String {
        if case .available = updater.state {
            return "arrow.down.circle.badge.exclamationmark"
        }
        return "arrow.down.circle"
    }

    // MARK: - Sidebar

    private var sidebarView: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                // Workspace selector button
                Button {
                    vm.chooseWorkspace()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "folder.fill")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(vm.workspaceName)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                            Text(vm.workspacePath)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)

                // Scope segmented picker
                Picker("范围", selection: $vm.sessionScope) {
                    ForEach(SessionScope.allCases) { scope in
                        Text(scope.rawValue).tag(scope)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                // Search bar
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    TextField("搜索历史对话…", text: $vm.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                    if !vm.searchQuery.isEmpty {
                        Button {
                            vm.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 8)

            Divider().opacity(0.5)

            // Sessions List
            if vm.filteredSessions.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "bubble.left.and.bubble.right")
                        .font(.system(size: 24))
                        .foregroundStyle(.tertiary)
                    Text(vm.isConnected ? "暂无历史会话" : "正在加载会话…")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                List(selection: Binding(
                    get: { vm.activeSessionId },
                    set: { newId in
                        if let newId, let found = vm.sessions.first(where: { $0.id == newId }) {
                            vm.selectSession(found)
                        }
                    }
                )) {
                    ForEach(vm.filteredSessions) { item in
                        sessionRow(item)
                            .tag(item.id)
                    }
                }
                .listStyle(.sidebar)
            }

            Divider().opacity(0.5)

            // Bottom Connection Footer
            HStack(spacing: 7) {
                Circle()
                    .fill(vm.isConnected ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(vm.statusText)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if !vm.isConnected {
                    Button("重连") {
                        vm.connect()
                    }
                    .font(.system(size: 11))
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
        }
    }

    private func sessionRow(_ item: SessionSummary) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(item.displayTitle)
                .font(.system(size: 13, weight: item.id == vm.activeSessionId ? .semibold : .regular))
                .lineLimit(1)
            HStack(spacing: 6) {
                if vm.sessionScope == .all && !item.folderName.isEmpty {
                    Text(item.folderName)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                        .lineLimit(1)
                }
                if let dt = item.updatedAt {
                    Text(dt, style: .relative)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: - Detail Canvas + Non-Overlapping Liquid Glass Composer

    private var detailView: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                ChatWebView(
                    messages: vm.messages,
                    renderTick: vm.renderTick,
                    isGenerating: vm.isGenerating,
                    theme: vm.readingTheme,
                    fontSize: vm.fontSize
                )

                // Floating top banners (update + error)
                VStack(spacing: 8) {
                    updateBanner
                    if let err = vm.errorBanner {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(err)
                                .font(.system(size: 12.5))
                                .lineLimit(2)
                            Spacer()
                            Button {
                                vm.errorBanner = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .liquidGlassSurface(cornerRadius: 14)
                        .padding(.horizontal, 24)
                    }
                }
                .padding(.top, 10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom composer sits cleanly BELOW ChatWebView (never covers messages)
            VStack(spacing: 8) {
                if let perm = vm.pendingPermission {
                    permissionCard(perm)
                }
                composerCard
            }
            .frame(maxWidth: 820)
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(backgroundLayer.ignoresSafeArea(.all))
    }

    @ViewBuilder
    private var updateBanner: some View {
        switch updater.state {
        case .checking:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("正在检查 GitHub 更新…")
                    .font(.system(size: 12.5))
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .liquidGlassSurface(cornerRadius: 14)
            .padding(.horizontal, 24)

        case .upToDate(let ver):
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("当前已是最新版本（v\(ver)）")
                    .font(.system(size: 12.5))
                Spacer()
                Button {
                    updater.state = .idle
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .liquidGlassSurface(cornerRadius: 14)
            .padding(.horizontal, 24)

        case .available(let info) where updater.dismissedVersion != info.version:
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .foregroundStyle(Color.accentColor)
                Text("发现新版本 \(info.tagName)（当前 v\(UpdateManager.currentVersion)）")
                    .font(.system(size: 12.5, weight: .medium))
                Spacer()
                Button("立即下载更新") {
                    Task { @MainActor in
                        await updater.downloadAndInstall(info)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                Button {
                    updater.dismissedVersion = info.version
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .liquidGlassSurface(cornerRadius: 14)
            .padding(.horizontal, 24)

        case .downloading(let info):
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("正在下载并准备 Antigrav \(info.tagName)…")
                    .font(.system(size: 12.5))
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .liquidGlassSurface(cornerRadius: 14)
            .padding(.horizontal, 24)

        case .readyToRestart(let stagedAppURL, let workDir, let info):
            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                    .foregroundStyle(.green)
                Text("Antigrav \(info.tagName) 已准备就绪，重启即可完成更新")
                    .font(.system(size: 12.5, weight: .medium))
                Spacer()
                Button("立即重启更新") {
                    updater.applyUpdateAndRestart(stagedAppURL: stagedAppURL, workDir: workDir)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                Button {
                    updater.state = .idle
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .liquidGlassSurface(cornerRadius: 14)
            .padding(.horizontal, 24)

        case .downloaded(let url, let info):
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("\(info.tagName) 已下载并打开：\(url.lastPathComponent)")
                    .font(.system(size: 12.5))
                    .lineLimit(1)
                Spacer()
                Button("打开安装包") {
                    NSWorkspace.shared.open(url)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button {
                    updater.state = .idle
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .liquidGlassSurface(cornerRadius: 14)
            .padding(.horizontal, 24)

        case .failed(let msg):
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)
                Text(msg)
                    .font(.system(size: 12.5))
                    .lineLimit(2)
                Spacer()
                Button {
                    updater.state = .idle
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .liquidGlassSurface(cornerRadius: 14)
            .padding(.horizontal, 24)

        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var backgroundLayer: some View {
        switch vm.readingTheme {
        case .system:
            Color(nsColor: .windowBackgroundColor)
        case .light:
            Color(red: 0.985, green: 0.986, blue: 0.990)
        case .dark:
            Color(red: 0.094, green: 0.098, blue: 0.114)
        case .warm:
            Color(red: 0.965, green: 0.941, blue: 0.863)
        }
    }

    private func permissionCard(_ perm: PendingPermission) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "shield.lefthalf.filled")
                    .foregroundStyle(.orange)
                Text("需要权限确认：\(perm.title)")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
            }
            if !perm.inputPreview.isEmpty {
                Text(perm.inputPreview)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            }
            HStack(spacing: 8) {
                ForEach(perm.options) { opt in
                    Button(opt.name) {
                        vm.answerPermission(opt.optionId)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(opt.kind.contains("reject") ? .red : .accentColor)
                    .controlSize(.small)
                }
                Spacer()
                Button("取消") {
                    vm.answerPermission(nil)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(14)
        .liquidGlassSurface(cornerRadius: 18)
        .shadow(color: .black.opacity(0.10), radius: 12, y: 4)
    }

    private var composerCard: some View {
        VStack(spacing: 5) {
            // Attached images strip
            if !vm.attachedImages.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(vm.attachedImages) { img in
                            if let nsImg = NSImage(data: img.data) {
                                ZStack(alignment: .topTrailing) {
                                    Image(nsImage: nsImg)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 46, height: 46)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                                        )
                                    Button {
                                        vm.removeAttachedImage(img.id)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 14))
                                            .foregroundStyle(.white, .red)
                                    }
                                    .buttonStyle(.plain)
                                    .offset(x: 4, y: -4)
                                }
                                .padding(.top, 4)
                                .padding(.trailing, 4)
                            }
                        }
                    }
                }
            }

            // Text input area (compact by default)
            ZStack(alignment: .topLeading) {
                if vm.draftText.isEmpty {
                    Text("输入问题（Enter 发送 · Shift+Enter 换行 · ⌘V 或拖拽图片）…")
                        .font(.system(size: 13.5))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 5)
                        .padding(.leading, 6)
                        .allowsHitTesting(false)
                }
                ComposerTextView(
                    text: $vm.draftText,
                    placeholder: "",
                    onSubmit: { vm.sendMessage() },
                    onPasteImage: { vm.pasteImageFromClipboard() },
                    onDropImageURLs: { urls in vm.attachImages(from: urls) },
                    onDropNSImage: { img in vm.attachNSImage(img) }
                )
                .frame(minHeight: 26, maxHeight: 84)
            }

            // Bottom native control strip
            HStack(spacing: 8) {
                Button {
                    vm.pickImagesFromPanel()
                } label: {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 14))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("添加图片（也支持 ⌘V 粘贴截图）")

                // Model selector
                if let modelOpt = vm.modelOption, !modelOpt.options.isEmpty {
                    Menu {
                        ForEach(modelOpt.options) { choice in
                            Button {
                                vm.selectConfig(configId: modelOpt.id, value: choice.value)
                            } label: {
                                if choice.value == modelOpt.currentValue {
                                    Label(choice.name, systemImage: "checkmark")
                                } else {
                                    Text(choice.name)
                                }
                            }
                        }
                    } label: {
                        controlPill(icon: "sparkles", text: modelOpt.currentLabel)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                // Effort selector
                if let effortOpt = vm.effortOption, !effortOpt.options.isEmpty {
                    Menu {
                        ForEach(effortOpt.options) { choice in
                            Button {
                                vm.selectConfig(configId: effortOpt.id, value: choice.value)
                            } label: {
                                if choice.value == effortOpt.currentValue {
                                    Label(choice.name, systemImage: "checkmark")
                                } else {
                                    Text(choice.name)
                                }
                            }
                        }
                    } label: {
                        controlPill(icon: "brain", text: effortOpt.currentLabel)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                // Mode selector
                if !vm.modes.isEmpty {
                    let modeLabel = vm.modes.first(where: { $0.id == vm.currentMode })?.name ?? vm.currentMode
                    Menu {
                        ForEach(vm.modes) { m in
                            Button {
                                vm.selectMode(m.id)
                            } label: {
                                if m.id == vm.currentMode {
                                    Label(m.name, systemImage: "checkmark")
                                } else {
                                    Text(m.name)
                                }
                            }
                        }
                    } label: {
                        controlPill(icon: "bolt.shield", text: modeLabel.isEmpty ? "Mode" : modeLabel)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                Spacer()

                if let usage = vm.contextUsageLabel {
                    Text(usage)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.05), in: Capsule())
                }

                if vm.isGenerating {
                    Button {
                        vm.cancelGeneration()
                    } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                    .help("停止生成")
                } else {
                    let canSend = vm.isConnected
                        && (!vm.draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || !vm.attachedImages.isEmpty)
                    Button {
                        vm.sendMessage()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(canSend ? Color.accentColor : Color.secondary.opacity(0.4))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                    .help("发送 (Enter)")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .liquidGlassSurface(cornerRadius: 16)
        .shadow(color: .black.opacity(0.08), radius: 10, y: 3)
        .onDrop(of: [.fileURL, .png, .tiff, .image], isTargeted: nil) { providers in
            var handled = false
            for provider in providers {
                if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                    handled = true
                    provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                        guard let data, let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                        Task { @MainActor in
                            vm.attachImage(from: url)
                        }
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.png.identifier) {
                    handled = true
                    provider.loadDataRepresentation(forTypeIdentifier: UTType.png.identifier) { data, _ in
                        guard let data else { return }
                        Task { @MainActor in
                            vm.attachImageData(data, mimeType: "image/png")
                        }
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.tiff.identifier) {
                    handled = true
                    provider.loadDataRepresentation(forTypeIdentifier: UTType.tiff.identifier) { data, _ in
                        guard let data, let img = NSImage(data: data) else { return }
                        Task { @MainActor in
                            vm.attachNSImage(img)
                        }
                    }
                }
            }
            return handled
        }
    }

    private func controlPill(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 11))
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(.primary.opacity(0.85))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Color.primary.opacity(0.06), in: Capsule())
    }
}
