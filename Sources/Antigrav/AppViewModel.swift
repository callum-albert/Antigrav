import AppKit
import Foundation
import SwiftUI
import UserNotifications

@MainActor
final class AppViewModel: ObservableObject {
    @Published var workspacePath: String {
        didSet { UserDefaults.standard.set(workspacePath, forKey: "antigrav.workspace") }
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

    @Published var sessions: [SessionSummary] = []
    @Published var searchQuery: String = ""
    @Published var collapsedWorkspaces: Set<String> = []
    @Published var sidebarVisible: Bool = true
    @Published var sidebarWidth: CGFloat {
        didSet { UserDefaults.standard.set(Double(sidebarWidth), forKey: "antigrav.sidebarWidth") }
    }

    @Published var activeSessionId: String?
    @Published var activeSessionTitle: String = "新对话"
    @Published var messages: [ChatMessage] = []
    @Published var renderTick: Int = 0
    @Published var isGenerating: Bool = false
    @Published var liveElapsedSeconds: Double = 0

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
    @Published var showUsagePopover: Bool = false

    @Published var availableCommands: [SlashCommandInfo] = []
    @Published var selectedSlashIndex: Int = 0

    @Published var draftText: String = "" {
        didSet { selectedSlashIndex = 0 }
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
    private var isLoadingHistory: Bool = false
    private var turnStartTime: Date?
    private var keyMonitor: Any?

    init() {
        let savedWs = UserDefaults.standard.string(forKey: "antigrav.workspace")
        if let savedWs, FileManager.default.fileExists(atPath: savedWs) {
            self.workspacePath = savedWs
        } else {
            self.workspacePath = FileManager.default.homeDirectoryForCurrentUser.path
        }

        let savedTheme = UserDefaults.standard.string(forKey: "antigrav.theme") ?? ReadingTheme.system.rawValue
        self.readingTheme = ReadingTheme(rawValue: savedTheme) ?? .system

        let savedFont = UserDefaults.standard.integer(forKey: "antigrav.fontSize")
        self.fontSize = (12...24).contains(savedFont) ? savedFont : 15

        let savedSidebarW = UserDefaults.standard.double(forKey: "antigrav.sidebarWidth")
        self.sidebarWidth = (200...440).contains(savedSidebarW) ? CGFloat(savedSidebarW) : 260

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

            // Esc closes image preview lightbox if open
            if self.previewImage != nil && event.keyCode == 53 && mods.isEmpty {
                Task { @MainActor [weak self] in
                    self?.previewImage = nil
                }
                return nil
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

    var allSlashCommands: [SlashCommandInfo] {
        let localCmds = [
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

        // Pin the workspace group containing the active session (or current workspace) to the top
        groups.sort { a, b in
            if a.containsActive != b.containsActive { return a.containsActive }
            let aCurrent = a.cwd == workspacePath
            let bCurrent = b.cwd == workspacePath
            if aCurrent != bCurrent { return aCurrent }
            let aTime = a.sessions.first?.updatedAt ?? .distantPast
            let bTime = b.sessions.first?.updatedAt ?? .distantPast
            return aTime > bTime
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
        Task.detached(priority: .userInitiated) { [weak self] in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: agyPath)
            proc.arguments = ["conversations", "clean", "--yes", sid]
            let errPipe = Pipe()
            proc.standardError = errPipe
            do {
                try proc.run()
                proc.waitUntilExit()
                let ok = proc.terminationStatus == 0
                let errMsg = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                await MainActor.run {
                    guard let self else { return }
                    if ok {
                        self.sessions.removeAll { $0.id == sid }
                        self.customTitles.removeValue(forKey: sid)
                        UserDefaults.standard.set(self.customTitles, forKey: "antigrav.customTitles")
                        if self.activeSessionId == sid {
                            self.createNewSession()
                        } else {
                            self.refreshSessions()
                        }
                    } else {
                        self.errorBanner = "删除会话失败：\(errMsg.trimmingCharacters(in: .whitespacesAndNewlines))"
                    }
                }
            } catch {
                await MainActor.run {
                    self?.errorBanner = "删除会话失败：\(error.localizedDescription)"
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
        let base = sessions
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

    func toggleWorkspaceGroup(_ cwd: String) {
        withAnimation(.easeInOut(duration: 0.16)) {
            if collapsedWorkspaces.contains(cwd) {
                collapsedWorkspaces.remove(cwd)
            } else {
                collapsedWorkspaces.insert(cwd)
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
        client.stop()
    }

    func refreshSessions() {
        guard isConnected else { return }
        client.listSessions(cwd: nil)
    }

    func createNewSession() {
        guard isConnected else {
            connect()
            return
        }
        isLoadingHistory = false
        isGenerating = false
        messages = []
        activeSessionTitle = "新对话"
        contextUsed = 0
        contextSize = 0
        resetSessionUsage()
        renderTick += 1
        client.newSession(cwd: workspacePath)
    }

    func selectSession(_ summary: SessionSummary) {
        guard isConnected else { return }
        if summary.id == activeSessionId && !messages.isEmpty { return }
        isLoadingHistory = true
        isGenerating = false
        messages = []
        activeSessionId = summary.id
        activeSessionTitle = displayTitle(for: summary)
        contextUsed = 0
        contextSize = 0
        resetSessionUsage()
        renderTick += 1
        let targetCwd = summary.cwd.isEmpty ? workspacePath : summary.cwd
        client.loadSession(sessionId: summary.id, cwd: targetCwd)
    }

    private func resetSessionUsage() {
        sessionInputTokens = 0
        sessionCachedTokens = 0
        sessionOutputTokens = 0
        sessionThoughtTokens = 0
        sessionTotalTokens = 0
    }

    func sendMessage() {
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
        guard !text.isEmpty || !imgs.isEmpty || !files.isEmpty else { return }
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

    private func flushNextQueuedMessage() {
        guard !isGenerating, !queuedMessages.isEmpty, let sid = activeSessionId, isConnected else { return }
        let next = queuedMessages.removeFirst()
        dispatchPrompt(sessionId: sid, text: next.text, images: next.images, files: next.files)
    }

    private func dispatchPrompt(sessionId sid: String, text: String, images imgs: [AttachedImage], files: [AttachedFile]) {
        var finalText = text
        if !files.isEmpty {
            let fileLines = files.map { "- \($0.path)" }.joined(separator: "\n")
            let prefix = "请参考以下本地文件：\n\(fileLines)"
            finalText = text.isEmpty ? prefix : "\(prefix)\n\n\(text)"
        }

        // Optimistically append user message + placeholder assistant bubble
        messages.append(
            ChatMessage(
                role: "user",
                markdown: finalText,
                images: imgs.map(\.dataUrl)
            )
        )
        messages.append(ChatMessage(role: "assistant", modelName: activeModelDisplayName))
        startLiveTurnTimer()
        isGenerating = true
        renderTick += 1

        client.sendPrompt(sessionId: sid, text: finalText, images: imgs)
    }

    private func startLiveTurnTimer() {
        turnStartTime = Date()
        liveElapsedSeconds = 0
        liveTimer?.invalidate()
        liveTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isGenerating, let start = self.turnStartTime else { return }
                let sec = Date().timeIntervalSince(start)
                self.liveElapsedSeconds = sec
                if let lastIdx = self.messages.indices.last, self.messages[lastIdx].role == "assistant" {
                    self.messages[lastIdx].elapsedSeconds = sec
                    self.renderTick += 1
                }
            }
        }
    }

    private func stopLiveTurnTimer() -> Double? {
        liveTimer?.invalidate()
        liveTimer = nil
        let elapsed = turnStartTime.map { Date().timeIntervalSince($0) }
        turnStartTime = nil
        liveElapsedSeconds = 0
        return elapsed
    }

    private func requestNotificationPermission() {
        guard Bundle.main.bundlePath.hasSuffix(".app") else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func sendCompletionNotification(elapsed: Double?) {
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
        content.body = "\(activeSessionTitle) · \(timeStr)"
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
        client.cancelPrompt(sessionId: sid)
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
        case .initialized(let name, let version):
            isConnected = true
            statusText = version.isEmpty ? name : "\(name) \(version)"
            refreshSessions()
            client.newSession(cwd: workspacePath)

        case .sessionReady(let sid, let opts, let availableModes, let mode, let tier, let isLoad):
            activeSessionId = sid
            if !opts.isEmpty { configOptions = opts }
            if !availableModes.isEmpty { modes = availableModes }
            if let mode { currentMode = mode }
            if let tier, !tier.isEmpty { accountTier = tier }
            isLoadingHistory = false
            // Restore saved model / effort / mode for both new and loaded sessions
            applySavedPreferencesIfNeeded()
            if isLoad {
                restoreSavedTimingsForActiveSession()
            }
            renderTick += 1
            if !isLoad {
                refreshSessions()
            }

        case .sessionsListed(let list):
            sessions = list.sorted {
                ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast)
            }

        case .availableCommandsUpdated(let cmds):
            availableCommands = cmds

        case .userMessageChunk(let sid, let text, let images):
            guard sid.isEmpty || sid == activeSessionId else { return }
            if isLoadingHistory {
                if let last = messages.last, last.role == "user" {
                    messages[messages.count - 1].markdown += text
                    messages[messages.count - 1].images.append(contentsOf: images)
                } else {
                    messages.append(ChatMessage(role: "user", markdown: text, images: images))
                }
                renderTick += 1
            }

        case .agentMessageChunk(let sid, let text):
            guard sid.isEmpty || sid == activeSessionId else { return }
            if !isLoadingHistory && turnStartTime == nil {
                startLiveTurnTimer()
            }
            ensureAssistantMessage()
            messages[messages.count - 1].markdown += text
            renderTick += 1

        case .agentThoughtChunk(let sid, let text):
            guard sid.isEmpty || sid == activeSessionId else { return }
            if !isLoadingHistory && turnStartTime == nil {
                startLiveTurnTimer()
            }
            ensureAssistantMessage()
            messages[messages.count - 1].thinking += text
            renderTick += 1

        case .toolCall(let sid, let tool):
            guard sid.isEmpty || sid == activeSessionId else { return }
            ensureAssistantMessage()
            var tools = messages[messages.count - 1].tools
            if let idx = tools.firstIndex(where: { $0.id == tool.id }) {
                tools[idx] = tool
            } else {
                tools.append(tool)
            }
            messages[messages.count - 1].tools = tools
            renderTick += 1

        case .toolCallUpdate(let sid, let callId, let title, let status, let output):
            guard sid.isEmpty || sid == activeSessionId else { return }
            ensureAssistantMessage()
            var tools = messages[messages.count - 1].tools
            if let idx = tools.firstIndex(where: { $0.id == callId }) {
                if let title { tools[idx].title = title }
                if let status { tools[idx].status = status }
                if let output, !output.isEmpty { tools[idx].output = output }
                messages[messages.count - 1].tools = tools
                renderTick += 1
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

        case .promptFinished(_, let usage):
            isGenerating = false
            if let usage {
                sessionInputTokens += usage.inputTokens
                sessionCachedTokens += usage.cachedReadTokens
                sessionOutputTokens += usage.outputTokens
                sessionThoughtTokens += usage.thoughtTokens
                sessionTotalTokens += usage.totalTokens
            }
            let elapsed = stopLiveTurnTimer()
            // Remove empty assistant placeholder if cancelled before output
            if let last = messages.last,
               last.role == "assistant",
               last.markdown.isEmpty,
               last.thinking.isEmpty,
               last.tools.isEmpty {
                messages.removeLast()
            } else if let elapsed,
                      let lastIdx = messages.indices.last,
                      messages[lastIdx].role == "assistant" {
                messages[lastIdx].elapsedSeconds = elapsed
                if let sid = activeSessionId {
                    let ordinal = messages.prefix(lastIdx).filter { $0.role == "assistant" }.count
                    savedTurnTimings[timingKey(sessionId: sid, assistantOrdinal: ordinal)] = elapsed
                    UserDefaults.standard.set(savedTurnTimings, forKey: "antigrav.turnTimings")
                }
            }
            sendCompletionNotification(elapsed: elapsed)
            renderTick += 1
            refreshSessions()
            flushNextQueuedMessage()

        case .permissionRequested(let req):
            pendingPermission = req

        case .error(let msg):
            errorBanner = msg

        case .disconnected(let reason):
            isConnected = false
            isGenerating = false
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
