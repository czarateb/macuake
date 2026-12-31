import Testing
import Foundation
@testable import Macuake

@MainActor
struct NotchBarTests {

    // MARK: Item selection

    @Test func defaultsWhenNothingSaved() {
        #expect(NotchSide.items(from: nil, side: .left) == [.folder, .gitBranch, .command])
        #expect(NotchSide.items(from: nil, side: .right) == [.backgroundTabs, .clock, .battery])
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

@MainActor
struct NotchBarSourcesTests {

    @Test func parsesPorcelainV2() {
        let out = """
        # branch.oid 1ab2005f00dcafe
        # branch.head main
        # branch.upstream origin/main
        # branch.ab +2 -1
        1 M. N... 100644 100644 100644 aaa bbb Sources/A.swift
        1 .M N... 100644 100644 100644 aaa bbb Sources/B.swift
        1 MM N... 100644 100644 100644 aaa bbb Sources/C.swift
        2 R. N... 100644 100644 100644 aaa bbb R100 New.swift\tOld.swift
        u UU N... 100644 100644 100644 100644 aaa bbb ccc Conflict.swift
        ? notes.txt
        ? tmp/
        """
        let s = GitStatus.parse(out)
        #expect(s == GitStatus(branch: "main", ahead: 2, behind: 1, staged: 3, modified: 2, untracked: 2, conflicts: 1))
        #expect(s?.isClean == false)
    }

    @Test func detachedAndCleanAndNotARepo() {
        let detached = GitStatus.parse("# branch.oid 1ab2005f00dcafe\n# branch.head (detached)\n")
        #expect(detached?.branch == "1ab2005")
        #expect(detached?.isClean == true)
        #expect(GitStatus.parse("") == nil)
    }

    @Test func remoteWebURLs() {
        #expect(gitRemoteWebURL("git@github.com:me/app.git")?.absoluteString == "https://github.com/me/app")
        #expect(gitRemoteWebURL("https://gitlab.com/team/app.git")?.absoluteString == "https://gitlab.com/team/app")
        #expect(gitRemoteWebURL("ssh://git@example.com/repo.git")?.absoluteString == "https://example.com/repo")
        #expect(gitRemoteWebURL("/local/path/repo") == nil)
    }

    @Test func originURLFromConfig() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("notch-origin-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent("src"), withIntermediateDirectories: true)
        try """
        [core]
        \trepositoryformatversion = 0
        [remote "upstream"]
        \turl = git@github.com:other/app.git
        [remote "origin"]
        \turl = git@github.com:me/app.git
        """.write(to: root.appendingPathComponent(".git/config"), atomically: true, encoding: .utf8)
        #expect(gitOriginURL(forDirectory: root.appendingPathComponent("src").path) == "git@github.com:me/app.git")
    }

    @Test func detectsProjects() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("notch-proj-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: base) }
        let web = base.appendingPathComponent("web"), src = web.appendingPathComponent("src")
        try fm.createDirectory(at: src, withIntermediateDirectories: true)
        try #"{"name": "web", "version": "2.4.0"}"#.write(to: web.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
        let node = ProjectInfo.detect(forDirectory: src.path, home: "/nonexistent")
        #expect(node?.kind == .node)
        #expect(node?.label == "Node · web@2.4.0")

        let crate = base.appendingPathComponent("crate")
        try fm.createDirectory(at: crate, withIntermediateDirectories: true)
        try "[package]\nname = \"tool\"\nversion = \"0.3.1\"\n".write(to: crate.appendingPathComponent("Cargo.toml"), atomically: true, encoding: .utf8)
        #expect(ProjectInfo.detect(forDirectory: crate.path, home: "/nonexistent")?.label == "Rust · tool@0.3.1")

        let app = base.appendingPathComponent("app")
        try fm.createDirectory(at: app.appendingPathComponent("App.xcodeproj"), withIntermediateDirectories: true)
        #expect(ProjectInfo.detect(forDirectory: app.path, home: "/nonexistent")?.kind == .xcode)

        // Stops at the home folder.
        #expect(ProjectInfo.detect(forDirectory: base.path, home: base.path) == nil)
    }

    @Test func kubeContext() {
        let config = """
        apiVersion: v1
        clusters: []
        current-context: "prod-eu"
        kind: Config
        """
        #expect(kubeCurrentContext(fromConfig: config) == "prod-eu")
        #expect(kubeCurrentContext(fromConfig: "current-context:\n") == nil)
        #expect(kubeCurrentContext(fromConfig: "kind: Config") == nil)
    }

    @Test func rates() {
        #expect(notchRate(0) == "0 B/s")
        #expect(notchRate(980) == "980 B/s")
        #expect(notchRate(1_250) == "1.2 KB/s")
        #expect(notchRate(345_000) == "345 KB/s")
        #expect(notchRate(12_300_000) == "12.3 MB/s")
    }

    @Test func networkAndDiskReadings() {
        var sampler = NetworkSampler()
        let t0 = Date()
        #expect(sampler.sample(now: t0) == nil)          // first sample: no baseline
        if let rate = sampler.sample(now: t0.addingTimeInterval(1)) {
            #expect(rate.down >= 0 && rate.up >= 0)
        }
        if let free = diskAvailableBytes() { #expect(free > 0) }
    }

    @Test func gitRunnerReadsThisRepository() async {
        // Only when a git that won't prompt for the Command Line Tools exists.
        guard GitRunner.executable != nil else { return }
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
        let status = await GitRunner.status(in: repo)
        #expect(status != nil)
        #expect(status?.branch.isEmpty == false)
    }
}
