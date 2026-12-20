import Testing
import Foundation
@testable import Macuake

struct PaneLayoutTests {
    @Test func codableRoundTrip() throws {
        let layout = PaneLayout.split(
            vertical: false, ratio: 0.6,
            first: .leaf(directory: "/a"),
            second: .split(vertical: true, ratio: 0.5, first: .leaf(directory: "/b"), second: .leaf(directory: ""))
        )
        let saved = [SavedTab(customTitle: "api", layout: layout)]
        let data = try JSONEncoder().encode(saved)
        #expect(try JSONDecoder().decode([SavedTab].self, from: data) == saved)
        #expect(layout.firstDirectory == "/a")
        #expect(layout.paneCount == 3)
    }
}

@MainActor
@Suite(.serialized)
struct SessionRestoreTests {
    private func cleanup() {
        for key in ["savedTabDirectories", "savedActiveTabIndex", "restoreTabsOnLaunch", TabManager.savedSessionKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    @Test func savesCustomTitlesAndSplits() throws {
        cleanup()
        defer { cleanup() }
        let tm = TabManager()
        tm.renameTab(id: tm.tabs[0].id, name: "api")
        tm.splitActivePane(axis: .horizontal)
        tm.saveTabState()

        let data = try #require(UserDefaults.standard.data(forKey: TabManager.savedSessionKey))
        let sessions = try JSONDecoder().decode([SavedTab].self, from: data)
        #expect(sessions.count == 1)
        #expect(sessions[0].customTitle == "api")
        #expect(sessions[0].layout.paneCount == 2)
    }

    @Test func restoresCustomTitlesAndSplits() throws {
        cleanup()
        defer { cleanup() }
        let layout = PaneLayout.split(vertical: true, ratio: 0.5,
                                      first: .leaf(directory: ""), second: .leaf(directory: ""))
        let sessions = [SavedTab(customTitle: "logs", layout: layout),
                        SavedTab(customTitle: nil, layout: .leaf(directory: ""))]
        UserDefaults.standard.set(try JSONEncoder().encode(sessions), forKey: TabManager.savedSessionKey)
        UserDefaults.standard.set(1, forKey: "savedActiveTabIndex")

        let tm = TabManager()
        #expect(tm.tabs.count == 2)
        #expect(tm.tabs[0].customTitle == "logs")
        #expect(tm.tabs[0].paneManager?.rootPane.leafCount == 2)
        #expect(tm.tabs[1].paneManager?.rootPane.leafCount == 1)
        #expect(tm.activeTabIndex == 1)
    }

    @Test func restoreCanBeTurnedOff() throws {
        cleanup()
        defer { cleanup() }
        let sessions = [SavedTab(customTitle: "x", layout: .leaf(directory: "")),
                        SavedTab(customTitle: "y", layout: .leaf(directory: ""))]
        UserDefaults.standard.set(try JSONEncoder().encode(sessions), forKey: TabManager.savedSessionKey)
        UserDefaults.standard.set(false, forKey: "restoreTabsOnLaunch")
        #expect(TabManager().tabs.count == 1)
    }
}
