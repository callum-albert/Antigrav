import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onTerminate: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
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
        .windowStyle(.automatic)
        .windowToolbarStyle(.unified(showsTitle: true))
        .defaultSize(width: 1160, height: 780)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("检查更新…") {
                    Task { @MainActor in
                        await updater.checkForUpdates(manual: true)
                    }
                }
                Toggle("启动时自动检查更新", isOn: $updater.autoCheckEnabled)
            }
            CommandGroup(after: .sidebar) {
                Button("切换侧边栏") {
                    vm.toggleSidebar()
                }
                .keyboardShortcut("s", modifiers: .command)
            }
        }
    }
}
