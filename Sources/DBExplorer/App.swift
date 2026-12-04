import SwiftUI
import AppKit
import DBExplorerCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            for window in NSApp.windows {
                window.title = "Kakia DB"
                window.makeKeyAndOrderFront(nil)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
}

@main
public struct DBExplorerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var vm = WorkspaceViewModel()

    public init() {}

    public var body: some Scene {
        WindowGroup {
            WorkspaceView(vm: vm)
                .frame(minWidth: 960, minHeight: 640)
                .accentColor(KakiaTheme.cyanAccent)
        }
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Connection…") {
                    vm.editingProfile = nil
                    vm.isShowingConnectionDialog = true
                }
                .keyboardShortcut("k", modifiers: .command)

                Button("New Query Tab") {
                    if let id = vm.activeTab?.profileId ?? vm.connectedIds.first ?? vm.savedProfiles.first?.id {
                        vm.newQueryTab(profileId: id)
                    }
                }
                .keyboardShortcut("t", modifiers: .command)

                Button("Command Palette") {
                    vm.isShowingCommandPalette = true
                }
                .keyboardShortcut("p", modifiers: .command)

                Button("Run Query") {
                    Task { await vm.runActiveTab(allowWrite: false) }
                }
                .keyboardShortcut(.return, modifiers: .command)

                Button("Query History") {
                    vm.isShowingHistory = true
                }
                .keyboardShortcut("h", modifiers: [.command, .shift])
            }
        }
    }
}
