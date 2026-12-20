import AppKit
import os.log

/// Opens terminal tabs in Finder folders: ⌘⇧F (front Finder window, via Apple
/// Events) and the "New macuake Tab Here" service (right-click a folder).
@MainActor
final class FinderIntegration: NSObject {
    private let log = OSLog(subsystem: Bundle.main.bundleIdentifier ?? "macuake", category: "Finder")
    private let openTab: (String) -> Void

    /// - Parameter openTab: opens a new tab in the given directory and shows the panel.
    init(openTab: @escaping (String) -> Void) {
        self.openTab = openTab
        super.init()
    }

    /// Register as the Services provider (Info.plist NSServices → openTabInFolder).
    func registerService() {
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
    }

    // MARK: - Front Finder window

    private static let script = """
    tell application "Finder"
        if (count of Finder windows) > 0 then
            return POSIX path of (target of front Finder window as alias)
        end if
        return POSIX path of (desktop as alias)
    end tell
    """

    /// Ask Finder for its front window's folder (or the Desktop) and open a tab there.
    /// Runs osascript off the main thread: the first call shows the Automation prompt.
    func openTabInFrontFinderWindow() {
        let log = self.log
        Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", Self.script]
            let output = Pipe()
            let errors = Pipe()
            process.standardOutput = output
            process.standardError = errors
            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                os_log(.error, log: log, "osascript failed to start: %{public}s", error.localizedDescription)
                return
            }
            let path = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard process.terminationStatus == 0, !path.isEmpty else {
                let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                os_log(.error, log: log, "Finder folder lookup failed: %{public}s", message)
                await MainActor.run { NSSound.beep() }
                return
            }
            await MainActor.run { [weak self] in self?.openTab(path) }
        }
    }

    // MARK: - Services

    /// Services entry point: "New macuake Tab Here" on folders selected in Finder.
    @objc func openTabInFolder(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                          options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else {
            error.pointee = "No folder selected" as NSString
            return
        }
        for url in urls {
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            // A file opens a tab in its containing folder.
            let dir = exists && isDirectory.boolValue ? url.path : url.deletingLastPathComponent().path
            openTab(dir)
        }
    }
}
