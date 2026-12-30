import Foundation
import SwiftUI

struct Tab: Identifiable {
    let id: String
    let kind: TabKind
    let paneManager: PaneManager?
    var title: String
    var customTitle: String?
    /// Focused pane's working directory, reported by shell integration (OSC 7).
    var directory: String = ""
    /// Unseen activity (finished command, bell…) shown as a dot in the tab bar.
    var activity: TabActivity?
    /// When the command currently shown in the title started (nil when idle).
    var commandStartedAt: Date?
    /// Outcome of the last command that finished in this tab.
    var lastResult: CommandResult?

    enum TabKind {
        case terminal
        case settings
        case help
    }

    var displayTitle: String {
        customTitle ?? title
    }

    /// Label shown in the tab bar: a manual name wins; terminal tabs otherwise show
    /// the folder when idle and "command · folder" while something runs.
    var tabBarTitle: String {
        if let customTitle { return customTitle }
        guard kind == .terminal else { return title }
        return terminalTabTitle(title, directory: directory)
    }

    /// Backward-compatible accessor: returns the focused pane's instance.
    var instance: TerminalInstance? {
        paneManager?.focusedInstance
    }

    /// Terminal tab
    init(directory: String? = nil) {
        self.id = generateShortID()
        self.kind = .terminal
        self.paneManager = PaneManager(directory: directory)
        self.title = "zsh"
    }

    /// Special tab (settings, help)
    init(kind: TabKind, title: String) {
        self.id = generateShortID()
        self.kind = kind
        self.paneManager = nil
        self.title = title
    }
}

@MainActor
final class TabManager: ObservableObject {
    @Published var tabs: [Tab] = []
    @Published var activeTabIndex: Int = 0 {
        didSet { markActiveTabSeen() }
    }
    @Published var hoveredTabIndex: Int? = nil
    @Published var editingTabID: String? = nil
    /// Favorites popover in the tab bar (toggled by ⌘⇧O).
    @Published var showFavorites = false

    /// Stack of directories from recently closed tabs (for ⌘⇧T reopen)
    private var closedTabDirectories: [String] = []

    var activeTab: Tab? {
        guard activeTabIndex >= 0, activeTabIndex < tabs.count else { return nil }
        return tabs[activeTabIndex]
    }

    var theme: TerminalTheme = .default

    @AppStorage(ThemeStore.opacityKey) private var savedOpacity: Double = 1.0

    private var splitObserver: Any?

    /// Whether the panel is on screen. Set by WindowController; activity in the
    /// active tab only counts as "seen" while the panel is visible.
    var isPanelVisible: () -> Bool = { true }

    init() {
        theme.backgroundOpacity = savedOpacity
        restoreTabsOrDefault()
        // Listen for split requests from context menu (right-click in terminal)
        splitObserver = NotificationCenter.default.addObserver(
            forName: .macuakeSplitRequest, object: nil, queue: .main
        ) { [weak self] notif in
            guard let self, let axis = notif.userInfo?["axis"] as? String,
                  let pm = self.activeTab?.paneManager else { return }
            pm.splitFocusedPane(axis: axis == "horizontal" ? .horizontal : .vertical)
        }
    }

    func setOpacity(_ value: Double) {
        let clamped = min(max(value, 0.3), 1.0)
        theme.backgroundOpacity = clamped
        // ThemeStore persists the value (same defaults key) and pushes it to Ghostty
        ThemeStore.shared.setOpacity(clamped)
        objectWillChange.send()
    }

    func addTab(in directory: String? = nil) {
        let tab = Tab(directory: directory)
        let tabID = tab.id
        // Wire PaneManager callbacks. Look the tab up by ID each time: its index
        // changes when tabs are reordered or earlier ones close.
        tab.paneManager?.onFocusedTitleChange = { [weak self] title in
            guard let self, let i = self.tabs.firstIndex(where: { $0.id == tabID }) else { return }
            let old = self.tabs[i].title
            self.tabs[i].title = title
            if !isCommandTitle(title) {
                self.tabs[i].commandStartedAt = nil
            } else if !isCommandTitle(old) || old != title {
                self.tabs[i].commandStartedAt = Date()
            }
        }
        tab.paneManager?.onFocusedDirectoryChange = { [weak self] dir in
            guard let self, let i = self.tabs.firstIndex(where: { $0.id == tabID }) else { return }
            self.tabs[i].directory = dir
        }

        tab.paneManager?.onActivity = { [weak self] event in
            self?.handleActivity(event, inTab: tabID)
        }

        tab.paneManager?.onLastPaneClosed = { [weak self] in
            guard let self else { return }
            self.closeTab(id: tabID)
        }

        tabs.append(tab)
        activeTabIndex = tabs.count - 1
        focusTerminalInActiveTab()
    }

    func closeTab(id: String) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }

        // Save directory for ⌘⇧T reopen (terminal tabs only)
        if let pm = tabs[index].paneManager {
            let dir = pm.currentDirectory
            if !dir.isEmpty {
                closedTabDirectories.append(dir)
            }
            // Disconnect callbacks before terminating to prevent re-entrant closeTab
            pm.onLastPaneClosed = nil
            pm.rootPane.terminateAll()
        }

        tabs.remove(at: index)

        if tabs.isEmpty {
            addTab()
        } else if activeTabIndex >= tabs.count {
            activeTabIndex = tabs.count - 1
        }
    }

    func reopenClosedTab() {
        guard let dir = closedTabDirectories.popLast() else { return }
        addTab(in: dir)
    }

    var canReopenClosedTab: Bool {
        !closedTabDirectories.isEmpty
    }

    func renameTab(id: String, name: String?) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs[index].customTitle = (name?.isEmpty ?? true) ? nil : name
    }

    // MARK: - Activity

    func handleActivity(_ event: TerminalActivity, inTab tabID: String) {
        guard let index = tabs.firstIndex(where: { $0.id == tabID }) else { return }
        if case let .commandFinished(command, exitCode, duration) = event {
            tabs[index].lastResult = CommandResult(command: command, exitCode: exitCode, duration: duration)
        }
        let defaults = UserDefaults.standard
        let notifyEnabled = defaults.object(forKey: ActivityPolicy.notifyKey) as? Bool ?? true
        let threshold = defaults.object(forKey: ActivityPolicy.thresholdKey) as? Double
            ?? ActivityPolicy.defaultThreshold
        let decision = ActivityPolicy.decide(
            event,
            tabName: tabs[index].tabBarTitle,
            onScreen: isPanelVisible() && index == activeTabIndex,
            notifyEnabled: notifyEnabled,
            threshold: threshold
        )
        if let badge = decision.badge,
           badge.priority >= (tabs[index].activity?.priority ?? -1) {
            tabs[index].activity = badge
        }
        if let note = decision.notification {
            ActivityNotifier.shared.post(title: note.title, body: note.body, tabID: tabID)
        }
    }

    /// Clear the activity dot of the active tab once the user can see it.
    func markActiveTabSeen() {
        guard isPanelVisible(), activeTabIndex >= 0, activeTabIndex < tabs.count,
              tabs[activeTabIndex].activity != nil else { return }
        tabs[activeTabIndex].activity = nil
    }

    /// Select a tab by ID (used when a notification is clicked).
    func selectTab(id: String) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        selectTab(at: index)
    }

    // MARK: - Split Panes

    @discardableResult
    func splitActivePane(axis: Axis) -> Bool {
        guard let tab = activeTab, tab.kind == .terminal, let pm = tab.paneManager else { return false }
        return pm.splitFocusedPane(axis: axis)
    }

    func closeActivePane() {
        guard let tab = activeTab, tab.kind == .terminal, let pm = tab.paneManager else { return }
        pm.closePane(id: pm.focusedPaneID)
        // If last pane closed, onLastPaneClosed callback handles closeTab
    }

    func moveFocusInActiveTab(_ direction: PaneManager.NavigationDirection) {
        guard let tab = activeTab, let pm = tab.paneManager else { return }
        pm.moveFocus(direction)
    }

    // MARK: - Special Tabs

    func openSettings() {
        if let idx = tabs.firstIndex(where: { $0.kind == .settings }) {
            if activeTabIndex == idx {
                closeTab(id: tabs[idx].id)
            } else {
                selectTab(at: idx)
            }
            return
        }
        let tab = Tab(kind: .settings, title: "Settings")
        tabs.append(tab)
        activeTabIndex = tabs.count - 1
    }

    func openHelp() {
        if let idx = tabs.firstIndex(where: { $0.kind == .help }) {
            if activeTabIndex == idx {
                closeTab(id: tabs[idx].id)
            } else {
                selectTab(at: idx)
            }
            return
        }
        let tab = Tab(kind: .help, title: "Help")
        tabs.append(tab)
        activeTabIndex = tabs.count - 1
    }

    func closeSpecialTabs() {
        tabs.removeAll { $0.kind != .terminal }
        if tabs.isEmpty {
            addTab()
        } else if activeTabIndex >= tabs.count {
            activeTabIndex = tabs.count - 1
        }
    }

    // MARK: - Tab Navigation

    func moveTab(from source: Int, to destination: Int) {
        guard source != destination,
              source >= 0, source < tabs.count,
              destination >= 0, destination < tabs.count else { return }
        let tab = tabs.remove(at: source)
        tabs.insert(tab, at: destination)
        // Keep active tab index pointing to the same tab
        if activeTabIndex == source {
            activeTabIndex = destination
        } else if source < activeTabIndex && destination >= activeTabIndex {
            activeTabIndex -= 1
        } else if source > activeTabIndex && destination <= activeTabIndex {
            activeTabIndex += 1
        }
    }

    func selectTab(at index: Int) {
        guard index >= 0, index < tabs.count else { return }
        activeTabIndex = index
        focusTerminalInActiveTab()
    }

    func selectNextTab() {
        guard tabs.count > 1 else { return }
        activeTabIndex = (activeTabIndex + 1) % tabs.count
        focusTerminalInActiveTab()
    }

    func selectPreviousTab() {
        guard tabs.count > 1 else { return }
        activeTabIndex = (activeTabIndex - 1 + tabs.count) % tabs.count
        focusTerminalInActiveTab()
    }

    /// Make the focused pane's terminal view the first responder so it receives keyboard input.
    func focusTerminalInActiveTab() {
        guard let tab = activeTab, let pm = tab.paneManager,
              let backend = pm.focusedBackend else { return }
        let termView = backend.focusableView
        DispatchQueue.main.async {
            termView.window?.makeFirstResponder(termView)
        }
    }

    // MARK: - Tab State Persistence

    private static let savedTabsKey = "savedTabDirectories"
    static let savedSessionKey = "savedTabSessions"
    private static let savedActiveIndexKey = "savedActiveTabIndex"

    /// Save the session: per terminal tab its custom name and split layout
    /// (with each pane's directory). Also keeps the plain directory list.
    func saveTabState() {
        let terminalTabs = tabs.filter { $0.kind == .terminal }
        let dirs = terminalTabs.map { tab -> String in
            let dir = tab.paneManager?.currentDirectory ?? ""
            return dir.isEmpty ? "~" : dir
        }
        let sessions = terminalTabs.compactMap { tab -> SavedTab? in
            guard let pm = tab.paneManager else { return nil }
            return SavedTab(customTitle: tab.customTitle, layout: pm.layout)
        }
        let defaults = UserDefaults.standard
        defaults.set(dirs, forKey: Self.savedTabsKey)
        defaults.set(try? JSONEncoder().encode(sessions), forKey: Self.savedSessionKey)
        // Index among terminal tabs (settings/help aren't restored).
        let active = activeTab.flatMap { a in terminalTabs.firstIndex { $0.id == a.id } } ?? 0
        defaults.set(active, forKey: Self.savedActiveIndexKey)
    }

    /// Restore tabs from saved state or create a default tab.
    private func restoreTabsOrDefault() {
        let defaults = UserDefaults.standard
        // The Settings toggle defaults to on, so an unset key means "restore".
        let restore = defaults.object(forKey: "restoreTabsOnLaunch") as? Bool ?? true
        guard restore else {
            addTab()
            return
        }

        if let data = defaults.data(forKey: Self.savedSessionKey),
           let sessions = try? JSONDecoder().decode([SavedTab].self, from: data),
           !sessions.isEmpty {
            for saved in sessions {
                let dir = saved.layout.firstDirectory
                addTab(in: dir.isEmpty || dir == "~" ? nil : dir)
                let index = tabs.count - 1
                tabs[index].customTitle = saved.customTitle
                tabs[index].paneManager?.restore(saved.layout)
            }
        } else if let dirs = defaults.stringArray(forKey: Self.savedTabsKey), !dirs.isEmpty {
            for dir in dirs {
                addTab(in: dir == "~" ? nil : dir)
            }
        } else {
            addTab()
            return
        }

        let savedIndex = UserDefaults.standard.integer(forKey: Self.savedActiveIndexKey)
        if savedIndex >= 0 && savedIndex < tabs.count {
            activeTabIndex = savedIndex
        }
    }
}
