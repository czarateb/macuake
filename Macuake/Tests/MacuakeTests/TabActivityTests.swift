import Testing
import Foundation
@testable import Macuake

struct ActivityPolicyTests {
    private func decide(
        _ event: TerminalActivity,
        onScreen: Bool = false,
        notify: Bool = true,
        threshold: TimeInterval = 10
    ) -> ActivityDecision {
        ActivityPolicy.decide(event, tabName: "web", onScreen: onScreen,
                              notifyEnabled: notify, threshold: threshold)
    }

    @Test func nothingHappensForTheTabOnScreen() {
        #expect(decide(.commandFinished(command: "make", exitCode: 1, duration: 99), onScreen: true) == ActivityDecision())
        #expect(decide(.bell, onScreen: true) == ActivityDecision())
    }

    @Test func shortCommandOnlyMarksTheTab() {
        let d = decide(.commandFinished(command: "ls", exitCode: 0, duration: 0.2))
        #expect(d.badge == .succeeded)
        #expect(d.notification == nil)
    }

    @Test func longCommandNotifies() {
        let d = decide(.commandFinished(command: "npm test", exitCode: 0, duration: 75))
        #expect(d.badge == .succeeded)
        #expect(d.notification?.title == "✓ npm test")
        #expect(d.notification?.body == "Finished after 1m 15s · web")
    }

    @Test func failedCommandShowsExitCode() {
        let d = decide(.commandFinished(command: "make", exitCode: 2, duration: 30))
        #expect(d.badge == .failed)
        #expect(d.notification?.title == "✗ make")
        #expect(d.notification?.body == "Failed (exit 2) after 30s · web")
    }

    @Test func missingExitCodeCountsAsSuccess() {
        #expect(decide(.commandFinished(command: "", exitCode: nil, duration: 1)).badge == .succeeded)
    }

    @Test func notificationsCanBeDisabled() {
        let d = decide(.commandFinished(command: "make", exitCode: 0, duration: 300), notify: false)
        #expect(d.badge == .succeeded)
        #expect(d.notification == nil)
    }

    @Test func bellAsksForAttention() {
        let d = decide(.bell)
        #expect(d.badge == .attention)
        #expect(d.notification == nil)
    }

    @Test func programNotificationIsForwarded() {
        let d = decide(.notification(title: "", body: "build done"))
        #expect(d.badge == .attention)
        #expect(d.notification?.title == "web")
        #expect(d.notification?.body == "build done")
    }

    @Test func durationFormatting() {
        #expect(ActivityPolicy.formatDuration(9.6) == "10s")
        #expect(ActivityPolicy.formatDuration(125) == "2m 05s")
        #expect(ActivityPolicy.formatDuration(3780) == "1h 03m")
    }

    @Test func titleClassification() {
        #expect(isCommandTitle("npm run dev"))
        #expect(!isCommandTitle("~/src"))
        #expect(!isCommandTitle("zsh"))
        #expect(!isCommandTitle(""))
    }
}

@MainActor
struct TabActivityTests {
    @Test func backgroundTabGetsMarkedAndClearedWhenSelected() {
        let manager = TabManager()
        manager.addTab()
        let background = manager.tabs[0].id
        manager.handleActivity(.commandFinished(command: "ls", exitCode: 0, duration: 0), inTab: background)
        #expect(manager.tabs[0].activity == .succeeded)

        manager.selectTab(at: 0)
        #expect(manager.tabs[0].activity == nil)
    }

    @Test func higherPriorityWins() {
        let manager = TabManager()
        manager.addTab()
        let background = manager.tabs[0].id
        manager.handleActivity(.bell, inTab: background)
        manager.handleActivity(.commandFinished(command: "ls", exitCode: 0, duration: 0), inTab: background)
        #expect(manager.tabs[0].activity == .attention)
    }

    @Test func activeTabIsMarkedWhilePanelHidden() {
        let manager = TabManager()
        manager.isPanelVisible = { false }
        let active = manager.tabs[manager.activeTabIndex].id
        manager.handleActivity(.commandFinished(command: "make", exitCode: 1, duration: 0), inTab: active)
        #expect(manager.tabs[manager.activeTabIndex].activity == .failed)

        manager.isPanelVisible = { true }
        manager.markActiveTabSeen()
        #expect(manager.tabs[manager.activeTabIndex].activity == nil)
    }
}
