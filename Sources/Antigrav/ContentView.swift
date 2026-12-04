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

    @ViewBuilder
    func liquidGlassInteractiveCapsule() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: Capsule())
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
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.openSettings) private var openSettings
    @StateObject private var dividerState = SidebarDividerState()
    @StateObject private var rightDividerState = SidebarDividerState()
    @StateObject private var peekState = SidebarPeekState()
    @StateObject private var showSidebarSearchBox = ViewStateBox(false)
    @StateObject private var showSkillsSheetBox = ViewStateBox(false)

    private let minSidebarWidth: CGFloat = 200
    private let maxSidebarWidth: CGFloat = 440
    private let defaultSidebarWidth: CGFloat = 260

    private let minRightPanelWidth: CGFloat = 280
    private let maxRightPanelWidth: CGFloat = 760
    private let defaultRightPanelWidth: CGFloat = 440

    private var clampedSidebarWidth: CGFloat {
        min(max(vm.sidebarWidth, minSidebarWidth), maxSidebarWidth)
    }

    private var clampedRightPanelWidth: CGFloat {
        min(max(vm.rightPanelWidth, minRightPanelWidth), maxRightPanelWidth)
    }

    private var effectiveTheme: ReadingTheme {
        if vm.readingTheme == .system {
            return systemColorScheme == .dark ? .dark : .light
        }
        return vm.readingTheme
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                if vm.sidebarVisible {
                    sidebarView(isPeek: false)
                        .frame(width: clampedSidebarWidth)
                        .clipped()
                        .ignoresSafeArea(.container, edges: .top)
                        .transition(.move(edge: .leading).combined(with: .opacity))

                    sidebarResizeDivider
                        .ignoresSafeArea(.container, edges: .top)
                }

                detailView
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                    .background(themeBaseColor.ignoresSafeArea(.all))
                    .ignoresSafeArea(.container, edges: .top)

                if vm.documentPanelVisible && !vm.btwVisible {
                    rightResizeDivider
                        .ignoresSafeArea(.container, edges: .top)

                    WorkspacePanel(vm: vm, store: vm.documents)
                        .frame(width: clampedRightPanelWidth)
                        .clipped()
                        .ignoresSafeArea(.container, edges: .top)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
                if vm.btwVisible {
                    rightResizeDivider
                        .ignoresSafeArea(.container, edges: .top)

                    BtwDrawerView(vm: vm)
                        .frame(width: clampedRightPanelWidth)
                        .clipped()
                        .ignoresSafeArea(.container, edges: .top)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }

            if !vm.sidebarVisible {
                // Arc-style left-edge hover trigger strip (below traffic lights)
                Color.clear
                    .frame(width: 10)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .padding(.top, 38)
                    .ignoresSafeArea(.container, edges: .top)
                    .onHover { hovering in
                        peekState.setTriggerHovered(hovering)
                    }

                // Arc-style floating Liquid Glass peek sidebar
                if peekState.isPeeking {
                    sidebarView(isPeek: true)
                        .frame(width: clampedSidebarWidth)
                        .frame(maxHeight: .infinity)
                        .liquidGlassSurface(cornerRadius: 14)
                        .shadow(color: .black.opacity(effectiveTheme == .dark ? 0.42 : 0.16), radius: 22, x: 4, y: 6)
                        .padding(.top, 42)
                        .padding(.leading, 8)
                        .padding(.bottom, 8)
                        .ignoresSafeArea(.container, edges: .top)
                        .onHover { hovering in
                            peekState.setPanelHovered(hovering)
                        }
                        .transition(.move(edge: .leading).combined(with: .opacity))
                        .zIndex(5)
                }

                SidebarToolbarIconButton(
                    systemName: "sidebar.left",
                    helpText: "显示侧边栏 (⌘S)"
                ) {
                    peekState.dismissImmediately()
                    vm.toggleSidebar()
                }
                .padding(.horizontal, 2)
                .liquidGlassInteractiveCapsule()
                .padding(.leading, 78)
                .padding(.top, 6)
                .ignoresSafeArea(.container, edges: .top)
                .zIndex(6)
            }
        }
        .onChange(of: vm.sidebarVisible) { _, visible in
            if visible {
                peekState.dismissImmediately()
            }
        }
        .background(windowShellBackground.ignoresSafeArea(.all))
        .preferredColorScheme(vm.preferredColorScheme)
        .alert("重命名会话", isPresented: Binding(
            get: { vm.renamingSession != nil },
            set: { if !$0 { vm.renamingSession = nil } }
        )) {
            TextField("输入新名称", text: $vm.renameDraft)
            Button("取消", role: .cancel) { vm.renamingSession = nil }
            Button("保存") { vm.commitRename() }
        } message: {
            Text("仅修改本客户端显示标题，不改动 agy CLI 数据。")
        }
        .alert(
            "确定要永久删除这个会话吗？",
            isPresented: Binding(
                get: { vm.deletingSession != nil },
                set: { if !$0 { vm.deletingSession = nil } }
            ),
            presenting: vm.deletingSession
        ) { target in
            Button("删除「\(vm.displayTitle(for: target))」", role: .destructive) {
                vm.deleteSession(target)
            }
            Button("取消", role: .cancel) {
                vm.deletingSession = nil
            }
        } message: { _ in
            Text("将通过官方 agy conversations clean 命令从本机删除该会话记录。")
        }
        .overlay {
            if vm.showQuickSwitcher {
                QuickSwitcherView(vm: vm)
            }
        }
        .overlay {
            if let img = vm.previewImage {
                ZStack {
                    Color.black.opacity(0.75)
                        .ignoresSafeArea()
                        .onTapGesture { vm.previewImage = nil }
                    VStack(spacing: 12) {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 920, maxHeight: 680)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .shadow(color: .black.opacity(0.45), radius: 24)
                        Button("关闭预览") {
                            vm.previewImage = nil
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .padding(28)
                }
                .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private var windowShellBackground: some View {
        switch effectiveTheme {
        case .warm:
            ZStack {
                SidebarVibrancyBackground()
                Color(red: 0.945, green: 0.910, blue: 0.815).opacity(0.72)
            }
        case .dark, .light, .system:
            SidebarVibrancyBackground()
        }
    }

    // MARK: - Sidebar

    private var sidebarResizeDivider: some View {
        Rectangle()
            .fill(
                dividerState.dragStartWidth != nil
                    ? Color.accentColor.opacity(0.65)
                    : Color.primary.opacity(effectiveTheme == .dark ? 0.14 : 0.09)
            )
            .frame(width: dividerState.dragStartWidth != nil ? 2 : 1)
            .overlay(
                Color.clear
                    .frame(width: 8)
                    .contentShape(Rectangle())
                    .background(ResizeCursorOverlay())
                    .onHover { hovering in
                        dividerState.isHovered = hovering
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .global)
                            .onChanged { value in
                                if dividerState.dragStartWidth == nil {
                                    dividerState.dragStartWidth = clampedSidebarWidth
                                }
                                let proposed = (dividerState.dragStartWidth ?? clampedSidebarWidth) + value.translation.width
                                vm.sidebarWidth = min(max(proposed, minSidebarWidth), maxSidebarWidth)
                            }
                            .onEnded { _ in
                                dividerState.dragStartWidth = nil
                            }
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            vm.sidebarWidth = defaultSidebarWidth
                        }
                    }
                    .help("拖拽调整侧边栏宽度，双击重置")
            )
            .zIndex(2)
    }

    private var rightResizeDivider: some View {
        Rectangle()
            .fill(
                rightDividerState.dragStartWidth != nil
                    ? Color.accentColor.opacity(0.65)
                    : Color.primary.opacity(effectiveTheme == .dark ? 0.14 : 0.09)
            )
            .frame(width: rightDividerState.dragStartWidth != nil ? 2 : 1)
            .overlay(
                Color.clear
                    .frame(width: 8)
                    .contentShape(Rectangle())
                    .background(ResizeCursorOverlay())
                    .onHover { hovering in
                        rightDividerState.isHovered = hovering
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .global)
                            .onChanged { value in
                                if rightDividerState.dragStartWidth == nil {
                                    rightDividerState.dragStartWidth = clampedRightPanelWidth
                                }
                                let proposed = (rightDividerState.dragStartWidth ?? clampedRightPanelWidth) - value.translation.width
                                vm.rightPanelWidth = min(max(proposed, minRightPanelWidth), maxRightPanelWidth)
                            }
                            .onEnded { _ in
                                rightDividerState.dragStartWidth = nil
                            }
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            vm.rightPanelWidth = defaultRightPanelWidth
                        }
                    }
                    .help("拖拽调整右侧面板宽度，双击重置")
            )
            .zIndex(2)
    }

    private func sidebarView(isPeek: Bool) -> some View {
        VStack(spacing: 0) {
            // Top titlebar-aligned sidebar toggle
            HStack(spacing: 0) {
                if isPeek {
                    Text("会话")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                } else {
                    Spacer(minLength: 74)
                }
                SidebarToolbarIconButton(
                    systemName: isPeek ? "pin" : "sidebar.left",
                    helpText: isPeek ? "固定显示侧边栏 (⌘S)" : "隐藏侧边栏 (⌘S)"
                ) {
                    peekState.dismissImmediately()
                    vm.toggleSidebar()
                }
            }
            .frame(height: 38)
            .padding(.horizontal, 12)

            // Brand header: Icon + Antigrav + ACP pill
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.primary)
                Text("Antigrav")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                Text("ACP")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(effectiveTheme == .dark ? Color.black : Color.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)
            .padding(.bottom, 12)

            // Full-width "新会话" rounded button
            Button {
                vm.sidebarTab = .chats
                vm.createNewSession()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 13.5, weight: .medium))
                    Text("新会话")
                        .font(.system(size: 13.5, weight: .medium))
                }
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(
                    Color.primary.opacity(effectiveTheme == .dark ? 0.09 : 0.055),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(effectiveTheme == .dark ? 0.14 : 0.09), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
            .padding(.bottom, 10)

            // Clean navigation row: 技能与扩展
            VStack(spacing: 2) {
                sidebarNavRow(
                    icon: "puzzlepiece.extension",
                    title: "技能与扩展",
                    isActive: showSkillsSheetBox.value
                ) {
                    showSkillsSheetBox.value = true
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
            .sheet(isPresented: $showSkillsSheetBox.value) {
                SkillsAndExtensionsView(workspacePath: vm.workspacePath)
            }

            // Section header: 工作区 + [Search, Filter, Add Folder]
            HStack(spacing: 6) {
                Text(vm.sidebarTab == .files ? "文件目录" : "工作区")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        showSidebarSearchBox.value.toggle()
                        if !showSidebarSearchBox.value { vm.searchQuery = "" }
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12.5))
                        .foregroundStyle(showSidebarSearchBox.value ? Color.primary : Color.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("搜索")

                Menu {
                    Button {
                        vm.refreshSessions()
                    } label: {
                        Label("刷新会话列表", systemImage: "arrow.clockwise")
                    }
                    Button {
                        vm.expandedWorkspaces = Set(vm.groupedSessions.map(\.cwd))
                    } label: {
                        Label("展开全部工作区", systemImage: "chevron.down.circle")
                    }
                    Button {
                        vm.expandedWorkspaces.removeAll()
                    } label: {
                        Label("折叠全部工作区", systemImage: "chevron.right.circle")
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("会话选项")

                Button {
                    vm.chooseWorkspace()
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("打开工作区目录 (⌘O)")
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)

            if showSidebarSearchBox.value || !vm.searchQuery.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    TextField(vm.sidebarTab == .chats ? "搜索对话…" : "搜索工作区文件…", text: $vm.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                    if !vm.searchQuery.isEmpty {
                        Button {
                            vm.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Color.primary.opacity(effectiveTheme == .dark ? 0.08 : 0.05),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
            }

            if vm.sidebarTab == .files {
                WorkspaceFileTreeView(
                    rootURL: URL(fileURLWithPath: vm.workspacePath),
                    searchQuery: vm.searchQuery,
                    indexedFiles: vm.workspaceFiles,
                    selectedURL: vm.documents.url,
                    onOpen: { url in
                        vm.documents.open(url)
                        withAnimation(.easeInOut(duration: 0.2)) {
                            vm.btwVisible = false
                            vm.documentPanelVisible = true
                        }
                        if isPeek {
                            peekState.dismissImmediately()
                        }
                    }
                )
                .id(vm.workspacePath)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if vm.groupedSessions.isEmpty {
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
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(vm.groupedSessions) { group in
                            let isCollapsed = !vm.expandedWorkspaces.contains(group.cwd)
                            VStack(alignment: .leading, spacing: 2) {
                                WorkspaceGroupHeader(
                                    folderName: group.folderName,
                                    count: group.sessions.count,
                                    containsActive: group.containsActive,
                                    isCollapsed: isCollapsed,
                                    onToggle: { vm.toggleWorkspaceGroup(group.cwd) },
                                    onNewSession: { vm.createNewSessionInWorkspace(group.cwd) }
                                )

                                if !isCollapsed {
                                    ForEach(group.sessions) { item in
                                        sessionRow(item)
                                            .contentShape(Rectangle())
                                            .onTapGesture {
                                                vm.selectSession(item)
                                            }
                                            .contextMenu {
                                                Button {
                                                    vm.beginRename(item)
                                                } label: {
                                                    Label("重命名…", systemImage: "pencil")
                                                }
                                                if !item.cwd.isEmpty {
                                                    Button {
                                                        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: item.cwd)
                                                    } label: {
                                                        Label("在访达中显示目录", systemImage: "folder")
                                                    }
                                                }
                                                Button {
                                                    let pb = NSPasteboard.general
                                                    pb.clearContents()
                                                    pb.setString(item.id, forType: .string)
                                                } label: {
                                                    Label("复制会话 ID", systemImage: "doc.on.doc")
                                                }
                                                Divider()
                                                Button(role: .destructive) {
                                                    vm.deletingSession = item
                                                } label: {
                                                    Label("删除会话", systemImage: "trash")
                                                }
                                            }
                                            .padding(.leading, 2)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                }
            }

            Divider().opacity(0.35)

            // Bottom User & Connection Footer
            HStack(spacing: 9) {
                let userName = NSFullUserName().isEmpty ? "Antigrav" : NSFullUserName()
                ZStack {
                    Circle()
                        .fill(Color.accentColor.opacity(0.22))
                    Text(String(userName.prefix(1)).uppercased())
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.accentColor)
                }
                .frame(width: 24, height: 24)

                Text(userName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.9))
                    .lineLimit(1)

                Circle()
                    .fill(vm.isConnected ? Color.green : Color.orange)
                    .frame(width: 6.5, height: 6.5)
                    .help(vm.statusText)

                Spacer()

                if !vm.isConnected {
                    Button {
                        vm.connect()
                    } label: {
                        Text("重连")
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                    }
                    .buttonStyle(.plain)
                    .liquidGlassInteractiveCapsule()
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    private func sidebarNavRow(icon: String, title: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 13.5))
                    .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
                    .frame(width: 18, alignment: .center)
                Text(title)
                    .font(.system(size: 13.5, weight: isActive ? .medium : .regular))
                    .foregroundStyle(isActive ? Color.primary : Color.primary.opacity(0.86))
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .background(
                isActive ? Color.primary.opacity(effectiveTheme == .dark ? 0.11 : 0.075) : Color.clear,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func sessionRow(_ item: SessionSummary) -> some View {
        let isActive = item.id == vm.activeSessionId
        let isRunning = vm.runningSessionIds.contains(item.id)
        return HStack(spacing: 8) {
            if isRunning {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.72)
                    .frame(width: 12, height: 12)
            } else {
                Spacer().frame(width: 12)
            }

            Text(vm.displayTitle(for: item))
                .font(.system(size: 13, weight: isActive ? .medium : .regular))
                .foregroundStyle(isActive ? Color.primary : Color.primary.opacity(0.86))
                .lineLimit(1)

            Spacer(minLength: 6)

            if let dt = item.updatedAt {
                Text(formatSessionTime(dt))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary.opacity(0.8))
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
        .background(
            isActive ? Color.primary.opacity(effectiveTheme == .dark ? 0.11 : 0.075) : Color.clear,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
    }

    // MARK: - Detail Canvas + Minimalist Header + Floating Liquid Glass Composer

    private var detailView: some View {
        VStack(spacing: 0) {
            // Ultra-clean minimalist title header
            HStack(spacing: 8) {
                Text(vm.activeSessionTitle)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.88))
                    .lineLimit(1)

                Menu {
                    Section(vm.workspacePath) {
                        Button {
                            vm.chooseWorkspace()
                        } label: {
                            Label("切换工作区目录…", systemImage: "folder.badge.plus")
                        }
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                vm.sidebarVisible = true
                                vm.sidebarTab = .files
                            }
                        } label: {
                            Label("在左侧查看工作区文件", systemImage: "sidebar.left")
                        }
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: vm.workspacePath)])
                        } label: {
                            Label("在访达中显示", systemImage: "arrow.up.forward.square")
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "folder")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                        Text(vm.workspaceName.isEmpty ? vm.workspacePath : vm.workspaceName)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .frame(maxWidth: 180)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .liquidGlassInteractiveCapsule()
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("当前工作区：\(vm.workspacePath)")

                Spacer()
                SidebarToolbarIconButton(
                    systemName: vm.documentPanelVisible ? "sidebar.right" : "doc.text.magnifyingglass",
                    helpText: "工作区文件与文档预览"
                ) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        vm.btwVisible = false
                        vm.documentPanelVisible.toggle()
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 1)
                .liquidGlassInteractiveCapsule()
            }
            .frame(height: 38)
            .padding(.leading, vm.sidebarVisible ? 18 : 114)
            .padding(.trailing, 18)

            ZStack(alignment: .bottom) {
                ChatWebView(
                    messages: vm.messages,
                    renderTick: vm.renderTick,
                    isGenerating: vm.isGenerating,
                    theme: effectiveTheme,
                    fontSize: vm.fontSize,
                    showThinking: vm.showThinking,
                    onRegenerate: { vm.regenerateLastTurn() },
                    onPreviewImage: { img in vm.previewImage = img },
                    onOpenFile: { url in
                        vm.documents.open(url)
                        withAnimation(.easeInOut(duration: 0.2)) {
                            vm.btwVisible = false
                            vm.documentPanelVisible = true
                        }
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)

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
                    Spacer()
                }
                .padding(.top, 6)

                // Soft Apple-style bottom gradient fade
                LinearGradient(
                    stops: [
                        .init(color: themeBaseColor.opacity(0.0), location: 0.0),
                        .init(color: themeBaseColor.opacity(0.68), location: 0.45),
                        .init(color: themeBaseColor.opacity(0.95), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 128)
                .allowsHitTesting(false)

                // Floating bottom stack: @ Mention + Slash menu + Live Plan + Queued strip + Permission card + Liquid Glass Composer
                VStack(spacing: 8) {
                    if vm.isAtMentionVisible {
                        atMentionMenu
                    }
                    if vm.isSlashMenuVisible {
                        slashCommandMenu
                    }
                    if !vm.planEntries.isEmpty {
                        PlanChecklistView(entries: vm.planEntries)
                    }
                    if !vm.queuedMessages.isEmpty {
                        queuedMessagesCard
                    }
                    if let perm = vm.pendingPermission {
                        permissionCard(perm)
                    }
                    composerCard
                    composerTelemetryFooter
                }
                .frame(minWidth: 0, maxWidth: 1160)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(backgroundLayer)
    }

    private var themeBaseColor: Color {
        switch effectiveTheme {
        case .light, .system:
            return Color(red: 0.985, green: 0.986, blue: 0.990)
        case .dark:
            return Color(red: 0.094, green: 0.098, blue: 0.114)
        case .warm:
            return Color(red: 0.965, green: 0.941, blue: 0.863)
        }
    }

    private var queuedMessagesCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(vm.queuedMessages) { item in
                HStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.accentColor)
                    Text("排队等待发送：\(item.preview)")
                        .font(.system(size: 12))
                        .lineLimit(1)
                    Spacer()
                    Button("立即发送 (⏎)") {
                        vm.sendQueuedNow(item.id)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help("中断当前回复并立即发送这条消息")
                    Button("撤回") {
                        vm.recallQueuedMessage(item.id)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    Button {
                        vm.removeQueuedMessage(item.id)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .liquidGlassSurface(cornerRadius: 14)
        .shadow(color: .black.opacity(0.08), radius: 10, y: 3)
    }

    private var atMentionMenu: some View {
        let files = vm.filteredMentionFiles
        return ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(files.enumerated()), id: \.element.id) { idx, file in
                    let isSelected = idx == vm.selectedMentionIndex
                    Button {
                        vm.applyAtMention(file)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 11.5))
                                .foregroundStyle(isSelected ? Color.white : Color.accentColor)
                            Text(file.name)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(isSelected ? Color.white : Color.primary)
                            Text(file.relativePath)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            isSelected ? Color.accentColor : Color.clear,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(6)
        }
        .frame(maxHeight: 220)
        .liquidGlassSurface(cornerRadius: 14)
        .shadow(color: .black.opacity(0.12), radius: 14, y: 4)
    }

    private var slashCommandMenu: some View {
        let cmds = vm.filteredSlashCommands
        return ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(cmds.enumerated()), id: \.element.id) { idx, cmd in
                    let isSelected = idx == vm.selectedSlashIndex
                    Button {
                        vm.applySlashCommand(cmd)
                    } label: {
                        HStack(spacing: 10) {
                            Text("/\(cmd.name)")
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(isSelected ? Color.white : Color.accentColor)
                            Text(cmd.description)
                                .font(.system(size: 12))
                                .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.secondary)
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            isSelected ? Color.accentColor : Color.clear,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(6)
        }
        .frame(maxHeight: 220)
        .liquidGlassSurface(cornerRadius: 14)
        .shadow(color: .black.opacity(0.12), radius: 14, y: 4)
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
        themeBaseColor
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
                let defaultAllowId = perm.options.first(where: { $0.kind.lowercased().contains("allow_once") })?.optionId
                    ?? perm.options.first(where: { $0.kind.lowercased().contains("allow") })?.optionId
                    ?? perm.options.first(where: { !$0.kind.lowercased().contains("reject") })?.optionId
                ForEach(perm.options) { opt in
                    let isPrimary = opt.optionId == defaultAllowId
                    Button(isPrimary ? "\(opt.name) (⏎)" : opt.name) {
                        vm.answerPermission(opt.optionId)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(opt.kind.contains("reject") ? .red : .accentColor)
                    .controlSize(.small)
                }
                Spacer()
                Button("取消 (Esc)") {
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

    private var composerTelemetryFooter: some View {
        let tokPerSecText: String = {
            if let tps = vm.lastTurnTokPerSec {
                return "\(Int(tps.rounded())) tok/s"
            }
            return "— tok/s"
        }()

        let cacheHitText: String = {
            if vm.sessionInputTokens > 0 {
                let pct = Int((Double(vm.sessionCachedTokens) * 100.0 / Double(vm.sessionInputTokens)).rounded())
                return "缓存命中 \(min(100, max(0, pct)))%"
            }
            return "缓存命中 —"
        }()

        let contextPctText: String = {
            if vm.contextSize > 0 {
                let pct = Int((Double(vm.contextUsed) * 100.0 / Double(vm.contextSize)).rounded())
                return "\(min(100, max(0, pct)))%"
            }
            if let label = vm.contextUsageLabel {
                return label
            }
            return "0%"
        }()

        return Button {
            vm.showUsagePopover.toggle()
        } label: {
            HStack(spacing: 18) {
                HStack(spacing: 5) {
                    Image(systemName: "speedometer")
                        .font(.system(size: 11))
                    Text(tokPerSecText)
                }

                HStack(spacing: 5) {
                    Image(systemName: "cylinder.split.1x2")
                        .font(.system(size: 11))
                    Text(cacheHitText)
                }

                HStack(spacing: 5) {
                    Image(systemName: "circle.dashed")
                        .font(.system(size: 11))
                    Text(contextPctText)
                }
            }
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary.opacity(0.85))
            .padding(.top, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $vm.showUsagePopover, arrowEdge: .top) {
            usagePopoverView
        }
        .help("点击查看账号方案、上下文窗口与本会话 Token 用量")
    }

    private var composerCard: some View {
        VStack(spacing: 5) {
            // Attached images + files strip
            if !vm.attachedImages.isEmpty || !vm.attachedFiles.isEmpty {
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
                                        .onTapGesture {
                                            vm.previewImage = nsImg
                                        }
                                        .help("点击预览大图")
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

                        ForEach(vm.attachedFiles) { file in
                            HStack(spacing: 5) {
                                Image(systemName: "doc.text.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color.accentColor)
                                Text(file.name)
                                    .font(.system(size: 11.5))
                                    .lineLimit(1)
                                    .frame(maxWidth: 150)
                                Button {
                                    vm.removeAttachedFile(file.id)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
            }

            // Text input area (harmonized typography + native IME-safe placeholder)
            let composerFontSize = CGFloat(min(max(vm.fontSize, 13), 18))
            ComposerTextView(
                text: $vm.draftText,
                placeholder: "发消息或创建任务，/ 调用指令，@ 文件或对话",
                fontSize: composerFontSize,
                onSubmit: { vm.sendMessage() },
                onPasteImage: { vm.pasteImageFromClipboard() },
                onDropImageURLs: { urls in vm.attachURLs(urls) },
                onDropNSImage: { img in vm.attachNSImage(img) }
            )
            .frame(minHeight: 28, maxHeight: 96)

            // Bottom native control strip
            HStack(spacing: 8) {
                Button {
                    vm.pickFilesFromPanel()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.82))
                        .frame(width: 26, height: 26)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .help("添加文件或图片（支持拖拽与 ⌘V 粘贴截图）")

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
                        HStack(spacing: 5) {
                            Image(systemName: "bolt.shield")
                                .font(.system(size: 11.5))
                            Text(modeLabel.isEmpty ? "标准模式" : modeLabel)
                                .font(.system(size: 12, weight: .medium))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                Spacer()

                // Model selector (compact inline label)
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
                        HStack(spacing: 4) {
                            Text(modelOpt.currentLabel)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.primary.opacity(0.85))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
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
                        HStack(spacing: 3) {
                            Text(effortOpt.currentLabel)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 4)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                let canSend = vm.isConnected
                    && (!vm.draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || !vm.attachedImages.isEmpty
                        || !vm.attachedFiles.isEmpty)

                if vm.isGenerating {
                    if canSend {
                        Button {
                            vm.sendMessage()
                        } label: {
                            Image(systemName: "text.badge.plus")
                                .font(.system(size: 17))
                                .foregroundStyle(Color.accentColor)
                        }
                        .buttonStyle(.plain)
                        .help("加入待发队列（等本轮结束后自动发送）")
                    }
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
                            vm.attachURLs([url])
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

    private var usagePopoverView: some View {
        let ratio: Double = vm.contextSize > 0
            ? min(1.0, Double(vm.contextUsed) / Double(vm.contextSize))
            : 0
        let totalIn = vm.sessionInputTokens + vm.sessionCachedTokens
        let cachePct = totalIn > 0
            ? Int((Double(vm.sessionCachedTokens) / Double(totalIn) * 100).rounded())
            : 0

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("额度与用量", systemImage: "chart.bar.doc.horizontal")
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer()
                if !vm.accountTier.isEmpty {
                    Text(vm.accountTier)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("当前上下文窗口")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(vm.contextUsageLabel ?? "0 / —")
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                }
                ProgressView(value: ratio)
                    .tint(ratio > 0.75 ? .red : .accentColor)
                if vm.contextSize > 0 {
                    Text(String(format: "已占用 %.1f%%", ratio * 100))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("本会话 Token 统计（ACP）")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                HStack {
                    usageMetric(title: "总计", value: formatTokenCount(vm.sessionTotalTokens))
                    Spacer()
                    usageMetric(title: "输入", value: formatTokenCount(vm.sessionInputTokens))
                    Spacer()
                    usageMetric(title: "缓存", value: "\(formatTokenCount(vm.sessionCachedTokens)) (\(cachePct)%)")
                    Spacer()
                    usageMetric(title: "输出", value: formatTokenCount(vm.sessionOutputTokens))
                }
            }

            Divider()

            HStack {
                Text("账户 5h / 每周总配额未通过 ACP 开放")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("终端查 /usage") {
                    vm.showUsagePopover = false
                    vm.openTerminalForUsage()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
        .padding(14)
        .frame(width: 320)
    }

    private func usageMetric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
        }
    }

    private func formatTokenCount(_ count: Int) -> String {
        if count >= 1_000_000 {
            return String(format: "%.2fM", Double(count) / 1_000_000.0)
        } else if count >= 1_000 {
            return String(format: "%.1fk", Double(count) / 1_000.0)
        }
        return "\(count)"
    }

    private func controlPill(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 11.5))
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(.primary.opacity(0.85))
        .padding(.horizontal, 10)
        .padding(.vertical, 4.5)
        .liquidGlassInteractiveCapsule()
    }
}

private struct SidebarVibrancyBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = .sidebar
        nsView.blendingMode = .behindWindow
    }
}

private final class SidebarDividerState: ObservableObject {
    @Published var dragStartWidth: CGFloat? = nil
    @Published var isHovered: Bool = false
}

@MainActor
private final class SidebarPeekState: ObservableObject {
    @Published var isPeeking: Bool = false
    private var isTriggerHovered: Bool = false
    private var isPanelHovered: Bool = false
    private var hideWork: DispatchWorkItem?

    func setTriggerHovered(_ hovered: Bool) {
        isTriggerHovered = hovered
        if hovered {
            hideWork?.cancel()
            hideWork = nil
            if !isPeeking {
                withAnimation(.easeOut(duration: 0.20)) {
                    isPeeking = true
                }
            }
        } else {
            scheduleHideIfNeeded()
        }
    }

    func setPanelHovered(_ hovered: Bool) {
        isPanelHovered = hovered
        if hovered {
            hideWork?.cancel()
            hideWork = nil
        } else {
            scheduleHideIfNeeded()
        }
    }

    func dismissImmediately() {
        hideWork?.cancel()
        hideWork = nil
        isTriggerHovered = false
        isPanelHovered = false
        if isPeeking {
            withAnimation(.easeIn(duration: 0.16)) {
                isPeeking = false
            }
        }
    }

    private func scheduleHideIfNeeded() {
        guard !isTriggerHovered && !isPanelHovered else { return }
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, !self.isTriggerHovered && !self.isPanelHovered else { return }
                withAnimation(.easeIn(duration: 0.18)) {
                    self.isPeeking = false
                }
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }
}

private final class HoverState: ObservableObject {
    @Published var isHovered: Bool = false
}

private final class WorkspaceHeaderHoverState: ObservableObject {
    @Published var isRowHovered: Bool = false
    @Published var isPlusHovered: Bool = false
}

struct SidebarToolbarIconButton: View {
    let systemName: String
    let helpText: String
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(hover.isHovered ? Color.primary : Color.secondary)
                .frame(width: 28, height: 24)
                .background(
                    hover.isHovered ? Color.primary.opacity(0.08) : Color.clear,
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovered = $0 }
        .help(helpText)
    }
}

private struct WorkspaceGroupHeader: View {
    let folderName: String
    let count: Int
    let containsActive: Bool
    let isCollapsed: Bool
    let onToggle: () -> Void
    let onNewSession: () -> Void

    @StateObject private var hover = WorkspaceHeaderHoverState()

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onToggle) {
                HStack(spacing: 6) {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 12, alignment: .center)
                    Image(systemName: containsActive ? "folder.fill" : "folder")
                        .font(.system(size: 13.5))
                        .foregroundStyle(containsActive ? Color.accentColor : Color.secondary)
                    Text(folderName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(containsActive ? Color.primary : Color.primary.opacity(0.84))
                        .lineLimit(1)
                    Text("\(count)")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onNewSession) {
                Image(systemName: "plus")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(
                        hover.isPlusHovered
                            ? Color.primary
                            : Color.secondary.opacity(hover.isRowHovered ? 0.9 : 0.48)
                    )
                    .frame(width: 22, height: 22)
                    .background(
                        hover.isPlusHovered ? Color.primary.opacity(0.09) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .onHover { hover.isPlusHovered = $0 }
            .help("在 \(folderName) 中新建对话")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            hover.isRowHovered ? Color.primary.opacity(0.04) : Color.clear,
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
        .onHover { hover.isRowHovered = $0 }
    }
}

private struct ResizeCursorOverlay: NSViewRepresentable {
    func makeNSView(context: Context) -> ResizeCursorNSView {
        ResizeCursorNSView()
    }

    func updateNSView(_ nsView: ResizeCursorNSView, context: Context) {}

    final class ResizeCursorNSView: NSView {
        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .resizeLeftRight)
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }
    }
}
