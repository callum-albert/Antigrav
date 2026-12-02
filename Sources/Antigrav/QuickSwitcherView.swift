import SwiftUI

private final class QuickSwitcherState: ObservableObject {
    @Published var query: String = ""
}

struct QuickSwitcherView: View {
    @ObservedObject var vm: AppViewModel
    @StateObject private var state = QuickSwitcherState()

    private var matchingSessions: [SessionSummary] {
        let q = state.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return Array(vm.sessions.prefix(10)) }
        return Array(vm.sessions.filter {
            vm.displayTitle(for: $0).lowercased().contains(q)
                || $0.folderName.lowercased().contains(q)
                || $0.id.lowercased().contains(q)
        }.prefix(12))
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture {
                    vm.showQuickSwitcher = false
                }

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("搜索会话或快速操作…", text: $state.query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15))
                        .onSubmit {
                            if let first = matchingSessions.first {
                                vm.selectSession(first)
                                vm.showQuickSwitcher = false
                            }
                        }
                    Text("ESC")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)

                Divider().opacity(0.4)

                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        if state.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            sectionHeader("快速操作")
                            quickActionRow(icon: "plus.bubble", title: "新建对话", shortcut: "⌘N") {
                                vm.showQuickSwitcher = false
                                vm.createNewSession()
                            }
                            quickActionRow(icon: "folder.badge.plus", title: "切换工作区目录…", shortcut: "⌘O") {
                                vm.showQuickSwitcher = false
                                vm.chooseWorkspace()
                            }
                            quickActionRow(icon: "square.and.arrow.up", title: "导出当前对话为 Markdown…", shortcut: "⇧⌘E") {
                                vm.showQuickSwitcher = false
                                vm.exportActiveSessionMarkdown()
                            }
                            Divider().opacity(0.35).padding(.vertical, 4)
                        }

                        sectionHeader("历史会话")
                        if matchingSessions.isEmpty {
                            Text("没有匹配的会话")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                        } else {
                            ForEach(matchingSessions) { item in
                                Button {
                                    vm.selectSession(item)
                                    vm.showQuickSwitcher = false
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: item.id == vm.activeSessionId ? "bubble.left.fill" : "bubble.left")
                                            .font(.system(size: 12.5))
                                            .foregroundStyle(item.id == vm.activeSessionId ? Color.accentColor : Color.secondary)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(vm.displayTitle(for: item))
                                                .font(.system(size: 13, weight: .medium))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            if !item.folderName.isEmpty {
                                                Text(item.folderName)
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer()
                                        if let dt = item.updatedAt {
                                            Text(dt, style: .relative)
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .contentShape(Rectangle())
                                    .background(
                                        item.id == vm.activeSessionId ? Color.primary.opacity(0.06) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(10)
                }
                .frame(maxHeight: 360)
            }
            .frame(width: 520)
            .liquidGlassSurface(cornerRadius: 18)
            .shadow(color: .black.opacity(0.24), radius: 28, y: 12)
            .padding(.bottom, 80)
        }
        .transition(.opacity)
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 10)
            .padding(.top, 2)
            .padding(.bottom, 2)
    }

    private func quickActionRow(icon: String, title: String, shortcut: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                Spacer()
                Text(shortcut)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
