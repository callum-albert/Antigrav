import AppKit
import Foundation
import SwiftUI

struct AgySkillOrExtension: Identifiable, Hashable {
    enum Kind: String {
        case userSkill = "用户技能"
        case plugin = "扩展插件"
        case builtinSkill = "内置技能"
    }

    let id: String
    let name: String
    let description: String
    let kind: Kind
    let sourceLabel: String
    let path: String
    let version: String?
}

enum SkillsExtensionScanner {
    /// Strictly read-only scan of agy CLI skills & plugins directories.
    static func scan(workspacePath: String) -> [AgySkillOrExtension] {
        var items: [AgySkillOrExtension] = []
        let home = FileManager.default.homeDirectoryForCurrentUser.path

        // 1. User & workspace skills
        let skillRoots: [(String, String, AgySkillOrExtension.Kind)] = [
            ("\(home)/.agents/skills", "~/.agents/skills", .userSkill),
            ("\(home)/.gemini/skills", "~/.gemini/skills", .userSkill),
            ("\(workspacePath)/.agents/skills", "工作区 .agents/skills", .userSkill),
            ("\(workspacePath)/.gemini/skills", "工作区 .gemini/skills", .userSkill),
            ("\(home)/.gemini/antigravity-cli/builtin/skills", "agy 内置", .builtinSkill),
        ]

        for (dirPath, label, kind) in skillRoots {
            items.append(contentsOf: scanSkillsDir(dirPath, sourceLabel: label, kind: kind))
        }

        // 2. Plugins & extensions
        let pluginRoots: [(String, String)] = [
            ("\(home)/.gemini/config/plugins", "~/.gemini/config/plugins"),
            ("\(home)/.gemini/extensions", "~/.gemini/extensions"),
        ]
        for (dirPath, label) in pluginRoots {
            items.append(contentsOf: scanPluginsDir(dirPath, sourceLabel: label))
        }

        return items
    }

    private static func scanSkillsDir(_ dirPath: String, sourceLabel: String, kind: AgySkillOrExtension.Kind) -> [AgySkillOrExtension] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: dirPath) else { return [] }
        var result: [AgySkillOrExtension] = []

        for entry in entries.sorted() where !entry.hasPrefix(".") {
            let full = (dirPath as NSString).appendingPathComponent(entry)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: full, isDirectory: &isDir), isDir.boolValue else { continue }
            let skillMd = (full as NSString).appendingPathComponent("SKILL.md")
            let meta = parseSkillFrontmatter(at: skillMd)
            result.append(AgySkillOrExtension(
                id: "\(kind.rawValue)::\(full)",
                name: meta.name ?? entry,
                description: meta.description ?? "",
                kind: kind,
                sourceLabel: sourceLabel,
                path: full,
                version: nil
            ))
        }
        return result
    }

    private static func scanPluginsDir(_ dirPath: String, sourceLabel: String) -> [AgySkillOrExtension] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: dirPath) else { return [] }
        var result: [AgySkillOrExtension] = []

        for entry in entries.sorted() where !entry.hasPrefix(".") {
            let full = (dirPath as NSString).appendingPathComponent(entry)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: full, isDirectory: &isDir), isDir.boolValue else { continue }

            let manifest = readPluginManifest(in: full)
            result.append(AgySkillOrExtension(
                id: "plugin::\(full)",
                name: manifest.name ?? entry,
                description: manifest.description ?? "",
                kind: .plugin,
                sourceLabel: sourceLabel,
                path: full,
                version: manifest.version
            ))
        }
        return result
    }

    private static func parseSkillFrontmatter(at path: String) -> (name: String?, description: String?) {
        guard let content = try? String(contentsOfFile: path, encoding: .utf8) else {
            return (nil, nil)
        }
        let lines = content.components(separatedBy: .newlines)
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else {
            return (nil, nil)
        }
        var name: String?
        var desc: String?
        for line in lines.dropFirst() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "---" { break }
            if trimmed.hasPrefix("name:") {
                name = trimmed.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            } else if trimmed.hasPrefix("description:") {
                desc = trimmed.dropFirst(12).trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            }
        }
        return (name, desc)
    }

    private static func readPluginManifest(in dir: String) -> (name: String?, description: String?, version: String?) {
        let candidates = [
            (dir as NSString).appendingPathComponent("plugin.json"),
            (dir as NSString).appendingPathComponent("gemini-extension.json"),
            (dir as NSString).appendingPathComponent(".claude-plugin/plugin.json"),
            (dir as NSString).appendingPathComponent("package.json"),
        ]
        for path in candidates {
            if let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                return (
                    obj["name"] as? String,
                    obj["description"] as? String,
                    obj["version"] as? String
                )
            }
        }
        return (nil, nil, nil)
    }
}

struct SkillsAndExtensionsView: View {
    let workspacePath: String
    @Environment(\.dismiss) private var dismiss

    enum FilterTab: String, CaseIterable, Identifiable {
        case installed = "已安装"
        case builtin = "内置技能"
        var id: String { rawValue }
    }

    @StateObject private var itemsBox = ViewStateBox<[AgySkillOrExtension]>([])
    @StateObject private var tabBox = ViewStateBox<FilterTab>(.installed)
    @StateObject private var queryBox = ViewStateBox<String>("")

    private var filteredItems: [AgySkillOrExtension] {
        let q = queryBox.value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return itemsBox.value.filter { item in
            let matchesTab: Bool
            switch tabBox.value {
            case .installed:
                matchesTab = (item.kind == .userSkill || item.kind == .plugin)
            case .builtin:
                matchesTab = (item.kind == .builtinSkill)
            }
            guard matchesTab else { return false }
            if q.isEmpty { return true }
            return item.name.lowercased().contains(q)
                || item.description.lowercased().contains(q)
                || item.sourceLabel.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "puzzlepiece.extension")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    Text("技能与扩展")
                        .font(.system(size: 16, weight: .semibold))
                }
                Spacer()
                Button("完成") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)

            Divider()

            HStack(spacing: 10) {
                HStack(spacing: 2) {
                    ForEach(FilterTab.allCases) { tab in
                        let selected = tabBox.value == tab
                        Button {
                            tabBox.value = tab
                        } label: {
                            Text(tab.rawValue)
                                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(selected ? Color.primary.opacity(0.11) : Color.clear, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(Color.primary.opacity(0.05), in: Capsule())

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    TextField("筛选技能或扩展…", text: $queryBox.value)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)

            if filteredItems.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "puzzlepiece.extension")
                        .font(.system(size: 28))
                        .foregroundStyle(.tertiary)
                    Text("未找到匹配的技能或扩展")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredItems) { item in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: item.kind == .plugin ? "shippingbox" : "wand.and.stars")
                                    .font(.system(size: 14))
                                    .foregroundStyle(item.kind == .plugin ? Color.orange : Color.accentColor)
                                    .frame(width: 24, height: 24)
                                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))

                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(item.name)
                                            .font(.system(size: 13.5, weight: .semibold))
                                        if let ver = item.version, !ver.isEmpty {
                                            Text("v\(ver)")
                                                .font(.system(size: 10.5, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                        }
                                        Text(item.kind.rawValue)
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundStyle(Color.accentColor)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                                        Text(item.sourceLabel)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.tertiary)
                                    }

                                    if !item.description.isEmpty {
                                        Text(item.description)
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(3)
                                    }
                                }

                                Spacer(minLength: 8)

                                Button {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
                                } label: {
                                    Image(systemName: "folder")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                        .padding(6)
                                }
                                .buttonStyle(.plain)
                                .help("在访达中显示")
                            }
                            .padding(10)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
                            )
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 16)
                }
            }
        }
        .frame(width: 620, height: 480)
        .onAppear {
            itemsBox.value = SkillsExtensionScanner.scan(workspacePath: workspacePath)
        }
    }
}
