import Foundation
import SwiftUI

final class ViewStateBox<Value>: ObservableObject {
    @Published var value: Value
    init(_ value: Value) { self.value = value }
}

struct SessionSummary: Identifiable, Hashable {
    let id: String
    let cwd: String
    let title: String
    let updatedAt: Date?

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(id.prefix(8)) : trimmed
    }

    var folderName: String {
        guard !cwd.isEmpty else { return "" }
        return URL(fileURLWithPath: cwd).lastPathComponent
    }
}

struct AuthMethodInfo: Identifiable, Hashable {
    let id: String
    let name: String
    let description: String
}

struct PlanEntry: Identifiable, Hashable, Codable {
    var id: String { "\(status)::\(content)" }
    let content: String
    let priority: String
    let status: String // "pending" | "in_progress" | "completed"
}

struct ConfigChoice: Identifiable, Hashable {
    var id: String { value }
    let value: String
    let name: String
    let description: String
}

struct ConfigOption: Identifiable, Hashable {
    let id: String
    let name: String
    let category: String
    var currentValue: String
    let options: [ConfigChoice]

    var currentLabel: String {
        options.first(where: { $0.value == currentValue })?.name ?? currentValue
    }
}

struct ModeInfo: Identifiable, Hashable {
    let id: String
    let name: String
    let description: String
}

struct SlashCommandInfo: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let description: String
    let isLocal: Bool

    init(name: String, description: String, isLocal: Bool = false) {
        self.name = name
        self.description = description
        self.isLocal = isLocal
    }
}

struct WorkspaceFileCandidate: Identifiable, Hashable {
    var id: String { path }
    let path: String
    let relativePath: String
    let name: String
    let isDirectory: Bool
}

struct TurnUsage {
    let inputTokens: Int
    let outputTokens: Int
    let cachedReadTokens: Int
    let thoughtTokens: Int
    let totalTokens: Int
}

struct PermissionOption: Identifiable, Hashable {
    var id: String { optionId }
    let optionId: String
    let name: String
    let kind: String
}

struct PendingPermission: Identifiable {
    let id = UUID()
    let rpcId: Any
    let sessionId: String
    let toolCallId: String
    let title: String
    let kind: String
    let inputPreview: String
    let options: [PermissionOption]
}

struct AttachedImage: Identifiable {
    let id = UUID()
    let mimeType: String
    let data: Data
    var base64: String { data.base64EncodedString() }
    var dataUrl: String { "data:\(mimeType);base64,\(base64)" }
}

struct AttachedFile: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    var name: String { url.lastPathComponent }
    var path: String { url.path }
}

struct QueuedMessage: Identifiable {
    let id = UUID()
    let text: String
    let images: [AttachedImage]
    let files: [AttachedFile]

    var preview: String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let first = trimmed.components(separatedBy: .newlines).first ?? trimmed
            return first.count > 48 ? String(first.prefix(48)) + "…" : first
        }
        if !images.isEmpty { return "[图片 ×\(images.count)]" }
        if !files.isEmpty { return "[文件 ×\(files.count)]" }
        return ""
    }
}

struct WorkspaceSessionGroup: Identifiable {
    var id: String { cwd }
    let cwd: String
    let folderName: String
    let sessions: [SessionSummary]
    let containsActive: Bool
}

struct ToolDiff: Hashable, Codable {
    let path: String
    let oldText: String
    let newText: String
}

struct ToolLocation: Hashable, Codable {
    let path: String
    let line: Int?
}

struct ToolActivity: Identifiable, Codable, Equatable {
    let id: String
    var title: String
    var kind: String
    var status: String
    var inputPreview: String
    var output: String
    var diffs: [ToolDiff]
    var locations: [ToolLocation]

    init(
        id: String,
        title: String,
        kind: String,
        status: String,
        inputPreview: String = "",
        output: String = "",
        diffs: [ToolDiff] = [],
        locations: [ToolLocation] = []
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.status = status
        self.inputPreview = inputPreview
        self.output = output
        self.diffs = diffs
        self.locations = locations
    }
}

struct ChatMessage: Identifiable, Codable {
    let id: String
    let role: String // "user" | "assistant"
    var markdown: String
    var thinking: String
    var images: [String] // data URLs or local paths
    var tools: [ToolActivity]
    var modelName: String?
    var elapsedSeconds: Double?
    var createdAt: Double

    init(
        id: String = UUID().uuidString,
        role: String,
        markdown: String = "",
        thinking: String = "",
        images: [String] = [],
        tools: [ToolActivity] = [],
        modelName: String? = nil,
        elapsedSeconds: Double? = nil,
        createdAt: Double = Date().timeIntervalSince1970
    ) {
        self.id = id
        self.role = role
        self.markdown = markdown
        self.thinking = thinking
        self.images = images
        self.tools = tools
        self.modelName = modelName
        self.elapsedSeconds = elapsedSeconds
        self.createdAt = createdAt
    }
}

enum ReadingTheme: String, CaseIterable, Identifiable {
    case system = "system"
    case light = "light"
    case dark = "dark"
    case warm = "warm"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        case .warm: return "护眼"
        }
    }
}

enum SessionScope: String, CaseIterable, Identifiable {
    case currentWorkspace = "当前目录"
    case all = "全部会话"
    var id: String { rawValue }
}

enum SidebarTab: String, CaseIterable, Identifiable {
    case chats = "对话"
    case files = "文件"
    var id: String { rawValue }
}

/// Calm, non-ticking relative timestamp formatted like native macOS Mail / Notes / Messages.
func formatSessionTime(_ date: Date) -> String {
    let now = Date()
    let diff = now.timeIntervalSince(date)
    if diff < 60 { return "刚刚" }
    if diff < 3600 {
        let mins = max(1, Int(diff / 60))
        return "\(mins) 分钟前"
    }
    let cal = Calendar.current
    if cal.isDateInToday(date) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }
    if cal.isDateInYesterday(date) {
        return "昨天"
    }
    let f = DateFormatter()
    if cal.component(.year, from: date) == cal.component(.year, from: now) {
        f.dateFormat = "M月d日"
    } else {
        f.dateFormat = "yyyy/M/d"
    }
    return f.string(from: date)
}
