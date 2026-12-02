import SwiftUI

struct SettingsView: View {
    @ObservedObject var vm: AppViewModel
    @ObservedObject var updater: UpdateManager

    var body: some View {
        TabView {
            appearanceTab
                .tabItem {
                    Label("外观与通知", systemImage: "paintbrush")
                }

            workspaceTab
                .tabItem {
                    Label("工作区与提示词", systemImage: "folder.badge.gearshape")
                }

            accountTab
                .tabItem {
                    Label("账号与更新", systemImage: "person.crop.circle")
                }
        }
        .frame(width: 500, height: 380)
        .padding(.top, 6)
    }

    private var appearanceTab: some View {
        Form {
            Section("阅读外观") {
                Picker("主题风格", selection: $vm.readingTheme) {
                    ForEach(ReadingTheme.allCases) { theme in
                        Text(theme.label).tag(theme)
                    }
                }
                .pickerStyle(.segmented)

                Stepper("正文字号：\(vm.fontSize) pt", value: $vm.fontSize, in: 12...24)

                Toggle("显示 AI 思考过程（展开后完整显示）", isOn: $vm.showThinking)
            }

            Section("系统通知") {
                Toggle("长任务或后台回复完成时发送 macOS 通知", isOn: $vm.notificationsEnabled)
            }
        }
        .formStyle(.grouped)
    }

    private var workspaceTab: some View {
        Form {
            Section("附加工作目录（ACP additionalDirectories）") {
                if vm.additionalDirectories.isEmpty {
                    Text("尚未添加附加目录。添加后，新建或加载会话时 agy 可同时访问这些目录。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(vm.additionalDirectories, id: \.self) { dir in
                        HStack {
                            Image(systemName: "folder")
                                .foregroundStyle(.secondary)
                            Text(dir)
                                .font(.system(size: 12, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button {
                                vm.removeAdditionalDirectory(dir)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Button("添加附加目录…") {
                    vm.addAdditionalDirectory()
                }
            }

            Section("附加系统提示词（仅对新对话生效，不修改 agy CLI 配置）") {
                TextEditor(text: $vm.customSystemPrompt)
                    .font(.system(size: 12.5))
                    .frame(height: 82)
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .formStyle(.grouped)
    }

    private var accountTab: some View {
        Form {
            Section("Antigravity ACP 账号") {
                LabeledContent("连接状态") {
                    Text(vm.isConnected ? vm.statusText : "未连接")
                        .foregroundStyle(vm.isConnected ? .green : .orange)
                }
                if !vm.accountTier.isEmpty {
                    LabeledContent("当前方案") {
                        Text(vm.accountTier)
                            .fontWeight(.medium)
                    }
                }
                if !vm.authMethods.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(vm.authMethods.prefix(2)) { method in
                            Button(method.name) {
                                vm.authenticate(methodId: method.id)
                            }
                            .controlSize(.small)
                        }
                        Spacer()
                        Button("退出登录", role: .destructive) {
                            vm.logout()
                        }
                        .controlSize(.small)
                    }
                }
            }

            Section("版本与更新") {
                LabeledContent("当前版本") {
                    Text("v\(UpdateManager.currentVersion)")
                        .font(.system(size: 12.5, design: .monospaced))
                }
                Toggle("启动时自动检查 GitHub 更新", isOn: $updater.autoCheckEnabled)
                Button("立即检查更新…") {
                    Task { @MainActor in
                        await updater.checkForUpdates(manual: true)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
