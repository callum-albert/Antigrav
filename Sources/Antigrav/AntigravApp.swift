import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onTerminate: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = icon
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        onTerminate?()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct AntigravApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var vm = AppViewModel()
    @StateObject private var updater = UpdateManager()

    var body: some Scene {
        WindowGroup("Antigrav") {
            ContentView(vm: vm, updater: updater)
                .frame(minWidth: 880, minHeight: 620)
                .onAppear {
                    let viewModel = vm
                    appDelegate.onTerminate = {
                        Task { @MainActor in
                            viewModel.shutdown()
                        }
                    }
                    updater.scheduleAutoCheck()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 800)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("检查更新…") {
                    Task { @MainActor in
                        await updater.checkForUpdates(manual: true)
                    }
                }
                Toggle("启动时自动检查更新", isOn: $updater.autoCheckEnabled)
            }
            CommandGroup(replacing: .newItem) {
                Button("新建对话") {
                    vm.createNewSession()
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("快速切换会话…") {
                    vm.showQuickSwitcher.toggle()
                }
                .keyboardShortcut("k", modifiers: .command)

                Divider()

                Button("打开工作区目录…") {
                    vm.chooseWorkspace()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("添加附加工作目录…") {
                    vm.addAdditionalDirectory()
                }

                Divider()

                Button("导出当前对话为 Markdown…") {
                    vm.exportActiveSessionMarkdown()
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(vm.messages.isEmpty)
            }
            CommandGroup(after: .sidebar) {
                Button(vm.documentPanelVisible && !vm.btwVisible && vm.documents.dirty ? "保存工作区文档" : "切换侧边栏") {
                    if vm.documentPanelVisible && !vm.btwVisible && vm.documents.dirty {
                        vm.documents.save()
                    } else {
                        vm.toggleSidebar()
                    }
                }
                .keyboardShortcut("s", modifiers: .command)

                Button("切换右侧 /btw 旁路对话") {
                    vm.toggleBtwDrawer()
                }
                .keyboardShortcut("b", modifiers: .command)

                Divider()

                Menu("主题") {
                    Picker("主题", selection: $vm.readingTheme) {
                        ForEach(ReadingTheme.allCases) { theme in
                            Text(theme.label).tag(theme)
                        }
                    }
                }

                Divider()

                Button("放大字号（\(vm.fontSize)pt）") {
                    vm.fontSize = min(24, vm.fontSize + 1)
                }
                .keyboardShortcut("+", modifiers: .command)

                Button("缩小字号（\(vm.fontSize)pt）") {
                    vm.fontSize = max(12, vm.fontSize - 1)
                }
                .keyboardShortcut("-", modifiers: .command)

                Button("重置字号（15pt）") {
                    vm.fontSize = 15
                }
                .keyboardShortcut("0", modifiers: .command)

                Divider()

                Toggle("显示 AI 思考过程", isOn: $vm.showThinking)
            }
        }

        Settings {
            SettingsView(vm: vm, updater: updater)
        }
    }
}
