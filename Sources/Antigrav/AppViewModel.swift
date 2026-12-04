import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

@MainActor
final class AppViewModel: ObservableObject {
    @Published var documentPanelVisible = false
    let documents = DocumentStore()
    @Published var workspacePath: String {
        didSet {
            UserDefaults.standard.set(workspacePath, forKey: "antigrav.workspace")
            refreshWorkspaceFiles()
        }
    }
    @Published var additionalDirectories: [String] {
        didSet { UserDefaults.standard.set(additionalDirectories, forKey: "antigrav.additionalDirs") }
    }
    @Published var customSystemPrompt: String {
        didSet { UserDefaults.standard.set(customSystemPrompt, forKey: "antigrav.customSystemPrompt") }
    }
    @Published var notificationsEnabled: Bool {
        didSet { UserDefaults.standard.set(notificationsEnabled, forKey: "antigrav.notificationsEnabled") }
    }
    @Published var showThinking: Bool {
        didSet { UserDefaults.standard.set(showThinking, forKey: "antigrav.showThinking") }
    }
    @Published var readingTheme: ReadingTheme {
        didSet { UserDefaults.standard.set(readingTheme.rawValue, forKey: "antigrav.theme") }
    }
    @Published var fontSize: Int {
        didSet { UserDefaults.standard.set(fontSize, forKey: "antigrav.fontSize") }
    }

    @Published var isConnected: Bool = false
    @Published var statusText: String = "正在连接 agy acp…"
    @Published var errorBanner: String?
    @Published var authMethods: [AuthMethodInfo] = []

    @Published var sessions: [SessionSummary] = []
    @Published var searchQuery: String = ""
    @Published var expandedWorkspaces: Set<String> = []
    @Published var sidebarVisible: Bool = true
    @Published var sidebarTab: SidebarTab = .chats
    @Published var sidebarWidth: CGFloat {
        didSet { UserDefaults.standard.set(Double(sidebarWidth), forKey: "antigrav.sidebarWidth") }
    }
    @Published var rightPanelWidth: CGFloat {
        didSet { UserDefaults.standard.set(Double(rightPanelWidth), forKey: "antigrav.rightPanelWidth") }
    }
    @Published var showQuickSwitcher: Bool = false

    // Ephemeral /btw right-side drawer state (isolated from main conversation)
    @Published var btwVisible: Bool = false
    @Published var btwMessages: [ChatMessage] = []
    @Published var btwDraft: String = ""
    @Published var btwIsGenerating: Bool = false
    private var btwSessionId: String? = nil
    private var pendingBtwPrompt: String? = nil
    private var ephemeralBtwSessionIds: Set<String> = []

    @Published var activeSessionId: String?
    @Published var activeSessionTitle: String = "新对话"
    @Published var messages: [ChatMessage] = []
    @Published var planEntries: [PlanEntry] = []
    @Published var renderTick: Int = 0
    @Published var runningSessionIds: Set<String> = []
    @Published var liveElapsedSeconds: Double = 0
    private var cancelPendingSessionIds: Set<String> = []

    var isGenerating: Bool {
        guard let sid = activeSessionId else { return false }
        return runningSessionIds.contains(sid)
    }

    @Published var configOptions: [ConfigOption] = []
    @Published var modes: [ModeInfo] = []
    @Published var currentMode: String = ""
    @Published var accountTier: String = ""
    @Published var contextUsed: Int = 0
    @Published var contextSize: Int = 0
    @Published var sessionInputTokens: Int = 0
    @Published var sessionCachedTokens: Int = 0
    @Published var sessionOutputTokens: Int = 0
    @Published var sessionThoughtTokens: Int = 0
    @Published var sessionTotalTokens: Int = 0
    @Published var lastTurnTokPerSec: Double? = nil
    @Published var showUsagePopover: Bool = false

    @Published var availableCommands: [SlashCommandInfo] = []
    @Published var selectedSlashIndex: Int = 0
    @Published var workspaceFiles: [WorkspaceFileCandidate] = []
    @Published var selectedMentionIndex: Int = 0

    @Published var draftText: String = "" {
        didSet {
            selectedSlashIndex = 0
            selectedMentionIndex = 0
        }
    }
    @Published var attachedImages: [AttachedImage] = []
    @Published var attachedFiles: [AttachedFile] = []
    @Published var queuedMessages: [QueuedMessage] = []
    @Published var previewImage: NSImage?
    @Published var pendingPermission: PendingPermission?

    // Local display title overrides for renamed sessions (never touches agy internal DB)
    @Published var customTitles: [String: String] = [:]
    @Published var renamingSession: SessionSummary?
    @Published var renameDraft: String = ""
    @Published var deletingSession: SessionSummary?

    private var savedTurnTimings: [String: Double] = [:]
    private var liveTimer: Timer?

    private var savedConfigValues: [String: String] {
        get { (UserDefaults.standard.dictionary(forKey: "antigrav.savedConfigValues") as? [String: String]) ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "antigrav.savedConfigValues") }
    }
    private var savedMode: String {
        get { UserDefaults.standard.string(forKey: "antigrav.preferredMode") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "antigrav.preferredMode") }
    }

    private let client = ACPClient()
    private var loadingHistorySessionId: String? = nil
    private var cachedMessagesBySession: [String: [ChatMessage]] = [:]
    private var cachedPlansBySession: [String: [PlanEntry]] = [:]
    private var queuedMessagesBySession: [String: [QueuedMessage]] = [:]
    private var turnStartTimesBySession: [String: Date] = [:]
    private var keyMonitor: Any?

    init() {
        let savedWs = UserDefaults.standard.string(forKey: "antigrav.workspace")
        if let savedWs, FileManager.default.fileExists(atPath: savedWs) {
            self.workspacePath = savedWs
        } else {
            self.workspacePath = FileManager.default.homeDirectoryForCurrentUser.path
        }

        let savedAddDirs = (UserDefaults.standard.stringArray(forKey: "antigrav.additionalDirs") ?? [])
            .filter { FileManager.default.fileExists(atPath: $0) }
        self.additionalDirectories = savedAddDirs

        self.customSystemPrompt = UserDefaults.standard.string(forKey: "antigrav.customSystemPrompt") ?? ""
        if UserDefaults.standard.object(forKey: "antigrav.notificationsEnabled") != nil {
            self.notificationsEnabled = UserDefaults.standard.bool(forKey: "antigrav.notificationsEnabled")
        } else {
            self.notificationsEnabled = true
        }
        if UserDefaults.standard.object(forKey: "antigrav.showThinking") != nil {
            self.showThinking = UserDefaults.standard.bool(forKey: "antigrav.showThinking")
        } else {
            self.showThinking = true
        }

        let savedTheme = UserDefaults.standard.string(forKey: "antigrav.theme") ?? ReadingTheme.system.rawValue
        self.readingTheme = ReadingTheme(rawValue: savedTheme) ?? .system

        let savedFont = UserDefaults.standard.integer(forKey: "antigrav.fontSize")
        self.fontSize = (12...24).contains(savedFont) ? savedFont : 15

        let savedSidebarW = UserDefaults.standard.double(forKey: "antigrav.sidebarWidth")
        self.sidebarWidth = (200...440).contains(savedSidebarW) ? CGFloat(savedSidebarW) : 260

        let savedRightW = UserDefaults.standard.double(forKey: "antigrav.rightPanelWidth")
        self.rightPanelWidth = (280...760).contains(savedRightW) ? CGFloat(savedRightW) : 440

        if let savedTitles = UserDefaults.standard.dictionary(forKey: "antigrav.customTitles") as? [String: String] {
            self.customTitles = savedTitles
        }
        if let timings = UserDefaults.standard.dictionary(forKey: "antigrav.turnTimings") as? [String: Double] {
            self.savedTurnTimings = timings
        }

        // Migrate legacy v0.2.0 preference keys into savedConfigValues once
        var migrated = savedConfigValues
        var changed = false
        if migrated["model"] == nil, let oldModel = UserDefaults.standard.string(forKey: "antigrav.preferredModel"), !oldModel.isEmpty {
            migrated["model"] = oldModel
            changed = true
        }
        if migrated["thought_level"] == nil, let oldEff = UserDefaults.standard.string(forKey: "antigrav.preferredEffort"), !oldEff.isEmpty {
            migrated["thought_level"] = oldEff
            changed = true
        }
        if changed {
            savedConfigValues = migrated
        }

        requestNotificationPermission()

        client.onEvent = { [weak self] event in
            self?.handleEvent(event)
        }
        installShortcutMonitor()
        refreshWorkspaceFiles()
        connect()
    }

    private func installShortcutMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let mods = event.modifierFlags.intersection([.control, .command, .option, .shift])

            // Cmd + S: toggle sidebar
            if mods == .command,
               event.charactersIgnoringModifiers?.lowercased() == "s" {
                Task { @MainActor [weak self] in
                    self?.toggleSidebar()
                }
                return nil
            }

            // Cmd + K: toggle Quick Switcher
            if mods == .command,
               event.charactersIgnoringModifiers?.lowercased() == "k" {
                Task { @MainActor [weak self] in
                    self?.showQuickSwitcher.toggle()
                }
                return nil
            }

            // Cmd + B: toggle /btw right side drawer
            if mods == .command,
               event.charactersIgnoringModifiers?.lowercased() == "b" {
                Task { @MainActor [weak self] in
                    self?.toggleBtwDrawer()
                }
                return nil
            }

            // Esc closes Quick Switcher or image preview lightbox if open
            if event.keyCode == 53 && mods.isEmpty {
                if self.showQuickSwitcher {
                    Task { @MainActor [weak self] in
                        self?.showQuickSwitcher = false
                    }
                    return nil
                }
                if self.previewImage != nil {
                    Task { @MainActor [weak self] in
                        self?.previewImage = nil
                    }
                    return nil
                }
            }

            // When a permission prompt is visible: Enter approves, Esc cancels
            if self.pendingPermission != nil {
                let isReturn = event.keyCode == 36 || event.keyCode == 76
                if isReturn && mods.isEmpty {
                    Task { @MainActor [weak self] in
                        self?.approveDefaultPermission()
                    }
                    return nil
                }
                if event.keyCode == 53 && mods.isEmpty {
                    Task { @MainActor [weak self] in
                        self?.answerPermission(nil)
                    }
                    return nil
                }
            }

            // @ File mention autocomplete keyboard navigation
            if self.isAtMentionVisible {
                if event.keyCode == 126 { // Up arrow
                    Task { @MainActor [weak self] in self?.moveMentionSelection(-1) }
                    return nil
                }
                if event.keyCode == 125 { // Down arrow
                    Task { @MainActor [weak self] in self?.moveMentionSelection(1) }
                    return nil
                }
                if event.keyCode == 48 { // Tab
                    Task { @MainActor [weak self] in self?.acceptSelectedMention() }
                    return nil
                }
                if event.keyCode == 53 { // Esc
                    Task { @MainActor [weak self] in self?.dismissAtMention() }
                    return nil
                }
            }

            // Slash command menu keyboard navigation (Up / Down / Tab / Esc)
            if self.isSlashMenuVisible {
                if event.keyCode == 126 { // Up arrow
                    Task { @MainActor [weak self] in self?.moveSlashSelection(-1) }
                    return nil
                }
                if event.keyCode == 125 { // Down arrow
                    Task { @MainActor [weak self] in self?.moveSlashSelection(1) }
                    return nil
                }
                if event.keyCode == 48 { // Tab
                    Task { @MainActor [weak self] in self?.acceptSelectedSlashCommand() }
                    return nil
                }
                if event.keyCode == 53 { // Esc
                    Task { @MainActor [weak self] in self?.draftText = "" }
                    return nil
                }
            }

            return event
        }
    }

    // MARK: - @ File Mention Autocomplete

    private var activeAtMentionRange: Range<String.Index>? {
        guard let atIdx = draftText.lastIndex(of: "@") else { return nil }
        // Must be at start or preceded by whitespace
        if atIdx > draftText.startIndex {
            let prev = draftText[draftText.index(before: atIdx)]
            if !prev.isWhitespace && !prev.isNewline { return nil }
        }
        let after = draftText[draftText.index(after: atIdx)...]
        if after.contains(where: { $0.isWhitespace || $0.isNewline }) { return nil }
        return atIdx..<draftText.endIndex
    }

    var atMentionQuery: String? {
        guard let range = activeAtMentionRange else { return nil }
        return String(draftText[draftText.index(after: range.lowerBound)...])
    }

    var filteredMentionFiles: [WorkspaceFileCandidate] {
        guard let q = atMentionQuery?.lowercased() else { return [] }
        let all = workspaceFiles
        if q.isEmpty { return Array(all.prefix(12)) }
        let matched = all.filter {
            $0.name.lowercased().contains(q) || $0.relativePath.lowercased().contains(q)
        }
        return Array(matched.prefix(12))
    }

    var isAtMentionVisible: Bool {
        atMentionQuery != nil && !filteredMentionFiles.isEmpty
    }

    func moveMentionSelection(_ delta: Int) {
        let count = filteredMentionFiles.count
        guard count > 0 else { return }
        selectedMentionIndex = (selectedMentionIndex + delta + count) % count
    }

    func acceptSelectedMention() {
        let list = filteredMentionFiles
        guard !list.isEmpty else { return }
        let idx = min(max(0, selectedMentionIndex), list.count - 1)
        applyAtMention(list[idx])
    }

    func applyAtMention(_ file: WorkspaceFileCandidate) {
        if let range = activeAtMentionRange {
            draftText.replaceSubrange(range, with: "")
        }
        let url = URL(fileURLWithPath: file.path)
        _ = attachURLs([url])
    }

    func dismissAtMention() {
        if let range = activeAtMentionRange {
            draftText.replaceSubrange(range, with: "")
        }
    }

    func refreshWorkspaceFiles() {
        let rootPath = workspacePath
        let extraDirs = additionalDirectories
        Task.detached(priority: .utility) { [weak self] in
            let ignored: Set<String> = [
                ".git", "node_modules", ".build", "build", "dist", ".next",
                "__pycache__", ".venv", "venv", "DerivedData", ".DS_Store", ".project-memory"
            ]
            var results: [WorkspaceFileCandidate] = []
            let fm = FileManager.default

            func scan(baseDir: String, prefix: String) {
                guard results.count < 600 else { return }
                let rootURL = URL(fileURLWithPath: baseDir)
                guard let enumerator = fm.enumerator(
                    at: rootURL,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                ) else { return }

                for case let url as URL in enumerator {
                    if results.count >= 600 { break }
                    let name = url.lastPathComponent
                    if ignored.contains(name) {
                        enumerator.skipDescendants()
                        continue
                    }
                    let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                    if isDir { continue }
                    let rel = url.path.replacingOccurrences(of: baseDir + "/", with: "")
                    let displayRel = prefix.isEmpty ? rel : "\(prefix)/\(rel)"
                    results.append(WorkspaceFileCandidate(
                        path: url.path,
                        relativePath: displayRel,
                        name: name,
                        isDirectory: false
                    ))
                }
            }

            scan(baseDir: rootPath, prefix: "")
            for dir in extraDirs {
                scan(baseDir: dir, prefix: URL(fileURLWithPath: dir).lastPathComponent)
            }

            let finalResults = results.sorted { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
            await MainActor.run { [weak self] in
                self?.workspaceFiles = finalResults
            }
        }
    }

    var allSlashCommands: [SlashCommandInfo] {
        let localCmds = [
            SlashCommandInfo(name: "btw", description: "打开右侧 /btw 旁路对话（不影响当前主会话）", isLocal: true),
            SlashCommandInfo(name: "new", description: "开启一个全新对话", isLocal: true),
            SlashCommandInfo(name: "clear", description: "清空当前对话并新建会话", isLocal: true),
            SlashCommandInfo(name: "usage", description: "查看当前账号方案与上下文/Token 用量", isLocal: true),
        ]
        var merged = availableCommands
        for lc in localCmds where !merged.contains(where: { $0.name == lc.name }) {
            merged.append(lc)
        }
        return merged
    }

    var isSlashMenuVisible: Bool {
        !filteredSlashCommands.isEmpty
    }

    var filteredSlashCommands: [SlashCommandInfo] {
        guard draftText.hasPrefix("/"),
              !draftText.contains("\n"),
              !draftText.contains(" ")
        else { return [] }
        let query = String(draftText.dropFirst()).lowercased()
        let all = allSlashCommands
        if query.isEmpty { return all }
        return all.filter {
            $0.name.lowercased().contains(query)
                || $0.description.lowercased().contains(query)
        }
    }

    func moveSlashSelection(_ delta: Int) {
        let count = filteredSlashCommands.count
        guard count > 0 else { return }
        selectedSlashIndex = (selectedSlashIndex + delta + count) % count
    }

    func applySlashCommand(_ cmd: SlashCommandInfo) {
        if cmd.isLocal {
            draftText = ""
            switch cmd.name {
            case "btw":
                openBtwDrawer()
            case "new", "clear":
                createNewSession()
            case "usage":
                showUsagePopover = true
            default:
                break
            }
            return
        }
        draftText = "/\(cmd.name) "
    }

    func acceptSelectedSlashCommand() {
        let list = filteredSlashCommands
        guard !list.isEmpty else { return }
        let idx = min(max(0, selectedSlashIndex), list.count - 1)
        applySlashCommand(list[idx])
    }

    func approveDefaultPermission() {
        guard let perm = pendingPermission else { return }
        let preferred = perm.options.first(where: { $0.kind.lowercased().contains("allow_once") })
            ?? perm.options.first(where: { $0.kind.lowercased().contains("allow") })
            ?? perm.options.first(where: { !$0.kind.lowercased().contains("reject") })
            ?? perm.options.first
        answerPermission(preferred?.optionId)
    }

    func displayTitle(for item: SessionSummary) -> String {
        if let custom = customTitles[item.id]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty {
            return custom
        }
        return item.displayTitle
    }

    var groupedSessions: [WorkspaceSessionGroup] {
        let items = filteredSessions
        var buckets: [String: [SessionSummary]] = [:]
        for item in items {
            let key = item.cwd.isEmpty ? workspacePath : item.cwd
            buckets[key, default: []].append(item)
        }

        var groups: [WorkspaceSessionGroup] = buckets.map { cwd, list in
            // Keep sessions within a workspace in stable order (never jump when switching active session)
            let sorted = list.sorted { a, b in
                let ta = a.updatedAt ?? .distantPast
                let tb = b.updatedAt ?? .distantPast
                if ta != tb { return ta > tb }
                return a.id < b.id
            }
            let hasActive = sorted.contains(where: { $0.id == activeSessionId })
            let name = URL(fileURLWithPath: cwd).lastPathComponent
            return WorkspaceSessionGroup(
                cwd: cwd,
                folderName: name.isEmpty ? cwd : name,
                sessions: sorted,
                containsActive: hasActive
            )
        }

        groups.sort { a, b in
            let aTime = a.sessions.first?.updatedAt ?? .distantPast
            let bTime = b.sessions.first?.updatedAt ?? .distantPast
            if aTime != bTime { return aTime > bTime }
            return a.cwd < b.cwd
        }
        return groups
    }

    func beginRename(_ item: SessionSummary) {
        renamingSession = item
        renameDraft = displayTitle(for: item)
    }

    func commitRename() {
        guard let item = renamingSession else { return }
        let trimmed = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            customTitles.removeValue(forKey: item.id)
        } else {
            customTitles[item.id] = trimmed
        }
        UserDefaults.standard.set(customTitles, forKey: "antigrav.customTitles")
        if item.id == activeSessionId {
            activeSessionTitle = displayTitle(for: item)
        }
        renamingSession = nil
        renameDraft = ""
    }

    func deleteSession(_ item: SessionSummary) {
        deletingSession = nil
        guard let agyPath = ACPClient.resolveAgyPath() else {
            errorBanner = "未找到 agy 可执行文件"
            return
        }
        let sid = item.id
        let cwd = workspacePath
        if activeSessionId == sid {
            client.closeSession(sessionId: sid)
        }
        Task.detached(priority: .userInitiated) { [weak self] in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: agyPath)
            proc.arguments = ["conversations", "clean", "--yes", sid]
            proc.environment = ACPClient.agyEnvironment()
            if FileManager.default.fileExists(atPath: cwd) {
                proc.currentDirectoryURL = URL(fileURLWithPath: cwd)
            }
            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe
            do {
                try proc.run()
                proc.waitUntilExit()
                let ok = proc.terminationStatus == 0
                let outMsg = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                let errMsg = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                let combined = (errMsg.isEmpty ? outMsg : errMsg).trimmingCharacters(in: .whitespacesAndNewlines)
                let notFound = combined.lowercased().contains("not found")
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    if ok || notFound {
                        self.sessions.removeAll { $0.id == sid }
                        self.customTitles.removeValue(forKey: sid)
                        self.cachedMessagesBySession.removeValue(forKey: sid)
                        self.cachedPlansBySession.removeValue(forKey: sid)
                        self.queuedMessagesBySession.removeValue(forKey: sid)
                        self.runningSessionIds.remove(sid)
                        UserDefaults.standard.set(self.customTitles, forKey: "antigrav.customTitles")
                        if self.activeSessionId == sid {
                            self.createNewSession()
                        } else {
                            self.refreshSessions()
                        }
                    } else {
                        self.errorBanner = "删除会话失败：\(combined)"
                    }
                }
            } catch {
                let errDesc = error.localizedDescription
                await MainActor.run { [weak self] in
                    self?.errorBanner = "删除会话失败：\(errDesc)"
                }
            }
        }
    }

    func createNewSessionInWorkspace(_ cwd: String) {
        if cwd != workspacePath && FileManager.default.fileExists(atPath: cwd) {
            workspacePath = cwd
        }
        createNewSession()
    }

    func openTerminalForUsage() {
        let script = """
        tell application "Terminal"
            activate
            do script "/Users/callum/.local/bin/agy"
        end tell
        """
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script]
        try? proc.run()
    }

    var filteredSessions: [SessionSummary] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = sessions.filter { !ephemeralBtwSessionIds.contains($0.id) }
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.displayTitle.lowercased().contains(q)
                || $0.folderName.lowercased().contains(q)
                || $0.id.lowercased().contains(q)
        }
    }

    var workspaceName: String {
        URL(fileURLWithPath: workspacePath).lastPathComponent
    }

    var preferredColorScheme: ColorScheme? {
        switch readingTheme {
        case .system: return nil
        case .light, .warm: return .light
        case .dark: return .dark
        }
    }

    func toggleSidebar() {
        withAnimation(.easeInOut(duration: 0.2)) {
            sidebarVisible.toggle()
        }
    }

    // MARK: - /btw Ephemeral Right Side-Chat

    func toggleBtwDrawer() {
        withAnimation(.easeInOut(duration: 0.2)) {
            btwVisible.toggle()
        }
    }

    func openBtwDrawer(initialPrompt: String? = nil) {
        withAnimation(.easeInOut(duration: 0.2)) {
            btwVisible = true
        }
        if let q = initialPrompt?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty {
            sendBtwMessage(overrideText: q)
        }
    }

    func closeBtwDrawer() {
        withAnimation(.easeInOut(duration: 0.18)) {
            btwVisible = false
        }
    }

    func resetBtwSession() {
        if let sid = btwSessionId {
            if btwIsGenerating {
                client.cancelPrompt(sessionId: sid)
            }
            client.closeSession(sessionId: sid)
        }
        btwSessionId = nil
        pendingBtwPrompt = nil
        btwMessages = []
        btwIsGenerating = false
    }

    func cancelBtwGeneration() {
        guard let sid = btwSessionId else { return }
        client.cancelPrompt(sessionId: sid)
    }

    func sendBtwMessage(overrideText: String? = nil) {
        let raw = overrideText ?? btwDraft
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, isConnected else { return }
        if overrideText == nil {
            btwDraft = ""
        }
        btwMessages.append(ChatMessage(role: "user", markdown: text))
        btwMessages.append(ChatMessage(role: "assistant", modelName: activeModelDisplayName))
        btwIsGenerating = true

        if let sid = btwSessionId {
            client.sendPrompt(sessionId: sid, text: text, images: [], files: [])
        } else {
            pendingBtwPrompt = text
            client.newBtwSession(cwd: workspacePath, systemPromptAppend: buildBtwContextPrompt())
        }
    }

    private func buildBtwContextPrompt() -> String {
        var lines: [String] = [
            "You are answering an ephemeral `/btw` side question in a right-hand drawer alongside the user's main conversation.",
            "Be concise, direct, and helpful. Do not modify files unless explicitly asked.",
        ]
        let recent = messages.suffix(6)
        if !recent.isEmpty {
            lines.append("\nRead-only snapshot of the user's current main conversation (`\(activeSessionTitle)`):")
            for m in recent {
                let roleLabel = m.role == "user" ? "User" : "Assistant"
                let snippet = String(m.markdown.prefix(600))
                if !snippet.isEmpty {
                    lines.append("- \(roleLabel): \(snippet)")
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    func toggleWorkspaceGroup(_ cwd: String) {
        withAnimation(.easeInOut(duration: 0.16)) {
            if expandedWorkspaces.contains(cwd) {
                expandedWorkspaces.remove(cwd)
            } else {
                expandedWorkspaces.insert(cwd)
            }
        }
    }

    var modelOption: ConfigOption? {
        configOptions.first(where: { $0.id == "model" || $0.category == "model" })
    }

    var effortOption: ConfigOption? {
        configOptions.first(where: {
            $0.id == "reasoning_effort"
                || $0.id == "effort"
                || $0.id == "thinking_level"
                || $0.category == "thought_level"
        })
    }

    var modeConfigOption: ConfigOption? {
        configOptions.first(where: { $0.id == "mode" || $0.category == "mode" })
    }

    var contextUsageLabel: String? {
        guard contextUsed > 0 else { return nil }
        let usedK = Double(contextUsed) / 1000.0
        if contextSize > 0 {
            let sizeK = Double(contextSize) / 1000.0
            return String(format: "%.1fk / %.0fk", usedK, sizeK)
        }
        return String(format: "%.1fk", usedK)
    }

    // MARK: - Lifecycle & Actions

    func connect() {
        isConnected = false
        errorBanner = nil
        statusText = "正在启动 agy acp…"
        client.start(cwd: workspacePath)
    }

    func shutdown() {
        if let sid = activeSessionId {
            client.closeSession(sessionId: sid)
        }
        client.stop()
    }

    func refreshSessions() {
        guard isConnected else { return }
        client.listSessions(cwd: nil)
    }

    private func saveActiveSessionCache() {
        guard let sid = activeSessionId, !sid.isEmpty else { return }
        if loadingHistorySessionId != sid {
            cachedMessagesBySession[sid] = messages
        }
        cachedPlansBySession[sid] = planEntries
        queuedMessagesBySession[sid] = queuedMessages
    }

    func createNewSession() {
        guard isConnected else {
            connect()
            return
        }
        saveActiveSessionCache()
        loadingHistorySessionId = nil
        messages = []
        planEntries = []
        queuedMessages = []
        activeSessionTitle = "新对话"
        liveElapsedSeconds = 0
        contextUsed = 0
        contextSize = 0
        resetSessionUsage()
        renderTick += 1
        client.newSession(
            cwd: workspacePath,
            additionalDirectories: additionalDirectories,
            systemPromptAppend: customSystemPrompt
        )
    }

    func selectSession(_ summary: SessionSummary) {
        guard isConnected else { return }
        if summary.id == activeSessionId && !messages.isEmpty { return }
        saveActiveSessionCache()

        let targetCwd = summary.cwd.isEmpty ? workspacePath : summary.cwd
        if targetCwd != workspacePath && FileManager.default.fileExists(atPath: targetCwd) {
            workspacePath = targetCwd
        }
        activeSessionId = summary.id
        activeSessionTitle = displayTitle(for: summary)
        queuedMessages = queuedMessagesBySession[summary.id] ?? []
        planEntries = cachedPlansBySession[summary.id] ?? []
        if let start = turnStartTimesBySession[summary.id], runningSessionIds.contains(summary.id) {
            liveElapsedSeconds = Date().timeIntervalSince(start)
        } else {
            liveElapsedSeconds = 0
        }

        // If this session is currently running or already cached in memory, switch instantaneously
        // without calling session/load (which could interrupt an active background turn!)
        if runningSessionIds.contains(summary.id) || cachedMessagesBySession[summary.id] != nil {
            loadingHistorySessionId = nil
            messages = cachedMessagesBySession[summary.id] ?? []
            renderTick += 1
            return
        }

        loadingHistorySessionId = summary.id
        messages = []
        contextUsed = 0
        contextSize = 0
        resetSessionUsage()
        renderTick += 1
        client.loadSession(
            sessionId: summary.id,
            cwd: targetCwd,
            additionalDirectories: additionalDirectories
        )
    }

    func addAdditionalDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "添加附加目录"
        panel.directoryURL = URL(fileURLWithPath: workspacePath)
        if panel.runModal() == .OK, let url = panel.url {
            let path = url.path
            if path != workspacePath && !additionalDirectories.contains(path) {
                additionalDirectories.append(path)
                refreshWorkspaceFiles()
            }
        }
    }

    func removeAdditionalDirectory(_ path: String) {
        additionalDirectories.removeAll { $0 == path }
        refreshWorkspaceFiles()
    }

    func authenticate(methodId: String) {
        guard isConnected else {
            connect()
            return
        }
        client.authenticate(methodId: methodId)
    }

    func logout() {
        guard isConnected else { return }
        client.logout()
    }

    func regenerateLastTurn() {
        guard !isGenerating, let sid = activeSessionId, isConnected else { return }
        guard let lastUser = messages.last(where: { $0.role == "user" }) else { return }
        let text = lastUser.markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        dispatchPrompt(sessionId: sid, text: text, images: [], files: [])
    }

    func exportActiveSessionMarkdown() {
        guard !messages.isEmpty else { return }
        var lines: [String] = ["# \(activeSessionTitle)", ""]
        for m in messages {
            if m.role == "user" {
                lines.append("## User")
                lines.append("")
                lines.append(m.markdown)
                lines.append("")
            } else {
                let label = m.modelName ?? "Antigravity"
                lines.append("## \(label)")
                lines.append("")
                if !m.thinking.isEmpty {
                    lines.append("<details><summary>思考过程</summary>\n\n\(m.thinking)\n\n</details>")
                    lines.append("")
                }
                lines.append(m.markdown)
                lines.append("")
            }
            lines.append("---")
            lines.append("")
        }
        let content = lines.joined(separator: "\n")

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        let safeTitle = activeSessionTitle
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = "\(safeTitle.isEmpty ? "conversation" : safeTitle).md"
        if panel.runModal() == .OK, let url = panel.url {
            try? content.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func resetSessionUsage() {
        sessionInputTokens = 0
        sessionCachedTokens = 0
        sessionOutputTokens = 0
        sessionThoughtTokens = 0
        sessionTotalTokens = 0
        lastTurnTokPerSec = nil
    }

    func sendMessage() {
        // If user hit Enter while @ mention autocomplete is open, accept the selected file:
        if isAtMentionVisible {
            acceptSelectedMention()
            return
        }
        // If user hit Enter while slash autocomplete is open on an exact/filtered command without args:
        if isSlashMenuVisible {
            let list = filteredSlashCommands
            let idx = min(max(0, selectedSlashIndex), list.count - 1)
            let cmd = list[idx]
            if cmd.isLocal {
                applySlashCommand(cmd)
                return
            }
            let typed = String(draftText.dropFirst()).trimmingCharacters(in: .whitespaces)
            if typed != cmd.name {
                applySlashCommand(cmd)
                return
            }
        }

        let text = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        let imgs = attachedImages
        let files = attachedFiles
        if text.isEmpty && imgs.isEmpty && files.isEmpty {
            // Pressing Enter again while generating & a queued message exists -> send immediately!
            if isGenerating, let firstQueued = queuedMessages.first {
                sendQueuedNow(firstQueued.id)
            }
            return
        }
        // Intercept `/btw` or `/btw <question>` directly so it opens the right-side drawer without touching main session
        if text == "/btw" || text.hasPrefix("/btw ") {
            let question = String(text.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
            draftText = ""
            openBtwDrawer(initialPrompt: question.isEmpty ? nil : question)
            return
        }

        guard let sid = activeSessionId, isConnected else {
            errorBanner = "尚未连接到 agy 会话，正在尝试重新连接…"
            connect()
            return
        }

        errorBanner = nil
        draftText = ""
        attachedImages = []
        attachedFiles = []

        // Default agy CLI behavior: if AI is still generating, queue the message until the turn finishes
        if isGenerating {
            queuedMessages.append(QueuedMessage(text: text, images: imgs, files: files))
            return
        }

        dispatchPrompt(sessionId: sid, text: text, images: imgs, files: files)
    }

    func sendQueuedNow(_ id: UUID) {
        guard let idx = queuedMessages.firstIndex(where: { $0.id == id }) else { return }
        let item = queuedMessages.remove(at: idx)
        // Put at the front so once cancel finishes, it fires immediately
        queuedMessages.insert(item, at: 0)
        if isGenerating {
            cancelGeneration()
        } else {
            flushNextQueuedMessage()
        }
    }

    func recallQueuedMessage(_ id: UUID) {
        guard let idx = queuedMessages.firstIndex(where: { $0.id == id }) else { return }
        let item = queuedMessages.remove(at: idx)
        if draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            draftText = item.text
        } else {
            draftText = item.text + "\n" + draftText
        }
        attachedImages.append(contentsOf: item.images)
        attachedFiles.append(contentsOf: item.files)
    }

    func removeQueuedMessage(_ id: UUID) {
        queuedMessages.removeAll { $0.id == id }
    }

    private func flushNextQueuedMessage(for sid: String? = nil) {
        let targetSid = sid ?? activeSessionId
        guard let targetSid, !runningSessionIds.contains(targetSid), isConnected else { return }
        if targetSid == activeSessionId {
            guard !queuedMessages.isEmpty else { return }
            let next = queuedMessages.removeFirst()
            queuedMessagesBySession[targetSid] = queuedMessages
            dispatchPrompt(sessionId: targetSid, text: next.text, images: next.images, files: next.files)
        } else {
            guard var q = queuedMessagesBySession[targetSid], !q.isEmpty else { return }
            let next = q.removeFirst()
            queuedMessagesBySession[targetSid] = q
            dispatchPrompt(sessionId: targetSid, text: next.text, images: next.images, files: next.files)
        }
    }

    private func dispatchPrompt(sessionId sid: String, text: String, images imgs: [AttachedImage], files: [AttachedFile]) {
        var displayMarkdown = text
        if !files.isEmpty {
            let fileBadges = files.map { "`@\($0.name)`" }.joined(separator: " ")
            displayMarkdown = text.isEmpty ? fileBadges : "\(fileBadges)\n\n\(text)"
        }

        let userMsg = ChatMessage(
            role: "user",
            markdown: displayMarkdown,
            images: imgs.map(\.dataUrl)
        )
        let assistantPlaceholder = ChatMessage(role: "assistant", modelName: activeModelDisplayName)

        mutateMessages(for: sid, bumpRender: true) { list in
            list.append(userMsg)
            list.append(assistantPlaceholder)
        }
        cachedPlansBySession[sid] = []
        if sid == activeSessionId {
            planEntries = []
        }

        runningSessionIds.insert(sid)
        startLiveTurnTimer(for: sid)
        client.sendPrompt(sessionId: sid, text: text, images: imgs, files: files)
    }

    private func startLiveTurnTimer(for sid: String) {
        if turnStartTimesBySession[sid] == nil {
            turnStartTimesBySession[sid] = Date()
        }
        if sid == activeSessionId {
            liveElapsedSeconds = Date().timeIntervalSince(turnStartTimesBySession[sid] ?? Date())
        }
        if liveTimer == nil {
            liveTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    guard !self.runningSessionIds.isEmpty else {
                        self.liveTimer?.invalidate()
                        self.liveTimer = nil
                        self.liveElapsedSeconds = 0
                        return
                    }
                    if let active = self.activeSessionId,
                       self.runningSessionIds.contains(active),
                       let start = self.turnStartTimesBySession[active] {
                        self.liveElapsedSeconds = Date().timeIntervalSince(start)
                    } else {
                        self.liveElapsedSeconds = 0
                    }
                }
            }
        }
    }

    private func stopLiveTurnTimer(for sid: String) -> Double? {
        let elapsed = turnStartTimesBySession.removeValue(forKey: sid).map { Date().timeIntervalSince($0) }
        if runningSessionIds.isEmpty {
            liveTimer?.invalidate()
            liveTimer = nil
            liveElapsedSeconds = 0
        } else if sid == activeSessionId {
            liveElapsedSeconds = 0
        }
        return elapsed
    }

    private func mutateMessages(for sid: String, bumpRender: Bool, _ mutate: (inout [ChatMessage]) -> Void) {
        if sid == activeSessionId {
            mutate(&messages)
            cachedMessagesBySession[sid] = messages
            if bumpRender {
                renderTick += 1
            }
        } else {
            var list = cachedMessagesBySession[sid] ?? []
            mutate(&list)
            cachedMessagesBySession[sid] = list
        }
    }

    private func ensureAssistantMessage(in list: inout [ChatMessage]) {
        if list.last?.role != "assistant" {
            list.append(ChatMessage(role: "assistant", modelName: activeModelDisplayName))
        } else if let idx = list.indices.last, list[idx].modelName == nil {
            list[idx].modelName = activeModelDisplayName
        }
    }

    private func requestNotificationPermission() {
        guard Bundle.main.bundlePath.hasSuffix(".app") else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func sendCompletionNotification(sessionTitle: String, elapsed: Double?) {
        guard notificationsEnabled else { return }
        guard Bundle.main.bundlePath.hasSuffix(".app") else { return }
        // Notify when app is in background or task took >= 4s
        guard !NSApp.isActive || (elapsed ?? 0) >= 4.0 else { return }
        let content = UNMutableNotificationContent()
        content.title = "Antigrav 回复完成"
        let timeStr: String
        if let sec = elapsed, sec > 0 {
            timeStr = sec < 60
                ? String(format: "耗时 %.1fs", sec)
                : String(format: "耗时 %dm %ds", Int(sec) / 60, Int(sec) % 60)
        } else {
            timeStr = "任务已完成"
        }
        content.body = "\(sessionTitle) · \(timeStr)"
        content.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }

    private func timingKey(sessionId: String, assistantOrdinal: Int) -> String {
        "\(sessionId)#\(assistantOrdinal)"
    }

    private func restoreSavedTimingsForActiveSession() {
        guard let sid = activeSessionId else { return }
        var ordinal = 0
        for i in messages.indices where messages[i].role == "assistant" {
            let key = timingKey(sessionId: sid, assistantOrdinal: ordinal)
            if messages[i].elapsedSeconds == nil, let sec = savedTurnTimings[key] {
                messages[i].elapsedSeconds = sec
            }
            ordinal += 1
        }
    }

    func cancelGeneration() {
        guard let sid = activeSessionId else { return }
        pendingPermission = nil
        client.cancelPrompt(sessionId: sid)

        // If user already requested cancel once and ACP still hasn't replied, force-recover immediately.
        if cancelPendingSessionIds.contains(sid) {
            finalizeTurn(for: sid, usage: nil, sendNotification: false)
            return
        }

        cancelPendingSessionIds.insert(sid)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard let self,
                  self.cancelPendingSessionIds.contains(sid),
                  self.runningSessionIds.contains(sid) else { return }
            self.finalizeTurn(for: sid, usage: nil, sendNotification: false)
        }
    }

    private func finalizeTurn(for targetSid: String, usage: TurnUsage?, sendNotification: Bool) {
        let wasRunning = runningSessionIds.remove(targetSid) != nil
        cancelPendingSessionIds.remove(targetSid)
        let hadTimer = turnStartTimesBySession[targetSid] != nil
        guard wasRunning || hadTimer else { return }

        if let usage, targetSid == activeSessionId {
            sessionInputTokens += usage.inputTokens
            sessionCachedTokens += usage.cachedReadTokens
            sessionOutputTokens += usage.outputTokens
            sessionThoughtTokens += usage.thoughtTokens
            sessionTotalTokens += usage.totalTokens
        }
        let elapsed = stopLiveTurnTimer(for: targetSid)
        if targetSid == activeSessionId, let usage, let elapsed, elapsed > 0.05, usage.outputTokens > 0 {
            lastTurnTokPerSec = Double(usage.outputTokens) / elapsed
        }
        mutateMessages(for: targetSid, bumpRender: true) { list in
            if let last = list.last,
               last.role == "assistant",
               last.markdown.isEmpty,
               last.thinking.isEmpty,
               last.tools.isEmpty {
                list.removeLast()
            } else if let elapsed,
                      let lastIdx = list.indices.last,
                      list[lastIdx].role == "assistant" {
                list[lastIdx].elapsedSeconds = elapsed
                let ordinal = list.prefix(lastIdx).filter { $0.role == "assistant" }.count
                savedTurnTimings[timingKey(sessionId: targetSid, assistantOrdinal: ordinal)] = elapsed
                UserDefaults.standard.set(savedTurnTimings, forKey: "antigrav.turnTimings")
            }
        }
        if sendNotification {
            let finishedTitle = sessions.first(where: { $0.id == targetSid }).map { displayTitle(for: $0) }
                ?? (targetSid == activeSessionId ? activeSessionTitle : "对话")
            sendCompletionNotification(sessionTitle: finishedTitle, elapsed: elapsed)
        }
        refreshSessions()
        flushNextQueuedMessage(for: targetSid)
    }

    func selectConfig(configId: String, value: String, persist: Bool = true) {
        guard let sid = activeSessionId else { return }
        if let idx = configOptions.firstIndex(where: { $0.id == configId }) {
            configOptions[idx].currentValue = value
        }
        if persist {
            var dict = savedConfigValues
            dict[configId] = value
            savedConfigValues = dict
        }
        client.setConfigOption(sessionId: sid, configId: configId, value: value)
    }

    func selectMode(_ modeId: String, persist: Bool = true) {
        guard let sid = activeSessionId else { return }
        currentMode = modeId
        if persist {
            savedMode = modeId
        }
        if let opt = modeConfigOption {
            selectConfig(configId: opt.id, value: modeId, persist: persist)
        } else {
            client.setMode(sessionId: sid, modeId: modeId)
        }
    }

    private func applySavedPreferencesIfNeeded() {
        let saved = savedConfigValues
        var modelChanged = false

        // 1. Apply model first if it differs (changing model can reset thought_level on server)
        if let modelOpt = modelOption,
           let targetModel = saved[modelOpt.id],
           !targetModel.isEmpty,
           modelOpt.currentValue != targetModel,
           modelOpt.options.contains(where: { $0.value == targetModel }) {
            selectConfig(configId: modelOpt.id, value: targetModel, persist: false)
            modelChanged = true
        }

        let applyRest: @MainActor () -> Void = { [weak self] in
            guard let self else { return }
            let latestSaved = self.savedConfigValues
            for opt in self.configOptions {
                if opt.id == self.modelOption?.id { continue }
                if let val = latestSaved[opt.id],
                   !val.isEmpty,
                   opt.currentValue != val,
                   opt.options.contains(where: { $0.value == val }) {
                    self.selectConfig(configId: opt.id, value: val, persist: false)
                }
            }
            if !self.savedMode.isEmpty, self.currentMode != self.savedMode {
                if let modeOpt = self.modeConfigOption,
                   modeOpt.options.contains(where: { $0.value == self.savedMode }) {
                    self.selectMode(self.savedMode, persist: false)
                } else if self.modes.contains(where: { $0.id == self.savedMode }) {
                    self.selectMode(self.savedMode, persist: false)
                }
            }
        }

        // Apply immediately when model didn't change, and also verify after 450ms in case server pushed defaults
        if !modelChanged {
            applyRest()
        }
        let targetSessionId = activeSessionId
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard let self, self.activeSessionId == targetSessionId else { return }
            applyRest()
        }
    }

    func answerPermission(_ optionId: String?) {
        guard let req = pendingPermission else { return }
        pendingPermission = nil
        client.answerPermission(rpcId: req.rpcId, optionId: optionId)
    }

    func chooseWorkspace() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "选择工作区"
        panel.directoryURL = URL(fileURLWithPath: workspacePath)
        if panel.runModal() == .OK, let url = panel.url {
            workspacePath = url.path
            connect()
        }
    }

    func pickFilesFromPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = "添加文件"
        if panel.runModal() == .OK {
            attachURLs(panel.urls)
        }
    }

    @discardableResult
    func attachURLs(_ urls: [URL]) -> Bool {
        var added = false
        for url in urls where url.isFileURL {
            if attachImage(from: url) {
                added = true
            } else {
                if !attachedFiles.contains(where: { $0.path == url.path }) {
                    attachedFiles.append(AttachedFile(url: url))
                }
                added = true
            }
        }
        return added
    }

    func removeAttachedFile(_ id: UUID) {
        attachedFiles.removeAll { $0.id == id }
    }

    @discardableResult
    func pasteImageFromClipboard() -> Bool {
        let pb = NSPasteboard.general
        if let img = NSImage(pasteboard: pb),
           let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            attachedImages.append(AttachedImage(mimeType: "image/png", data: png))
            return true
        }
        if let urls = pb.readObjects(forClasses: [NSURL.self]) as? [URL] {
            var added = false
            for url in urls where url.isFileURL {
                if attachImage(from: url) { added = true }
            }
            return added
        }
        return false
    }

    @discardableResult
    func attachImageData(_ data: Data, mimeType: String = "image/png") -> Bool {
        guard !data.isEmpty else { return false }
        attachedImages.append(AttachedImage(mimeType: mimeType, data: data))
        return true
    }

    @discardableResult
    func attachNSImage(_ img: NSImage) -> Bool {
        guard let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:])
        else { return false }
        attachedImages.append(AttachedImage(mimeType: "image/png", data: png))
        return true
    }

    @discardableResult
    func attachImages(from urls: [URL]) -> Bool {
        var added = false
        for url in urls where url.isFileURL {
            if attachImage(from: url) { added = true }
        }
        return added
    }

    @discardableResult
    func attachImage(from url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        let directMimeMap = [
            "png": "image/png",
            "jpg": "image/jpeg",
            "jpeg": "image/jpeg",
            "webp": "image/webp",
            "gif": "image/gif",
            "bmp": "image/bmp",
        ]
        if let mime = directMimeMap[ext], let data = try? Data(contentsOf: url) {
            attachedImages.append(AttachedImage(mimeType: mime, data: data))
            return true
        }
        // Convert HEIC / TIFF / other NSImage-readable screenshots to PNG
        let convertibleExts: Set<String> = ["heic", "heif", "tif", "tiff", "icns"]
        if convertibleExts.contains(ext),
           let img = NSImage(contentsOf: url),
           let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            attachedImages.append(AttachedImage(mimeType: "image/png", data: png))
            return true
        }
        return false
    }

    func removeAttachedImage(_ id: UUID) {
        attachedImages.removeAll { $0.id == id }
    }

    // MARK: - ACP Event Handling

    private func handleEvent(_ event: ACPEvent) {
        switch event {
        case .initialized(let name, let version, let methods):
            isConnected = true
            authMethods = methods
            statusText = version.isEmpty ? name : "\(name) \(version)"
            refreshSessions()
            client.newSession(
                cwd: workspacePath,
                additionalDirectories: additionalDirectories,
                systemPromptAppend: customSystemPrompt
            )

        case .authSucceeded(let methodId):
            errorBanner = nil
            statusText = "已登录 (\(methodId))"
            refreshSessions()

        case .loggedOut:
            accountTier = ""
            statusText = "已退出登录"

        case .sessionReady(let sid, let opts, let availableModes, let mode, let tier, let isLoad):
            activeSessionId = sid
            if !opts.isEmpty { configOptions = opts }
            if !availableModes.isEmpty { modes = availableModes }
            if let mode { currentMode = mode }
            if let tier, !tier.isEmpty { accountTier = tier }
            if loadingHistorySessionId == sid {
                loadingHistorySessionId = nil
            }
            // Restore saved model / effort / mode for both new and loaded sessions
            applySavedPreferencesIfNeeded()
            if isLoad {
                restoreSavedTimingsForActiveSession()
                cachedMessagesBySession[sid] = messages
            } else {
                cachedMessagesBySession[sid] = []
            }
            renderTick += 1
            if !isLoad {
                refreshSessions()
            }

        case .btwSessionReady(let sid):
            btwSessionId = sid
            ephemeralBtwSessionIds.insert(sid)
            if let pending = pendingBtwPrompt {
                pendingBtwPrompt = nil
                client.sendPrompt(sessionId: sid, text: pending, images: [], files: [])
            }

        case .sessionsListed(let list):
            sessions = list.sorted {
                ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast)
            }

        case .availableCommandsUpdated(let cmds):
            availableCommands = cmds

        case .planUpdated(let sid, let entries):
            let targetSid = sid.isEmpty ? (activeSessionId ?? "") : sid
            guard !targetSid.isEmpty else { return }
            cachedPlansBySession[targetSid] = entries
            if targetSid == activeSessionId {
                planEntries = entries
            }

        case .userMessageChunk(let sid, let text, let images):
            let targetSid = sid.isEmpty ? (activeSessionId ?? "") : sid
            guard !targetSid.isEmpty else { return }
            if loadingHistorySessionId == targetSid {
                mutateMessages(for: targetSid, bumpRender: false) { list in
                    if let last = list.last, last.role == "user" {
                        list[list.count - 1].markdown += text
                        list[list.count - 1].images.append(contentsOf: images)
                    } else {
                        list.append(ChatMessage(role: "user", markdown: text, images: images))
                    }
                }
            }

        case .agentMessageChunk(let sid, let text, let images):
            if let btwSid = btwSessionId, sid == btwSid {
                if btwMessages.last?.role != "assistant" {
                    btwMessages.append(ChatMessage(role: "assistant", modelName: activeModelDisplayName))
                }
                btwMessages[btwMessages.count - 1].markdown += text
                return
            }
            let targetSid = sid.isEmpty ? (activeSessionId ?? "") : sid
            guard !targetSid.isEmpty else { return }
            let isHist = loadingHistorySessionId == targetSid
            if !isHist {
                runningSessionIds.insert(targetSid)
                startLiveTurnTimer(for: targetSid)
            }
            mutateMessages(for: targetSid, bumpRender: !isHist) { list in
                ensureAssistantMessage(in: &list)
                list[list.count - 1].markdown += text
                if !images.isEmpty {
                    list[list.count - 1].images.append(contentsOf: images)
                }
            }

        case .agentThoughtChunk(let sid, let text):
            if let btwSid = btwSessionId, sid == btwSid { return }
            let targetSid = sid.isEmpty ? (activeSessionId ?? "") : sid
            guard !targetSid.isEmpty else { return }
            let isHist = loadingHistorySessionId == targetSid
            if !isHist {
                runningSessionIds.insert(targetSid)
                startLiveTurnTimer(for: targetSid)
            }
            mutateMessages(for: targetSid, bumpRender: !isHist) { list in
                ensureAssistantMessage(in: &list)
                list[list.count - 1].thinking += text
            }

        case .toolCall(let sid, let tool):
            let targetSid = sid.isEmpty ? (activeSessionId ?? "") : sid
            guard !targetSid.isEmpty else { return }
            let isHist = loadingHistorySessionId == targetSid
            mutateMessages(for: targetSid, bumpRender: !isHist) { list in
                ensureAssistantMessage(in: &list)
                var tools = list[list.count - 1].tools
                if let idx = tools.firstIndex(where: { $0.id == tool.id }) {
                    tools[idx] = tool
                } else {
                    tools.append(tool)
                }
                list[list.count - 1].tools = tools
            }

        case .toolCallUpdate(let sid, let callId, let title, let status, let inputPreview, let output, let diffs, let locations):
            let targetSid = sid.isEmpty ? (activeSessionId ?? "") : sid
            guard !targetSid.isEmpty else { return }
            let isHist = loadingHistorySessionId == targetSid
            mutateMessages(for: targetSid, bumpRender: !isHist) { list in
                ensureAssistantMessage(in: &list)
                var tools = list[list.count - 1].tools
                if let idx = tools.firstIndex(where: { $0.id == callId }) {
                    if let title, !title.isEmpty { tools[idx].title = title }
                    if let status, !status.isEmpty { tools[idx].status = status }
                    if let inputPreview, !inputPreview.isEmpty { tools[idx].inputPreview = inputPreview }
                    if let output, !output.isEmpty { tools[idx].output = output }
                    if !diffs.isEmpty { tools[idx].diffs = diffs }
                    if !locations.isEmpty { tools[idx].locations = locations }
                    list[list.count - 1].tools = tools
                }
            }

        case .configUpdated(let opts):
            configOptions = opts
            if let modeOpt = modeConfigOption {
                currentMode = modeOpt.currentValue
            }

        case .currentModeUpdated(let mode):
            currentMode = mode

        case .sessionTitleUpdated(let sid, let title):
            if sid == activeSessionId {
                activeSessionTitle = title
            }
            refreshSessions()

        case .usageUpdated(let used, let size):
            contextUsed = used
            contextSize = size

        case .promptFinished(let sid, _, let usage):
            if let btwSid = btwSessionId, sid == btwSid {
                btwIsGenerating = false
                if let last = btwMessages.last, last.role == "assistant", last.markdown.isEmpty {
                    btwMessages.removeLast()
                }
                return
            }
            let targetSid = sid.isEmpty ? (activeSessionId ?? "") : sid
            finalizeTurn(for: targetSid, usage: usage, sendNotification: true)

        case .permissionRequested(let req):
            pendingPermission = req

        case .error(let msg):
            errorBanner = msg

        case .disconnected(let reason):
            isConnected = false
            runningSessionIds.removeAll()
            liveTimer?.invalidate()
            liveTimer = nil
            liveElapsedSeconds = 0
            statusText = "已断开"
            errorBanner = reason
        }
    }

    var activeModelDisplayName: String {
        guard let opt = modelOption else { return "Antigravity" }
        let base = opt.currentLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else { return "Antigravity" }
        if let eff = effortOption {
            let effLabel = eff.currentLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            if !effLabel.isEmpty && !base.lowercased().contains(effLabel.lowercased()) {
                return "\(base) (\(effLabel))"
            }
        }
        return base
    }

    private func ensureAssistantMessage() {
        if messages.last?.role != "assistant" {
            messages.append(ChatMessage(role: "assistant", modelName: activeModelDisplayName))
        } else if let idx = messages.indices.last, messages[idx].modelName == nil {
            messages[idx].modelName = activeModelDisplayName
        }
    }
}
