import Testing
import Foundation
@testable import Macuake

@MainActor
struct NotchBarTests {

    // MARK: Item selection

    @Test func defaultsWhenNothingSaved() {
        #expect(NotchSide.items(from: nil, side: .left) == [.folder, .gitBranch, .command])
        #expect(NotchSide.items(from: nil, side: .right) == [.backgroundTabs, .battery, .clock])
    }

    @Test func savedItemsKeepCatalogueOrderAndSkipUnknown() {
        let items = NotchSide.items(from: "clock,bogus,folder,cpu", side: .left)
        #expect(items == [.folder, .clock, .cpu])
        #expect(NotchSide.items(from: "", side: .right).isEmpty)
        #expect(NotchSide.encode([.folder, .clock]) == "folder,clock")
    }

    // MARK: Formatting

    @Test func folderLabel() {
        let home = "/Users/me"
        #expect(notchFolderLabel("/Users/me", home: home) == "~")
        #expect(notchFolderLabel("file://host/Users/me/projects/web/", home: home) == "~/projects/web")
        #expect(notchFolderLabel("/opt/tools", home: home) == "/opt/tools")
        #expect(notchFolderLabel("/Users/me/a/very/long/path/to/some/deeply/nested/project", home: home)
                == "…/nested/project")
        #expect(notchFolderLabel("", home: home) == nil)
    }

    @Test func durations() {
        #expect(notchDuration(0) == "0s")
        #expect(notchDuration(8.9) == "8s")
        #expect(notchDuration(245) == "4:05")
        #expect(notchDuration(3729) == "1:02:09")
    }

    // MARK: Git

    private func tempRepo() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("notch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent(".git"), withIntermediateDirectories: true)
        return root
    }

    @Test func branchFromHeadInParentFolder() throws {
        let root = try tempRepo()
        defer { try? FileManager.default.removeItem(at: root) }
        try "ref: refs/heads/feature/notch\n".write(to: root.appendingPathComponent(".git/HEAD"), atomically: true, encoding: .utf8)
        let sub = root.appendingPathComponent("src/app")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        #expect(gitBranch(forDirectory: sub.path) == "feature/notch")
        #expect(gitBranch(forDirectory: "file://localhost" + sub.path) == "feature/notch")
    }

    @Test func detachedHeadShowsShortHash() throws {
        let root = try tempRepo()
        defer { try? FileManager.default.removeItem(at: root) }
        try "1ab2005f00dcafe\n".write(to: root.appendingPathComponent(".git/HEAD"), atomically: true, encoding: .utf8)
        #expect(gitBranch(forDirectory: root.path) == "1ab2005")
    }

    @Test func worktreeGitFile() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("notch-wt-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: base) }
        let gitDir = base.appendingPathComponent("main/.git/worktrees/wt")
        let worktree = base.appendingPathComponent("wt")
        try fm.createDirectory(at: gitDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: worktree, withIntermediateDirectories: true)
        try "ref: refs/heads/hotfix\n".write(to: gitDir.appendingPathComponent("HEAD"), atomically: true, encoding: .utf8)
        try "gitdir: \(gitDir.path)\n".write(to: worktree.appendingPathComponent(".git"), atomically: true, encoding: .utf8)
        #expect(gitBranch(forDirectory: worktree.path) == "hotfix")
    }

    @Test func noRepository() {
        #expect(gitBranch(forDirectory: "/") == nil)
        #expect(gitBranch(forDirectory: "") == nil)
    }

    // MARK: Tabs

    @Test func backgroundSummaryAndJumpTarget() {
        let manager = TabManager()
        manager.addTab()
        manager.addTab()
        manager.addTab()
        // Active tab is the last one; the others are background tabs.
        let active = manager.activeTabIndex
        manager.tabs[0].title = "npm run dev"
        manager.handleActivity(.commandFinished(command: "make", exitCode: 0, duration: 1), inTab: manager.tabs[1].id)
        manager.handleActivity(.commandFinished(command: "make", exitCode: 2, duration: 1), inTab: manager.tabs[2].id)

        let summary = BackgroundTabsSummary(tabs: manager.tabs, activeIndex: active)
        #expect(summary == BackgroundTabsSummary(running: 1, succeeded: 1, failed: 1, attention: 0))
        // Failed wins over finished and running.
        #expect(BackgroundTabsSummary.target(in: manager.tabs, activeIndex: active) == 2)
    }

    @Test func finishedCommandIsRecordedAsLastResult() {
        let manager = TabManager()
        manager.addTab()
        let id = manager.tabs[0].id
        manager.handleActivity(.commandFinished(command: "swift test", exitCode: 1, duration: 12), inTab: id)
        #expect(manager.tabs[0].lastResult == CommandResult(command: "swift test", exitCode: 1, duration: 12))
        #expect(manager.tabs[0].lastResult?.succeeded == false)
    }

    // MARK: System readings

    @Test func systemReadingsAreSane() {
        if let mem = memoryUsage() { #expect(mem > 0 && mem <= 1) }
        var sampler = CPUSampler()
        _ = sampler.sample()
        usleep(50_000)
        if let cpu = sampler.sample() { #expect(cpu >= 0 && cpu <= 1) }
        if let battery = BatteryInfo.read() { #expect((0...100).contains(battery.percent)) }
    }
}
