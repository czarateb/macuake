import Foundation
import AppKit

// Data sources for the menu bar status items that need more than a property read:
// git status, project type, Kubernetes context, network throughput and disk space.

// MARK: - Git status

/// Working tree summary, as `git status --porcelain=v2 --branch` reports it.
struct GitStatus: Equatable {
    var branch: String
    var ahead = 0
    var behind = 0
    var staged = 0
    var modified = 0
    var untracked = 0
    var conflicts = 0

    var isClean: Bool { staged + modified + untracked + conflicts == 0 }

    /// Parse porcelain v2 output. Nil when there's no branch header (not a repo).
    static func parse(_ output: String) -> GitStatus? {
        var status: GitStatus?
        var oid: String?
        for line in output.split(separator: "\n", omittingEmptySubsequences: true) {
            if line.hasPrefix("# branch.oid ") {
                oid = String(line.dropFirst("# branch.oid ".count))
            } else if line.hasPrefix("# branch.head ") {
                var head = String(line.dropFirst("# branch.head ".count))
                if head == "(detached)" { head = String((oid ?? "").prefix(7)) }
                status = GitStatus(branch: head)
            } else if line.hasPrefix("# branch.ab ") {
                // "# branch.ab +1 -2"
                let parts = line.split(separator: " ")
                if parts.count >= 4 {
                    status?.ahead = Int(parts[2].dropFirst()) ?? 0
                    status?.behind = Int(parts[3].dropFirst()) ?? 0
                }
            } else if line.hasPrefix("1 ") || line.hasPrefix("2 ") {
                // "1 XY …": X = index (staged), Y = worktree (modified); "." = unchanged
                let xy = Array(line.dropFirst(2).prefix(2))
                if xy.count == 2 {
                    if xy[0] != "." { status?.staged += 1 }
                    if xy[1] != "." { status?.modified += 1 }
                }
            } else if line.hasPrefix("u ") {
                status?.conflicts += 1
            } else if line.hasPrefix("? ") {
                status?.untracked += 1
            }
        }
        return status
    }
}

enum GitRunner {
    /// A git that won't pop up the "install command line tools" dialog: Homebrew's,
    /// or the Command Line Tools / Xcode one when a developer directory is installed.
    nonisolated static let executable: URL? = {
        let fm = FileManager.default
        var candidates = ["/opt/homebrew/bin/git", "/usr/local/bin/git",
                          "/Library/Developer/CommandLineTools/usr/bin/git"]
        if let dev = try? fm.destinationOfSymbolicLink(atPath: "/var/db/xcode_select_link") {
            candidates.append(dev + "/usr/bin/git")
        }
        return candidates.first(where: fm.isExecutableFile(atPath:)).map(URL.init(fileURLWithPath:))
    }()

    /// Run git in `directory` off the main thread; nil on failure or after `timeout`.
    nonisolated static func run(_ args: [String], in directory: String, timeout: TimeInterval = 2) async -> String? {
        guard let git = executable else { return nil }
        return await Task.detached(priority: .utility) { () -> String? in
            let process = Process()
            process.executableURL = git
            process.arguments = ["-C", directory] + args
            var env = ProcessInfo.processInfo.environment
            env["GIT_OPTIONAL_LOCKS"] = "0"   // don't take index.lock while the user works
            env["LC_ALL"] = "C"
            process.environment = env
            let out = Pipe()
            process.standardOutput = out
            process.standardError = FileHandle.nullDevice
            do { try process.run() } catch { return nil }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if process.isRunning { process.terminate() }
            }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            return String(data: data, encoding: .utf8)
        }.value
    }

    nonisolated static func status(in directory: String) async -> GitStatus? {
        guard let out = await run(["status", "--porcelain=v2", "--branch", "--untracked-files=normal"],
                                  in: directory) else { return nil }
        return GitStatus.parse(out)
    }
}

/// Web URL for a git remote: "git@github.com:me/app.git" → https://github.com/me/app
func gitRemoteWebURL(_ remote: String) -> URL? {
    var r = remote.trimmingCharacters(in: .whitespacesAndNewlines)
    if r.hasSuffix(".git") { r.removeLast(4) }
    if r.hasPrefix("git@"), let colon = r.firstIndex(of: ":") {
        let host = r[r.index(r.startIndex, offsetBy: 4)..<colon]
        r = "https://\(host)/\(r[r.index(after: colon)...])"
    } else if r.hasPrefix("ssh://") {
        r = "https://" + r.dropFirst("ssh://".count).replacingOccurrences(of: "git@", with: "")
    }
    guard r.hasPrefix("https://") || r.hasPrefix("http://") else { return nil }
    return URL(string: r)
}

/// "origin" remote URL from the repo's config (walks up like git does).
func gitOriginURL(forDirectory raw: String) -> String? {
    var dir = URL(fileURLWithPath: notchPlainPath(raw))
    for _ in 0..<40 {
        let config = dir.appendingPathComponent(".git/config")
        if let text = try? String(contentsOf: config, encoding: .utf8) {
            var inOrigin = false
            for line in text.split(separator: "\n") {
                let t = line.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("[") { inOrigin = t == "[remote \"origin\"]" }
                else if inOrigin, t.hasPrefix("url") , let eq = t.firstIndex(of: "=") {
                    return t[t.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                }
            }
            return nil
        }
        let parent = dir.deletingLastPathComponent()
        if parent.path == dir.path { break }
        dir = parent
    }
    return nil
}

// MARK: - Project type

struct ProjectInfo: Equatable {
    enum Kind: String, CaseIterable {
        case swift, xcode, node, rust, go, python, ruby, java, php, docker

        var name: String {
            switch self {
            case .swift: return "Swift"
            case .xcode: return "Xcode"
            case .node: return "Node"
            case .rust: return "Rust"
            case .go: return "Go"
            case .python: return "Python"
            case .ruby: return "Ruby"
            case .java: return "JVM"
            case .php: return "PHP"
            case .docker: return "Docker"
            }
        }

        var symbol: String {
            switch self {
            case .swift: return "swift"
            case .xcode: return "hammer"
            case .node: return "hexagon"
            case .rust: return "gearshape.2"
            case .go: return "hare"
            case .python: return "chevron.left.forwardslash.chevron.right"
            case .ruby: return "diamond"
            case .java: return "cup.and.saucer"
            case .php: return "curlybraces"
            case .docker: return "shippingbox"
            }
        }

        /// Marker files, checked in this order (first kind that matches wins).
        static let markers: [(Kind, [String])] = [
            (.swift, ["Package.swift"]),
            (.node, ["package.json"]),
            (.rust, ["Cargo.toml"]),
            (.go, ["go.mod"]),
            (.python, ["pyproject.toml", "requirements.txt", "setup.py", "Pipfile"]),
            (.ruby, ["Gemfile"]),
            (.java, ["pom.xml", "build.gradle", "build.gradle.kts", "settings.gradle.kts"]),
            (.php, ["composer.json"]),
            (.docker, ["Dockerfile", "compose.yaml", "docker-compose.yml"]),
        ]
    }

    var kind: Kind
    var name: String
    var version: String?
    var root: URL
    var marker: URL

    var label: String { [kind.name, name + (version.map { "@" + $0 } ?? "")].joined(separator: " · ") }

    /// Nearest project above `directory` (stops at the home folder or after 12 levels).
    static func detect(forDirectory raw: String, home: String = NSHomeDirectory(),
                       fileManager: FileManager = .default) -> ProjectInfo? {
        let path = notchPlainPath(raw)
        guard !path.isEmpty else { return nil }
        var dir = URL(fileURLWithPath: path)
        for _ in 0..<12 {
            if dir.path == home || dir.path == "/" { return nil }
            for (kind, files) in Kind.markers {
                for file in files {
                    let url = dir.appendingPathComponent(file)
                    if fileManager.fileExists(atPath: url.path) {
                        return make(kind, root: dir, marker: url)
                    }
                }
            }
            if let items = try? fileManager.contentsOfDirectory(atPath: dir.path),
               let proj = items.first(where: { $0.hasSuffix(".xcodeproj") || $0.hasSuffix(".xcworkspace") }) {
                return make(.xcode, root: dir, marker: dir.appendingPathComponent(proj))
            }
            dir.deleteLastPathComponent()
        }
        return nil
    }

    private static func make(_ kind: Kind, root: URL, marker: URL) -> ProjectInfo {
        var name = root.lastPathComponent
        var version: String?
        if kind == .node,
           let data = try? Data(contentsOf: marker),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            name = json["name"] as? String ?? name
            version = json["version"] as? String
        } else if kind == .rust, let text = try? String(contentsOf: marker, encoding: .utf8) {
            version = tomlValue("version", in: text)
            name = tomlValue("name", in: text) ?? name
        }
        return ProjectInfo(kind: kind, name: name, version: version, root: root, marker: marker)
    }

    /// First `key = "value"` in a TOML file (enough for Cargo's [package]).
    static func tomlValue(_ key: String, in text: String) -> String? {
        for line in text.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix(key), let eq = t.firstIndex(of: "=") else { continue }
            guard t[t.startIndex..<eq].trimmingCharacters(in: .whitespaces) == key else { continue }
            return t[t.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        }
        return nil
    }
}

// MARK: - Kubernetes

/// `current-context` from a kubeconfig file's text.
func kubeCurrentContext(fromConfig text: String) -> String? {
    for line in text.split(separator: "\n") where line.hasPrefix("current-context:") {
        let value = line.dropFirst("current-context:".count)
            .trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        return value.isEmpty ? nil : value
    }
    return nil
}

func kubeCurrentContext(home: String = NSHomeDirectory()) -> String? {
    let url = URL(fileURLWithPath: home).appendingPathComponent(".kube/config")
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
    return kubeCurrentContext(fromConfig: text)
}

// MARK: - Network throughput

/// Bytes per second in and out, summed over the non-loopback interfaces.
struct NetworkSampler {
    private var last: [String: (rx: UInt32, tx: UInt32)] = [:]
    private var lastTime: Date?

    mutating func sample(now: Date = Date()) -> (down: Double, up: Double)? {
        var current: [String: (rx: UInt32, tx: UInt32)] = [:]
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0, let first = ifap else { return nil }
        defer { freeifaddrs(ifap) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let ifa = cursor {
            defer { cursor = ifa.pointee.ifa_next }
            guard let addr = ifa.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
                  let data = ifa.pointee.ifa_data else { continue }
            let name = String(cString: ifa.pointee.ifa_name)
            if name.hasPrefix("lo") { continue }
            let stats = data.assumingMemoryBound(to: if_data.self).pointee
            current[name] = (stats.ifi_ibytes, stats.ifi_obytes)
        }
        defer { last = current; lastTime = now }
        guard let lastTime, now.timeIntervalSince(lastTime) > 0.2 else { return nil }
        var rx: UInt64 = 0, tx: UInt64 = 0
        for (name, c) in current {
            guard let p = last[name] else { continue }
            // 32-bit counters wrap at 4 GB.
            rx += UInt64(c.rx &- p.rx)
            tx += UInt64(c.tx &- p.tx)
        }
        let dt = now.timeIntervalSince(lastTime)
        return (Double(rx) / dt, Double(tx) / dt)
    }
}

/// "0 B/s", "980 KB/s", "1.2 MB/s".
func notchRate(_ bytesPerSecond: Double) -> String {
    let units = ["B", "KB", "MB", "GB"]
    var v = max(0, bytesPerSecond)
    var i = 0
    while v >= 1000 && i < units.count - 1 { v /= 1000; i += 1 }
    let number = (i == 0 || v >= 100) ? String(format: "%.0f", v) : String(format: "%.1f", v)
    return "\(number) \(units[i])/s"
}

// MARK: - Disk

/// Free space on the startup volume (what Finder shows as available).
func diskAvailableBytes() -> Int64? {
    let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
    return values?.volumeAvailableCapacityForImportantUsage
}

// MARK: - Actions

enum NotchAction {
    static func open(_ url: URL) { NSWorkspace.shared.open(url) }

    static func openApp(_ bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    static func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:" + pane) { open(url) }
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    static func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}
