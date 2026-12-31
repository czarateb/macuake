import Testing
import AppKit
@testable import Macuake

@MainActor
@Suite(.serialized)
struct MenuBarCoverTests {
    private let key = WindowController.coversMenuBarKey

    /// Run `body` with the setting cleared, restoring the user's value afterwards.
    private func withCleanSetting(_ body: () -> Void) {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: key)
        defaults.removeObject(forKey: key)
        defer {
            if let previous { defaults.set(previous, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
        body()
    }

    @Test func onByDefault() {
        withCleanSetting {
            #expect(WindowController().coversMenuBar)
        }
    }

    @Test func choicePersists() {
        withCleanSetting {
            let wc = WindowController()
            wc.coversMenuBar = false
            #expect(UserDefaults.standard.object(forKey: key) as? Bool == false)
            #expect(!WindowController().coversMenuBar)
        }
    }

    @Test func panelStaysAboveTheMenuBar() {
        withCleanSetting {
            let wc = WindowController()
            #expect(wc.panel.level.rawValue > Int(CGWindowLevelForKey(.mainMenuWindow)))
            #expect(wc.panel.level.rawValue > Int(CGWindowLevelForKey(.statusWindow)))
        }
    }

    @Test func tabBarMatchesMenuBarStrip() {
        // Covering the menu bar: same height as the strip on top.
        #expect(WindowController.tabBarHeight(coversMenuBar: true, menuBarHeight: 46) == 46)
        // No visible menu bar (external display, auto-hide) or a shorter one: default height.
        #expect(WindowController.tabBarHeight(coversMenuBar: true, menuBarHeight: 0) == 36)
        #expect(WindowController.tabBarHeight(coversMenuBar: true, menuBarHeight: 24) == 36)
        // Not covering: the strip is empty, keep the default.
        #expect(WindowController.tabBarHeight(coversMenuBar: false, menuBarHeight: 46) == 36)
    }
}
