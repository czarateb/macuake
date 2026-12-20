import Testing
import Foundation
@testable import Macuake

@MainActor
@Suite(.serialized)
struct MaximizeTests {
    @Test func toggleFillsScreenAndRestores() {
        UserDefaults.standard.set(true, forKey: "disableAnimation")
        defer { UserDefaults.standard.removeObject(forKey: "disableAnimation") }
        let wc = WindowController()
        wc.setWidthPercent(70)
        wc.setHeightPercent(40)

        wc.toggleMaximize()
        #expect(wc.isMaximized)
        #expect(wc.widthPercent == 100 && wc.heightPercent == 100)
        // The persisted size is untouched
        #expect(UserDefaults.standard.integer(forKey: "terminalHeightPercent") == 40)

        wc.toggleMaximize()
        #expect(!wc.isMaximized)
        #expect(wc.widthPercent == 70 && wc.heightPercent == 40)
    }

    @Test func manualResizeEndsMaximize() {
        UserDefaults.standard.set(true, forKey: "disableAnimation")
        defer { UserDefaults.standard.removeObject(forKey: "disableAnimation") }
        let wc = WindowController()
        wc.toggleMaximize()
        wc.setHeightPercent(60)
        #expect(!wc.isMaximized)
        #expect(wc.heightPercent == 60)
    }
}
