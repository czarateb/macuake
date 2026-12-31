import SwiftUI
import AppKit
import IOKit.ps

// MARK: - Model

/// Outcome of a finished command (from shell integration, OSC 133;D).
struct CommandResult: Equatable {
    var command: String
    var exitCode: Int?
    var duration: TimeInterval

    var succeeded: Bool { (exitCode ?? 0) == 0 }
}

/// Something that can be shown in the menu bar strip, beside the notch.
enum NotchItem: String, CaseIterable, Identifiable {
    // Terminal
    case folder
    case gitBranch
    case command
    case lastResult
    case backgroundTabs
    case tabPosition
    // System (the panel covers the menu bar, so these are hidden while it's open)
    case clock
    case date
    case battery
    case cpu
    case memory

    var id: String { rawValue }

    var name: String {
        switch self {
        case .folder: return "Current folder"
        case .gitBranch: return "Git branch"
        case .command: return "Running command and time"
        case .lastResult: return "Last command result"
        case .backgroundTabs: return "Background tabs"
        case .tabPosition: return "Tab number"
        case .clock: return "Clock"
        case .date: return "Date"
        case .battery: return "Battery"
        case .cpu: return "CPU usage"
        case .memory: return "Memory usage"
        }
    }

    var isSystem: Bool {
        switch self {
        case .clock, .date, .battery, .cpu, .memory: return true
        default: return false
        }
    }
}

/// Which items go on each side of the notch. Saved as comma-separated raw values.
enum NotchSide: String, CaseIterable {
    case left, right

    var defaultsKey: String { "notchItems." + rawValue }

    var defaultItems: [NotchItem] {
        switch self {
        case .left: return [.folder, .gitBranch, .command]
        case .right: return [.backgroundTabs, .battery, .clock]
        }
    }

    /// Items in catalogue order (so the layout is stable whatever the click order).
    static func items(from raw: String?, side: NotchSide) -> [NotchItem] {
        guard let raw else { return side.defaultItems }
        let picked = Set(raw.split(separator: ",").compactMap { NotchItem(rawValue: String($0)) })
        return NotchItem.allCases.filter(picked.contains)
    }

    static func encode(_ items: [NotchItem]) -> String {
        items.map(\.rawValue).joined(separator: ",")
    }
}

// MARK: - Pure helpers (tested)

/// Plain path from a directory as reported by OSC 7 (may be a file:// URL).
func notchPlainPath(_ raw: String) -> String {
    var p = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if p.hasPrefix("file://"), let url = URL(string: p) { p = url.path }
    while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
    return p
}

/// "~/projects/web"; long paths keep the last two components: "…/projects/web".
func notchFolderLabel(_ raw: String, home: String = NSHomeDirectory(), maxLength: Int = 32) -> String? {
    var p = notchPlainPath(raw)
    if p.isEmpty { return nil }
    if p == home { return "~" }
    if p.hasPrefix(home + "/") { p = "~" + p.dropFirst(home.count) }
    guard p.count > maxLength else { return p }
    let parts = p.split(separator: "/")
    return "…/" + parts.suffix(2).joined(separator: "/")
}

/// Current branch for a directory, read from .git/HEAD (no git process).
/// Detached HEAD gives the short commit hash. Supports worktrees/submodules (".git" file).
func gitBranch(forDirectory raw: String, fileManager: FileManager = .default) -> String? {
    var dir = URL(fileURLWithPath: notchPlainPath(raw))
    guard !dir.path.isEmpty, dir.path != "." else { return nil }
    for _ in 0..<40 {
        let dotGit = dir.appendingPathComponent(".git")
        var isDir: ObjCBool = false
        if fileManager.fileExists(atPath: dotGit.path, isDirectory: &isDir) {
            var gitDir = dotGit
            if !isDir.boolValue {
                // "gitdir: <path>" (worktree or submodule)
                guard let text = try? String(contentsOf: dotGit, encoding: .utf8),
                      let line = text.split(separator: "\n").first, line.hasPrefix("gitdir:") else { return nil }
                let path = line.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
                gitDir = path.hasPrefix("/") ? URL(fileURLWithPath: path) : dir.appendingPathComponent(path)
            }
            guard let head = try? String(contentsOf: gitDir.appendingPathComponent("HEAD"), encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
            if head.hasPrefix("ref:") {
                let ref = head.dropFirst(4).trimmingCharacters(in: .whitespaces)
                return ref.hasPrefix("refs/heads/") ? String(ref.dropFirst("refs/heads/".count)) : ref
            }
            return head.isEmpty ? nil : String(head.prefix(7))
        }
        let parent = dir.deletingLastPathComponent()
        if parent.path == dir.path { break }
        dir = parent
    }
    return nil
}

/// "8s", "4:05", "1:02:09".
func notchDuration(_ seconds: TimeInterval) -> String {
    let s = max(0, Int(seconds.rounded(.down)))
    if s < 60 { return "\(s)s" }
    if s < 3600 { return String(format: "%d:%02d", s / 60, s % 60) }
    return String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
}

/// What the other terminal tabs are doing.
struct BackgroundTabsSummary: Equatable {
    var running = 0
    var succeeded = 0
    var failed = 0
    var attention = 0

    var isEmpty: Bool { running + succeeded + failed + attention == 0 }

    init(running: Int = 0, succeeded: Int = 0, failed: Int = 0, attention: Int = 0) {
        self.running = running; self.succeeded = succeeded; self.failed = failed; self.attention = attention
    }

    init(tabs: [Tab], activeIndex: Int) {
        for (i, tab) in tabs.enumerated() where i != activeIndex && tab.kind == .terminal {
            if isCommandTitle(tab.title) { running += 1 }
            switch tab.activity {
            case .succeeded: succeeded += 1
            case .failed: failed += 1
            case .attention: attention += 1
            case nil: break
            }
        }
    }

    /// Tab to jump to when the summary is clicked: failed, then attention, then
    /// finished, then running.
    static func target(in tabs: [Tab], activeIndex: Int) -> Int? {
        let others = tabs.indices.filter { $0 != activeIndex && tabs[$0].kind == .terminal }
        return others.first { tabs[$0].activity == .failed }
            ?? others.first { tabs[$0].activity == .attention }
            ?? others.first { tabs[$0].activity == .succeeded }
            ?? others.first { isCommandTitle(tabs[$0].title) }
    }
}

// MARK: - System readings

struct BatteryInfo: Equatable {
    var percent: Int
    var charging: Bool
    var onAC: Bool

    var symbol: String {
        if charging { return "battery.100percent.bolt" }
        switch percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    /// Internal battery, or nil on Macs without one.
    static func read() -> BatteryInfo? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                  let current = d[kIOPSCurrentCapacityKey] as? Int,
                  let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            return BatteryInfo(
                percent: Int((Double(current) / Double(max) * 100).rounded()),
                charging: d[kIOPSIsChargingKey] as? Bool ?? false,
                onAC: (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            )
        }
        return nil
    }
}

/// CPU usage between two samples of the host's tick counters.
struct CPUSampler {
    private var last: (busy: UInt64, total: UInt64)?

    mutating func sample() -> Double? {
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let t = load.cpu_ticks
        let user = UInt64(t.0), system = UInt64(t.1), idle = UInt64(t.2), nice = UInt64(t.3)
        let now = (busy: user + system + nice, total: user + system + idle + nice)
        defer { last = now }
        guard let last, now.total > last.total else { return nil }
        return Double(now.busy - last.busy) / Double(now.total - last.total)
    }
}

/// Memory in use (active + wired + compressed) as a fraction of physical memory.
func memoryUsage() -> Double? {
    var stats = vm_statistics64()
    var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
    let result = withUnsafeMutablePointer(to: &stats) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
        }
    }
    guard result == KERN_SUCCESS else { return nil }
    let page = UInt64(vm_kernel_page_size)
    let used = (UInt64(stats.active_count) + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * page
    let total = ProcessInfo.processInfo.physicalMemory
    return total > 0 ? min(1, Double(used) / Double(total)) : nil
}

/// Ticks once a second while the panel is open and refreshes the readings the
/// selected items need.
@MainActor
final class NotchBarModel: ObservableObject {
    @Published private(set) var now = Date()
    @Published private(set) var battery: BatteryInfo?
    @Published private(set) var cpu: Double?
    @Published private(set) var memory: Double?
    @Published private(set) var branch: String?

    private var timer: Timer?
    private var cpuSampler = CPUSampler()
    private var tick = 0
    private var needs: Set<NotchItem> = []
    private var directory = ""

    func start(items: Set<NotchItem>, directory: String) {
        needs = items
        self.directory = directory
        guard timer == nil else { refresh(force: true); return }
        refresh(force: true)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(force: false) }
        }
    }

    func update(items: Set<NotchItem>, directory: String) {
        let changed = items != needs || directory != self.directory
        needs = items
        self.directory = directory
        if changed && timer != nil { refresh(force: true) }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func refresh(force: Bool) {
        tick += 1
        now = Date()
        // Slower readings every few seconds (or right away on a change).
        if needs.contains(.gitBranch), force || tick % 3 == 0 {
            branch = directory.isEmpty ? nil : gitBranch(forDirectory: directory)
        }
        if needs.contains(.battery), force || tick % 15 == 0 { battery = BatteryInfo.read() }
        if needs.contains(.cpu), force || tick % 2 == 0 { cpu = cpuSampler.sample() ?? cpu }
        if needs.contains(.memory), force || tick % 5 == 0 { memory = memoryUsage() }
    }
}

// MARK: - View

/// Status items in the strip that covers the menu bar, laid out around the notch.
struct NotchBarView: View {
    @ObservedObject var tabManager: TabManager
    let screen: NSScreen
    /// Width of the strip (the terminal's width), centred on the screen.
    let width: CGFloat
    let height: CGFloat
    let isActive: Bool

    @ObservedObject private var themeStore = ThemeStore.shared
    @StateObject private var model = NotchBarModel()
    @AppStorage(NotchSide.left.defaultsKey) private var leftRaw: String = NotchSide.encode(NotchSide.left.defaultItems)
    @AppStorage(NotchSide.right.defaultsKey) private var rightRaw: String = NotchSide.encode(NotchSide.right.defaultItems)

    private var leftItems: [NotchItem] { NotchSide.items(from: leftRaw, side: .left) }
    private var rightItems: [NotchItem] { NotchSide.items(from: rightRaw, side: .right) }
    private var activeTab: Tab? { tabManager.activeTab }
    private var directory: String { activeTab?.kind == .terminal ? activeTab?.directory ?? "" : "" }

    private let edgePadding: CGFloat = 14
    private let notchPadding: CGFloat = 12

    var body: some View {
        let stripMinX = screen.frame.minX + (screen.frame.width - width) / 2
        let notch: (leftEnd: CGFloat, rightStart: CGFloat)? = {
            guard let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea else { return nil }
            return (l.maxX - stripMinX, r.minX - stripMinX)
        }()

        ZStack(alignment: .topLeading) {
            if let notch {
                side(leftItems)
                    .frame(width: max(0, notch.leftEnd - notchPadding - edgePadding), alignment: .leading)
                    .offset(x: edgePadding)
                side(rightItems)
                    .frame(width: max(0, width - notch.rightStart - notchPadding - edgePadding), alignment: .trailing)
                    .offset(x: max(0, notch.rightStart + notchPadding))
            } else {
                side(leftItems)
                    .frame(width: width / 2 - edgePadding, alignment: .leading)
                    .offset(x: edgePadding)
                side(rightItems)
                    .frame(width: width / 2 - edgePadding, alignment: .trailing)
                    .offset(x: width / 2)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .clipped()
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .foregroundStyle(themeStore.current.foregroundColor.opacity(0.78))
        .onAppear { if isActive { model.start(items: needed, directory: directory) } }
        .onDisappear { model.stop() }
        .onChange(of: isActive) { _, active in
            if active { model.start(items: needed, directory: directory) } else { model.stop() }
        }
        .onChange(of: directory) { _, dir in model.update(items: needed, directory: dir) }
        .onChange(of: leftRaw) { _, _ in model.update(items: needed, directory: directory) }
        .onChange(of: rightRaw) { _, _ in model.update(items: needed, directory: directory) }
    }

    private var needed: Set<NotchItem> { Set(leftItems + rightItems) }

    private func side(_ items: [NotchItem]) -> some View {
        HStack(spacing: 12) {
            ForEach(items) { item in
                chip(item)
            }
        }
        .lineLimit(1)
        .frame(height: height)
    }

    @ViewBuilder
    private func chip(_ item: NotchItem) -> some View {
        let theme = themeStore.current
        switch item {
        case .folder:
            if let text = notchFolderLabel(directory) {
                label(text, symbol: "folder")
            }
        case .gitBranch:
            if !directory.isEmpty, let branch = model.branch {
                label(branch, symbol: "arrow.triangle.branch")
            }
        case .command:
            if let tab = activeTab, isCommandTitle(tab.title) {
                let elapsed = tab.commandStartedAt.map { notchDuration(model.now.timeIntervalSince($0)) }
                label([String(tab.title.prefix(28)), elapsed].compactMap { $0 }.joined(separator: " · "),
                      symbol: "play.fill", tint: theme.ansi(3))
            }
        case .lastResult:
            if let result = activeTab?.lastResult {
                let code = result.succeeded ? "" : " \(result.exitCode ?? 1)"
                label("\(code.isEmpty ? "" : "exit\(code) · ")\(notchDuration(result.duration))",
                      symbol: result.succeeded ? "checkmark.circle.fill" : "xmark.octagon.fill",
                      tint: result.succeeded ? theme.ansi(2) : theme.ansi(1))
            }
        case .backgroundTabs:
            backgroundTabs(theme: theme)
        case .tabPosition:
            let terminals = tabManager.tabs.indices.filter { tabManager.tabs[$0].kind == .terminal }
            if let pos = terminals.firstIndex(of: tabManager.activeTabIndex), terminals.count > 1 {
                label("\(pos + 1)/\(terminals.count)", symbol: "square.stack")
            }
        case .clock:
            label(model.now.formatted(.dateTime.hour().minute()), symbol: "clock")
        case .date:
            label(model.now.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)), symbol: "calendar")
        case .battery:
            if let b = model.battery {
                label("\(b.percent)%", symbol: b.symbol, tint: b.percent <= 15 && !b.onAC ? theme.ansi(1) : nil)
            }
        case .cpu:
            if let cpu = model.cpu {
                label("\(Int((cpu * 100).rounded()))%", symbol: "cpu")
            }
        case .memory:
            if let mem = model.memory {
                label("\(Int((mem * 100).rounded()))%", symbol: "memorychip")
            }
        }
    }

    private func label(_ text: String, symbol: String?, tint: Color? = nil) -> some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol).imageScale(.small)
            }
            Text(text)
        }
        .foregroundStyle(tint ?? themeStore.current.foregroundColor.opacity(0.78))
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func backgroundTabs(theme: ThemePreset) -> some View {
        let summary = BackgroundTabsSummary(tabs: tabManager.tabs, activeIndex: tabManager.activeTabIndex)
        if !summary.isEmpty {
            Button {
                if let i = BackgroundTabsSummary.target(in: tabManager.tabs, activeIndex: tabManager.activeTabIndex) {
                    tabManager.selectTab(at: i)
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "rectangle.stack").imageScale(.small)
                    if summary.running > 0 { count(summary.running, "circle.dotted", theme.accentColor) }
                    if summary.failed > 0 { count(summary.failed, "xmark.octagon.fill", theme.ansi(1)) }
                    if summary.attention > 0 { count(summary.attention, "bell.fill", theme.ansi(3)) }
                    if summary.succeeded > 0 { count(summary.succeeded, "checkmark.circle.fill", theme.ansi(2)) }
                }
            }
            .buttonStyle(.plain)
            .help("Other tabs: running, failed, need attention, finished. Click to open the most important one.")
        }
    }

    private func count(_ n: Int, _ symbol: String, _ color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).imageScale(.small)
            Text("\(n)")
        }
        .foregroundStyle(color)
    }
}
