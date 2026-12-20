import Testing
import Foundation
@testable import Macuake

struct TabTitleTests {
    let home = "/Users/test"

    @Test func promptTitleShowsFolder() {
        #expect(terminalTabTitle("~/Projects/app", directory: "", home: home) == "app")
        #expect(terminalTabTitle("…/a/b/c", directory: "", home: home) == "c")
        #expect(terminalTabTitle("/usr/local", directory: "", home: home) == "local")
    }

    @Test func homeShowsTilde() {
        #expect(terminalTabTitle("~", directory: "", home: home) == "~")
        #expect(terminalTabTitle("zsh", directory: home, home: home) == "~")
    }

    @Test func bareShellFallsBackToDirectory() {
        #expect(terminalTabTitle("zsh", directory: "/Users/test/code/macuake", home: home) == "macuake")
        #expect(terminalTabTitle("zsh", directory: "", home: home) == "zsh")
        #expect(terminalTabTitle("", directory: "", home: home) == "zsh")
        #expect(terminalTabTitle("-bash", directory: "/tmp", home: home) == "tmp")
    }

    @Test func runningCommandShowsCommandAndFolder() {
        #expect(terminalTabTitle("npm run dev", directory: "/Users/test/web", home: home) == "npm run dev · web")
        #expect(terminalTabTitle("htop", directory: "", home: home) == "htop")
    }

    @Test func longCommandIsTruncated() {
        let title = terminalTabTitle(String(repeating: "x", count: 60), directory: "", home: home)
        #expect(title.count == 28)
        #expect(title.hasSuffix("…"))
    }

    @Test func folderNameHandlesURLsAndSlashes() {
        #expect(tabFolderName("file://host/Users/test/My%20Dir", home: home) == "My Dir")
        #expect(tabFolderName("/Users/test/src/", home: home) == "src")
        #expect(tabFolderName("/", home: home) == "/")
        #expect(tabFolderName("", home: home) == nil)
    }

    @Test func customTitleWins() {
        var tab = Tab(kind: .help, title: "Help")
        #expect(tab.tabBarTitle == "Help")
        tab.customTitle = "docs"
        #expect(tab.tabBarTitle == "docs")
    }
}
