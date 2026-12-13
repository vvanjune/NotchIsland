import AppKit
import NotchIslandCore
import SwiftUI

@main
struct NotchIslandApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var settings = AppSettings.shared

    var body: some Scene {
        MenuBarExtra("NotchIsland", systemImage: "sparkles", isInserted: $settings.showMenuBarIcon) {
            Button(localized("展开 / 收起灵动岛", "Expand / Collapse")) {
                NotchPanelController.shared.viewModel.toggleOpen()
            }

            Divider()

            Button(localized("音乐控制", "Music Controls")) {
                NotchPanelController.shared.viewModel.open(tab: .music)
            }
            Button(localized("文件暂存架", "File Shelf")) {
                NotchPanelController.shared.viewModel.open(tab: .shelf)
            }
            Button(localized("剪贴板历史", "Clipboard History")) {
                NotchPanelController.shared.viewModel.open(tab: .clipboard)
            }

            Divider()

            Toggle(localized("屏幕顶部圆角美化", "Round Top Corners"), isOn: $settings.topScreenCornersEnabled)

            Button(localized("偏好设置…", "Settings…")) {
                NotchPanelController.shared.showSettingsWindow()
            }
            .keyboardShortcut(",", modifiers: .command)

            Divider()

            Button(localized("退出 NotchIsland", "Quit NotchIsland")) {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NotchPanelController.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        NotchPanelController.shared.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
