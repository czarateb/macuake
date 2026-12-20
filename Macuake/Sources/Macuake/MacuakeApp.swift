import SwiftUI
import AppKit
import KeyboardShortcuts

/// Controls whether macuake shows a Dock icon, driven by the `showDockIcon` setting.
/// Default is off (accessory / LSUIElement) — menu-bar item only.
enum DockIconPolicy {
    static let key = "showDockIcon"

    @MainActor
    static func apply() {
        let show = UserDefaults.standard.bool(forKey: key)
        NSApp.setActivationPolicy(show ? .regular : .accessory)
    }
}

@main
struct MacuakeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    static func main() {
        // Prevent multiple instances
        let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.solid.macuake")
        if runningApps.count > 1 {
            // Another instance is already running — activate it and exit
            runningApps.first(where: { $0 != .current })?.activate()
            exit(0)
        }
        MacuakeApp.startApp()
    }

    /// Launch the standard SwiftUI app lifecycle.
    private static func startApp() {
        _startApp()
    }

    /// Trampoline into the SwiftUI lifecycle.
    @MainActor
    private static func _startApp() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    var body: some Scene {
        Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let windowController = WindowController()
    private var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        DockIconPolicy.apply()
        GhosttyApp.shared.initialize()
        ActivityNotifier.shared.onOpenTab = { [weak self] tabID in
            self?.windowController.revealTab(id: tabID)
        }
        ActivityNotifier.shared.activate()
        let finder = FinderIntegration { [weak self] dir in
            self?.windowController.openTab(in: dir)
        }
        windowController.finderIntegration = finder
        finder.registerService()
        setupStatusItem()
        setupHotkey()
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "terminal",
                accessibilityDescription: "macuake"
            )
        }

        let menu = NSMenu()

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        let versionItem = NSMenuItem(title: "macuake v\(version) (\(build))", action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        menu.addItem(versionItem)
        menu.addItem(.separator())

        let toggleItem = NSMenuItem(title: "Toggle Terminal", action: #selector(toggleTerminal), keyEquivalent: "")
        toggleItem.target = self
        toggleItem.setShortcut(for: .toggleTerminal)
        menu.addItem(toggleItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettingsMenu), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let helpItem = NSMenuItem(title: "Help", action: #selector(openHelpMenu), keyEquivalent: "/")
        helpItem.keyEquivalentModifierMask = .command
        helpItem.target = self
        menu.addItem(helpItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit macuake", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func setupHotkey() {
        KeyboardShortcuts.onKeyDown(for: .toggleTerminal) { [weak self] in
            self?.windowController.toggle()
        }
    }

    @objc private func toggleTerminal() {
        windowController.toggle()
    }

    @objc private func openSettingsMenu() {
        windowController.openSettings()
    }

    @objc private func openHelpMenu() {
        windowController.openHelp()
    }

    /// Clicking the Dock icon toggles the terminal. A click on a visible panel is
    /// first seen by the defocus observers (which hide it); if this reopen is the
    /// tail of that same hide, don't re-open — otherwise toggle.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if windowController.consumeDefocusHide() { return true }
        windowController.toggle()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        windowController.tabManager.saveTabState()
    }

    // MARK: - Quit confirmation

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard UserDefaults.standard.bool(forKey: "confirmOnQuit") else { return .terminateNow }
        let terminalCount = windowController.tabManager.tabs.filter { $0.kind == .terminal }.count
        guard terminalCount > 0 else { return .terminateNow }

        let alert = NSAlert()
        alert.messageText = "Quit macuake?"
        alert.informativeText = "You have \(terminalCount) open terminal tab\(terminalCount == 1 ? "" : "s"). All sessions will be closed."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }
}
