import Foundation

enum ACPEvent {
    case initialized(agentName: String, agentVersion: String, authMethods: [AuthMethodInfo])
    case sessionReady(
        sessionId: String,
        configOptions: [ConfigOption],
        modes: [ModeInfo],
        currentMode: String?,
        tier: String?,
        isLoad: Bool
    )
    case btwSessionReady(sessionId: String)
    case sessionsListed([SessionSummary])
    case availableCommandsUpdated([SlashCommandInfo])
    case planUpdated(sessionId: String, entries: [PlanEntry])
    case userMessageChunk(sessionId: String, text: String, images: [String])
    case agentMessageChunk(sessionId: String, text: String, images: [String])
    case agentThoughtChunk(sessionId: String, text: String)
    case toolCall(sessionId: String, tool: ToolActivity)
    case toolCallUpdate(
        sessionId: String,
        callId: String,
        title: String?,
        status: String?,
        inputPreview: String?,
        output: String?,
        diffs: [ToolDiff],
        locations: [ToolLocation]
    )
    case configUpdated([ConfigOption])
    case currentModeUpdated(String)
    case sessionTitleUpdated(sessionId: String, title: String)
    case usageUpdated(used: Int, size: Int)
    case promptFinished(sessionId: String, stopReason: String, usage: TurnUsage?)
    case permissionRequested(PendingPermission)
    case authSucceeded(String)
    case loggedOut
    case error(String)
    case disconnected(String)
}

final class ACPClient {
    private enum PendingKind {
        case initialize
        case authenticate(String)
        case logout
        case newSession
        case newBtwSession
        case loadSession(String)
        case closeSession
        case listSessions
        case prompt(String)
        case setConfigOption
        case setMode
    }

    private let stateQueue = DispatchQueue(label: "com.antigrav.acp.state")
    private let readQueue = DispatchQueue(label: "com.antigrav.acp.read")
    private let writeQueue = DispatchQueue(label: "com.antigrav.acp.write")

    private var process: Process?
    private var stdinPipe: Pipe?
    private var stdoutPipe: Pipe?
    private var stderrPipe: Pipe?
    private var stdinHandle: FileHandle?
    private var nextId: Int = 1
    private var generation: Int = 0
    private var pending: [Int: PendingKind] = [:]
    private var stderrTail: [String] = []

    var onEvent: ((ACPEvent) -> Void)?

    static func resolveAgyPath() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.local/bin/agy",
            "/opt/homebrew/bin/agy",
            "/usr/local/bin/agy",
            "/usr/bin/agy",
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    static func agyEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extraPath = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        env["PATH"] = extraPath + ":" + (env["PATH"] ?? "")
        return env
    }

    func start(cwd: String) {
        stop()

        guard let agyPath = Self.resolveAgyPath() else {
            emit(.disconnected("未找到 agy 可执行文件（已检查 ~/.local/bin/agy 等路径）"))
            return
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: agyPath)
        proc.arguments = ["acp"]
        if FileManager.default.fileExists(atPath: cwd) {
            proc.currentDirectoryURL = URL(fileURLWithPath: cwd)
        }
        proc.environment = Self.agyEnvironment()

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardInput = stdinPipe
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe

        self.process = proc
        self.stdinPipe = stdinPipe
        self.stdoutPipe = stdoutPipe
        self.stderrPipe = stderrPipe
        self.stdinHandle = stdinPipe.fileHandleForWriting
        self.generation += 1
        let currentGen = self.generation
        self.stateQueue.async { [weak self] in
            self?.stderrTail = []
            self?.pending.removeAll()
        }

        do {
            try proc.run()
        } catch {
            emit(.disconnected("启动 agy acp 失败：\(error.localizedDescription)"))
            return
        }

        // Read stderr for diagnostics
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let handle = stderrPipe.fileHandleForReading
            var buf = Data()
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                buf.append(chunk)
                while let nl = buf.firstIndex(of: 0x0A) {
                    let lineData = buf.subdata(in: buf.startIndex..<nl)
                    buf.removeSubrange(buf.startIndex...nl)
                    if let line = String(data: lineData, encoding: .utf8), !line.isEmpty {
                        self?.stateQueue.async {
                            guard let self else { return }
                            if self.stderrTail.count >= 15 { self.stderrTail.removeFirst() }
                            self.stderrTail.append(line)
                        }
                    }
                }
            }
        }

        // Read stdout JSON-RPC lines on dedicated readQueue (NEVER blocks stateQueue!)
        readQueue.async { [weak self] in
            let handle = stdoutPipe.fileHandleForReading
            var buffer = Data()
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let nl = buffer.firstIndex(of: 0x0A) {
                    let lineData = buffer.subdata(in: buffer.startIndex..<nl)
                    buffer.removeSubrange(buffer.startIndex...nl)
                    guard let self else { return }
                    self.stateQueue.async {
                        guard self.generation == currentGen else { return }
                        self.handleLine(lineData)
                    }
                }
            }
            guard let self else { return }
            self.stateQueue.async {
                guard self.generation == currentGen else { return }
                let tail = self.stderrTail.suffix(3).joined(separator: " | ")
                let msg = tail.isEmpty ? "agy acp 进程已退出" : "agy acp 进程已退出：\(tail)"
                self.emit(.disconnected(msg))
            }
        }

        // Send initialize handshake
        sendRequest(
            method: "initialize",
            params: [
                "protocolVersion": 1,
                "clientCapabilities": [
                    "fs": [
                        "readTextFile": true,
                        "writeTextFile": true,
                    ],
                    "terminal": false,
                ],
                "clientInfo": [
                    "name": "Antigrav",
                    "version": UpdateManager.currentVersion,
                ],
            ],
            kind: .initialize
        )
    }

    func stop() {
        generation += 1
        if let proc = process, proc.isRunning {
            proc.terminate()
        }
        process = nil
        try? stdinHandle?.close()
        stdinHandle = nil
        stdinPipe = nil
        stdoutPipe = nil
        stderrPipe = nil
        stateQueue.async { [weak self] in
            self?.pending.removeAll()
        }
    }

    func newSession(cwd: String, additionalDirectories: [String] = [], systemPromptAppend: String = "") {
        var params: [String: Any] = ["cwd": cwd, "mcpServers": []]
        if !additionalDirectories.isEmpty {
            params["additionalDirectories"] = additionalDirectories
        }
        let trimmedPrompt = systemPromptAppend.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedPrompt.isEmpty {
            params["_meta"] = [
                "antigravity": [
                    "systemPrompt": ["append": trimmedPrompt]
                ]
            ]
        }
        sendRequest(
            method: "session/new",
            params: params,
            kind: .newSession
        )
    }

    func newBtwSession(cwd: String, systemPromptAppend: String) {
        var params: [String: Any] = ["cwd": cwd, "mcpServers": []]
        let trimmed = systemPromptAppend.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            params["_meta"] = [
                "antigravity": [
                    "systemPrompt": ["append": trimmed]
                ]
            ]
        }
        sendRequest(
            method: "session/new",
            params: params,
            kind: .newBtwSession
        )
    }

    func loadSession(sessionId: String, cwd: String, additionalDirectories: [String] = []) {
        var params: [String: Any] = ["sessionId": sessionId, "cwd": cwd, "mcpServers": []]
        if !additionalDirectories.isEmpty {
            params["additionalDirectories"] = additionalDirectories
        }
        sendRequest(
            method: "session/load",
            params: params,
            kind: .loadSession(sessionId)
        )
    }

    func closeSession(sessionId: String) {
        sendRequest(
            method: "session/close",
            params: ["sessionId": sessionId],
            kind: .closeSession
        )
    }

    func authenticate(methodId: String) {
        sendRequest(
            method: "authenticate",
            params: ["methodId": methodId],
            kind: .authenticate(methodId)
        )
    }

    func logout() {
        sendRequest(
            method: "auth/logout",
            params: [:],
            kind: .logout
        )
    }

    func listSessions(cwd: String?) {
        var params: [String: Any] = [:]
        if let cwd, !cwd.isEmpty {
            params["cwd"] = cwd
        }
        sendRequest(method: "session/list", params: params, kind: .listSessions)
    }

    func sendPrompt(sessionId: String, text: String, images: [AttachedImage], files: [AttachedFile] = []) {
        var blocks: [[String: Any]] = []
        for img in images {
            blocks.append([
                "type": "image",
                "mimeType": img.mimeType,
                "data": img.base64,
            ])
        }
        // Use ACP embeddedContext (`resource` for small UTF-8 text files, `resource_link` otherwise)
        for file in files {
            let uri = file.url.absoluteString
            if let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
               let size = attrs[.size] as? NSNumber,
               size.intValue <= 256_000,
               let content = try? String(contentsOf: file.url, encoding: .utf8) {
                blocks.append([
                    "type": "resource",
                    "resource": [
                        "uri": uri,
                        "text": content,
                    ],
                ])
            } else {
                blocks.append([
                    "type": "resource_link",
                    "uri": uri,
                    "name": file.name,
                ])
            }
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty || blocks.isEmpty {
            blocks.append(["type": "text", "text": text])
        }
        sendRequest(
            method: "session/prompt",
            params: ["sessionId": sessionId, "prompt": blocks],
            kind: .prompt(sessionId)
        )
    }

    func cancelPrompt(sessionId: String) {
        sendNotification(method: "session/cancel", params: ["sessionId": sessionId])
    }

    func setConfigOption(sessionId: String, configId: String, value: String) {
        sendRequest(
            method: "session/set_config_option",
            params: ["sessionId": sessionId, "configId": configId, "value": value],
            kind: .setConfigOption
        )
    }

    func setMode(sessionId: String, modeId: String) {
        sendRequest(
            method: "session/set_mode",
            params: ["sessionId": sessionId, "modeId": modeId],
            kind: .setMode
        )
    }

    func answerPermission(rpcId: Any, optionId: String?) {
        let outcome: [String: Any]
        if let optionId {
            outcome = ["outcome": "selected", "optionId": optionId]
        } else {
            outcome = ["outcome": "cancelled"]
        }
        sendRaw([
            "jsonrpc": "2.0",
            "id": rpcId,
            "result": ["outcome": outcome],
        ])
    }

    // MARK: - Transport

    private func sendRequest(method: String, params: [String: Any], kind: PendingKind) {
        stateQueue.async { [weak self] in
            guard let self else { return }
            let id = self.nextId
            self.nextId += 1
            self.pending[id] = kind
            self.sendRaw([
                "jsonrpc": "2.0",
                "id": id,
                "method": method,
                "params": params,
            ])
        }
    }

    private func sendNotification(method: String, params: [String: Any]) {
        sendRaw([
            "jsonrpc": "2.0",
            "method": method,
            "params": params,
        ])
    }

    private func sendRaw(_ obj: [String: Any]) {
        writeQueue.async { [weak self] in
            guard let handle = self?.stdinHandle else { return }
            guard var data = try? JSONSerialization.data(withJSONObject: obj) else { return }
            data.append(0x0A)
            do {
                try handle.write(contentsOf: data)
            } catch {
                self?.emit(.error("写入 ACP 管道失败：\(error.localizedDescription)"))
            }
        }
    }

    private func emit(_ event: ACPEvent) {
        DispatchQueue.main.async { [weak self] in
            self?.onEvent?(event)
        }
    }

    // MARK: - Incoming Parsing

    private func handleLine(_ data: Data) {
        guard !data.isEmpty,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return }

        let method = obj["method"] as? String
        let id = obj["id"]

        if let method, id == nil {
            if method == "session/update",
               let params = obj["params"] as? [String: Any] {
                handleSessionUpdate(params)
            }
            return
        }

        if let method, let reqId = id {
            let params = obj["params"] as? [String: Any] ?? [:]
            handleServerRequest(method: method, rpcId: reqId, params: params)
            return
        }

        if method == nil, let numId = id as? Int {
            guard let kind = pending.removeValue(forKey: numId) else { return }
            if let err = obj["error"] as? [String: Any] {
                let msg = (err["message"] as? String) ?? "未知 RPC 错误"
                emit(.error(msg))
                if case .prompt(let sid) = kind {
                    emit(.promptFinished(sessionId: sid, stopReason: "error", usage: nil))
                }
                return
            }
            let result = obj["result"] as? [String: Any] ?? [:]
            handleResponse(kind: kind, result: result)
        }
    }

    private func handleResponse(kind: PendingKind, result: [String: Any]) {
        switch kind {
        case .initialize:
            let info = result["agentInfo"] as? [String: Any] ?? [:]
            let name = (info["name"] as? String) ?? "Antigravity"
            let version = (info["version"] as? String) ?? ""
            let rawAuth = result["authMethods"] as? [[String: Any]] ?? []
            let authMethods: [AuthMethodInfo] = rawAuth.compactMap { m in
                guard let id = m["id"] as? String else { return nil }
                return AuthMethodInfo(
                    id: id,
                    name: (m["name"] as? String) ?? id,
                    description: (m["description"] as? String) ?? ""
                )
            }
            emit(.initialized(agentName: name, agentVersion: version, authMethods: authMethods))

        case .authenticate(let methodId):
            emit(.authSucceeded(methodId))

        case .logout:
            emit(.loggedOut)

        case .closeSession:
            break

        case .newSession:
            let sid = (result["sessionId"] as? String) ?? ""
            emitSessionReady(sessionId: sid, result: result, isLoad: false)

        case .newBtwSession:
            let sid = (result["sessionId"] as? String) ?? ""
            if !sid.isEmpty {
                emit(.btwSessionReady(sessionId: sid))
            }

        case .loadSession(let sid):
            emitSessionReady(sessionId: sid, result: result, isLoad: true)

        case .listSessions:
            let arr = result["sessions"] as? [[String: Any]] ?? []
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let isoBasic = ISO8601DateFormatter()

            let summaries: [SessionSummary] = arr.compactMap { s in
                guard let sid = (s["sessionId"] as? String) ?? (s["id"] as? String) else {
                    return nil
                }
                let rawCwd = (s["cwd"] as? String)
                    ?? (s["workspace"] as? String)
                    ?? (s["directory"] as? String)
                    ?? ""
                let cwd = decodeCwd(rawCwd)
                let title = (s["title"] as? String) ?? (s["name"] as? String) ?? ""
                var date: Date?
                for key in ["updatedAt", "updated_at", "lastModified", "createdAt", "created_at"] {
                    if let ts = s[key] as? String {
                        let parsed = iso.date(from: ts) ?? isoBasic.date(from: ts)
                        if let parsed, parsed.timeIntervalSince1970 > 946684800 {
                            date = parsed
                            break
                        }
                    } else if let num = s[key] as? Double {
                        let secs = num > 1e12 ? num / 1000.0 : num
                        if secs > 946684800 {
                            date = Date(timeIntervalSince1970: secs)
                            break
                        }
                    }
                }
                return SessionSummary(id: sid, cwd: cwd, title: title, updatedAt: date)
            }
            emit(.sessionsListed(summaries))

        case .prompt(let sid):
            let reason = (result["stopReason"] as? String) ?? "end_turn"
            var usage: TurnUsage?
            if let u = result["usage"] as? [String: Any] {
                usage = TurnUsage(
                    inputTokens: (u["inputTokens"] as? Int) ?? 0,
                    outputTokens: (u["outputTokens"] as? Int) ?? 0,
                    cachedReadTokens: (u["cachedReadTokens"] as? Int) ?? 0,
                    thoughtTokens: (u["thoughtTokens"] as? Int) ?? 0,
                    totalTokens: (u["totalTokens"] as? Int) ?? 0
                )
            }
            emit(.promptFinished(sessionId: sid, stopReason: reason, usage: usage))

        case .setConfigOption:
            let opts = parseConfigOptions(result["configOptions"])
            if !opts.isEmpty {
                emit(.configUpdated(opts))
            }

        case .setMode:
            break
        }
    }

    private func emitSessionReady(sessionId: String, result: [String: Any], isLoad: Bool) {
        let configOptions = parseConfigOptions(result["configOptions"])
        let modesDict = result["modes"] as? [String: Any] ?? [:]
        let rawModes = modesDict["availableModes"] as? [[String: Any]] ?? []
        let modes: [ModeInfo] = rawModes.compactMap { m in
            guard let id = m["id"] as? String else { return nil }
            return ModeInfo(
                id: id,
                name: (m["name"] as? String) ?? id,
                description: (m["description"] as? String) ?? ""
            )
        }
        let currentMode = (modesDict["currentModeId"] as? String)
            ?? configOptions.first(where: { $0.id == "mode" || $0.category == "mode" })?.currentValue

        let meta = result["_meta"] as? [String: Any]
        let agyMeta = meta?["antigravity"] as? [String: Any]
        let tierDict = agyMeta?["tier"] as? [String: Any]
        let tierName = tierDict?["name"] as? String

        emit(.sessionReady(
            sessionId: sessionId,
            configOptions: configOptions,
            modes: modes,
            currentMode: currentMode,
            tier: tierName,
            isLoad: isLoad
        ))
    }

    private func handleSessionUpdate(_ params: [String: Any]) {
        let sid = (params["sessionId"] as? String) ?? ""
        guard let u = params["update"] as? [String: Any],
              let kind = u["sessionUpdate"] as? String
        else { return }

        switch kind {
        case "user_message_chunk":
            let content = u["content"]
            let images = extractImages(content)
            let text = extractText(content)
            emit(.userMessageChunk(sessionId: sid, text: text, images: images))

        case "agent_message_chunk":
            let content = u["content"]
            let text = extractText(content)
            let images = extractImages(content)
            if !text.isEmpty || !images.isEmpty {
                emit(.agentMessageChunk(sessionId: sid, text: text, images: images))
            }

        case "agent_thought_chunk":
            let text = extractText(u["content"])
            if !text.isEmpty {
                emit(.agentThoughtChunk(sessionId: sid, text: text))
            }

        case "plan":
            let rawEntries = u["entries"] as? [[String: Any]] ?? []
            let entries: [PlanEntry] = rawEntries.compactMap { e in
                guard let content = e["content"] as? String, !content.isEmpty else { return nil }
                return PlanEntry(
                    content: content,
                    priority: (e["priority"] as? String) ?? "medium",
                    status: (e["status"] as? String) ?? "pending"
                )
            }
            emit(.planUpdated(sessionId: sid, entries: entries))

        case "tool_call":
            let callId = (u["toolCallId"] as? String) ?? UUID().uuidString
            let title = (u["title"] as? String) ?? (u["name"] as? String) ?? "工具调用"
            let tKind = (u["kind"] as? String) ?? "other"
            let status = (u["status"] as? String) ?? "in_progress"
            let inputPreview = extractToolInputPreview(u)
            let out = extractToolOutput(u)
            let diffs = extractToolDiffs(u)
            let locations = extractToolLocations(u)
            emit(.toolCall(
                sessionId: sid,
                tool: ToolActivity(
                    id: callId,
                    title: title,
                    kind: tKind,
                    status: status,
                    inputPreview: inputPreview,
                    output: out,
                    diffs: diffs,
                    locations: locations
                )
            ))

        case "tool_call_update":
            let callId = (u["toolCallId"] as? String) ?? ""
            guard !callId.isEmpty else { return }
            let inputPreview = extractToolInputPreview(u)
            emit(.toolCallUpdate(
                sessionId: sid,
                callId: callId,
                title: u["title"] as? String,
                status: u["status"] as? String,
                inputPreview: inputPreview.isEmpty ? nil : inputPreview,
                output: extractToolOutput(u),
                diffs: extractToolDiffs(u),
                locations: extractToolLocations(u)
            ))

        case "available_commands_update":
            let rawCmds = u["availableCommands"] as? [[String: Any]] ?? []
            let cmds: [SlashCommandInfo] = rawCmds.compactMap { c in
                guard let name = c["name"] as? String, !name.isEmpty else { return nil }
                return SlashCommandInfo(
                    name: name,
                    description: (c["description"] as? String) ?? ""
                )
            }
            emit(.availableCommandsUpdated(cmds))

        case "config_option_update":
            let opts = parseConfigOptions(u["configOptions"])
            emit(.configUpdated(opts))

        case "current_mode_update":
            if let m = u["currentModeId"] as? String {
                emit(.currentModeUpdated(m))
            }

        case "session_info_update":
            if let t = u["title"] as? String, !t.isEmpty {
                emit(.sessionTitleUpdated(sessionId: sid, title: t))
            }

        case "usage_update":
            let used = (u["used"] as? Int) ?? 0
            let size = (u["size"] as? Int) ?? 0
            emit(.usageUpdated(used: used, size: size))

        default:
            break
        }
    }

    private func handleServerRequest(method: String, rpcId: Any, params: [String: Any]) {
        switch method {
        case "session/request_permission":
            let sid = (params["sessionId"] as? String) ?? ""
            let tc = params["toolCall"] as? [String: Any] ?? [:]
            let callId = (tc["toolCallId"] as? String) ?? ""
            let title = (tc["title"] as? String) ?? (tc["name"] as? String) ?? "工具权限确认"
            let kind = (tc["kind"] as? String) ?? "other"
            var inputPreview = ""
            if let raw = tc["rawInput"],
               let data = try? JSONSerialization.data(withJSONObject: raw, options: [.prettyPrinted]),
               let str = String(data: data, encoding: .utf8) {
                inputPreview = String(str.prefix(400))
            }
            let rawOpts = params["options"] as? [[String: Any]] ?? []
            let options: [PermissionOption] = rawOpts.compactMap { o in
                guard let oid = o["optionId"] as? String else { return nil }
                return PermissionOption(
                    optionId: oid,
                    name: (o["name"] as? String) ?? oid,
                    kind: (o["kind"] as? String) ?? ""
                )
            }
            let req = PendingPermission(
                rpcId: rpcId,
                sessionId: sid,
                toolCallId: callId,
                title: title,
                kind: kind,
                inputPreview: inputPreview,
                options: options
            )
            emit(.permissionRequested(req))

        case "fs/read_text_file":
            let path = (params["path"] as? String) ?? ""
            if let content = try? String(contentsOfFile: path, encoding: .utf8) {
                sendRaw(["jsonrpc": "2.0", "id": rpcId, "result": ["content": content]])
            } else {
                sendRaw([
                    "jsonrpc": "2.0",
                    "id": rpcId,
                    "error": ["code": -32000, "message": "Unable to read file: \(path)"],
                ])
            }

        case "fs/write_text_file":
            let path = (params["path"] as? String) ?? ""
            let content = (params["content"] as? String) ?? ""
            do {
                let url = URL(fileURLWithPath: path)
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try content.write(to: url, atomically: true, encoding: .utf8)
                sendRaw(["jsonrpc": "2.0", "id": rpcId, "result": [:]])
            } catch {
                sendRaw([
                    "jsonrpc": "2.0",
                    "id": rpcId,
                    "error": ["code": -32000, "message": error.localizedDescription],
                ])
            }

        default:
            sendRaw([
                "jsonrpc": "2.0",
                "id": rpcId,
                "error": ["code": -32601, "message": "Method not implemented: \(method)"],
            ])
        }
    }

    // MARK: - Helpers

    private func parseConfigOptions(_ val: Any?) -> [ConfigOption] {
        guard let arr = val as? [[String: Any]] else { return [] }
        return arr.compactMap { c in
            guard let id = c["id"] as? String else { return nil }
            let name = (c["name"] as? String) ?? id
            let category = (c["category"] as? String) ?? ""
            let current = (c["currentValue"] as? String) ?? ""
            let rawOpts = c["options"] as? [[String: Any]] ?? []
            let choices: [ConfigChoice] = rawOpts.compactMap { o in
                guard let v = o["value"] as? String else { return nil }
                return ConfigChoice(
                    value: v,
                    name: (o["name"] as? String) ?? v,
                    description: (o["description"] as? String) ?? ""
                )
            }
            return ConfigOption(
                id: id,
                name: name,
                category: category,
                currentValue: current,
                options: choices
            )
        }
    }

    private func extractText(_ content: Any?) -> String {
        if let s = content as? String { return s }
        if let dict = content as? [String: Any] {
            if let text = dict["text"] as? String { return text }
        }
        if let arr = content as? [[String: Any]] {
            return arr.compactMap { $0["text"] as? String }.joined()
        }
        return ""
    }

    private func extractImages(_ content: Any?) -> [String] {
        var urls: [String] = []
        func inspect(_ item: [String: Any]) {
            if (item["type"] as? String) == "image",
               let b64 = item["data"] as? String, !b64.isEmpty {
                let mime = (item["mimeType"] as? String) ?? "image/png"
                urls.append("data:\(mime);base64,\(b64)")
            }
        }
        if let dict = content as? [String: Any] {
            inspect(dict)
        } else if let arr = content as? [[String: Any]] {
            arr.forEach(inspect)
        }
        return urls
    }

    private func extractToolInputPreview(_ u: [String: Any]) -> String {
        guard let raw = u["rawInput"] else { return "" }
        if let s = raw as? String {
            return String(s.prefix(1200))
        }
        if let data = try? JSONSerialization.data(withJSONObject: raw, options: [.prettyPrinted, .sortedKeys]),
           let str = String(data: data, encoding: .utf8) {
            return String(str.prefix(1200))
        }
        return ""
    }

    private func extractToolDiffs(_ u: [String: Any]) -> [ToolDiff] {
        guard let content = u["content"] as? [[String: Any]] else { return [] }
        return content.compactMap { item in
            guard (item["type"] as? String) == "diff",
                  let path = item["path"] as? String
            else { return nil }
            let oldText = (item["oldText"] as? String) ?? ""
            let newText = (item["newText"] as? String) ?? ""
            return ToolDiff(path: path, oldText: oldText, newText: newText)
        }
    }

    private func extractToolLocations(_ u: [String: Any]) -> [ToolLocation] {
        guard let locs = u["locations"] as? [[String: Any]] else { return [] }
        return locs.compactMap { loc in
            guard let path = loc["path"] as? String, !path.isEmpty else { return nil }
            let line = loc["line"] as? Int
            return ToolLocation(path: path, line: line)
        }
    }

    private func extractToolOutput(_ u: [String: Any]) -> String {
        if let content = u["content"] as? [[String: Any]] {
            let parts = content.compactMap { item -> String? in
                if (item["type"] as? String) == "diff" { return nil }
                if let inner = item["content"] as? [String: Any] {
                    return inner["text"] as? String
                }
                return item["text"] as? String
            }
            if !parts.isEmpty { return String(parts.joined(separator: "\n").prefix(4000)) }
        }
        if let rawOut = u["rawOutput"] as? String {
            return String(rawOut.prefix(4000))
        }
        if let rawOut = u["rawOutput"],
           let data = try? JSONSerialization.data(withJSONObject: rawOut, options: [.prettyPrinted]),
           let str = String(data: data, encoding: .utf8) {
            return String(str.prefix(4000))
        }
        return ""
    }

    private func decodeCwd(_ raw: String) -> String {
        if raw.hasPrefix("file://"), let url = URL(string: raw) {
            return url.path
        }
        return raw
    }
}
