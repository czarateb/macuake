import AppKit
import SwiftUI
import KeyboardShortcuts

enum PanelState: Equatable {
    case hidden
    case visible
}

@MainActor
final class WindowController: ObservableObject {
    let panel: TerminalPanel
    let tabManager: TabManager

    @Published var state: PanelState = .hidden
    /// Whether the terminal content is on screen. Follows `state`, except that
    /// it stays true while the hide animation plays.
    @Published private(set) var isContentShown = false
    /// Invalidates the completion of an animation that was superseded.
    private var animationGeneration = 0
    @Published var isPinned: Bool = false
    @Published var displayID: Int = 0
    @Published var widthPercent: Int = 75
    @Published var heightPercent: Int = 50
    @Published var panelWidth: CGFloat = 0
    /// The terminal background covers the menu bar strip too, so the panel comes out
    /// of the top edge of the screen instead of floating below the menu bar.
    /// (The panel's window level is already above the menu bar.)
    @Published var coversMenuBar: Bool {
        didSet { UserDefaults.standard.set(coversMenuBar, forKey: Self.coversMenuBarKey) }
    }
    static let coversMenuBarKey = "coverMenuBar"
    /// Size (width %, height %) to go back to when un-maximizing; nil when not maximized.
    @Published private(set) var sizeBeforeMaximize: (width: Int, height: Int)?

    var isMaximized: Bool { sizeBeforeMaximize != nil }

    private var previousApp: NSRunningApplication?
    private var resignObserver: Any?
    private var appSwitchObserver: Any?
    private var screenObserver: Any?
    private var keyMonitor: Any?
    private var clickMonitor: Any?
    private var middleClickMonitor: Any?
    private var scrollMonitor: Any?

    // show() reveals the panel on the next main-queue turn; true until then.
    private var showPending = false

    // Debounce: ignore resign/appSwitch hide triggers briefly after show()
    private var showTimestamp: Date = .distantPast

    // Suppress auto-hide while switching Dock activation policy (which deactivates the app)
    private var isChangingActivationPolicy = false

    // Set when the panel is hidden because focus left it (resign / app switch /
    // outside click). Lets applicationShouldHandleReopen tell a Dock click that
    // hid the panel apart from one that should re-open it.
    private var defocusHidePending = false
    private var defocusHideGeneration = 0

    // Scroll wheel state for tab switching
    private var scrollAccumulator: CGFloat = 0
    private var lastScrollTime: Date = .distantPast

    // Persisted
    @AppStorage("terminalWidthPercent") private var savedWidthPercent: Int = 75
    @AppStorage("terminalHeightPercent") private var savedHeightPercent: Int = 50
    @AppStorage("selectedDisplayID") private var savedDisplayID: Int = 0

    // MARK: - Sizes

    /// Cached width — set before animation so only height animates (slide down).
    var cachedWidth: CGFloat = 0

    var terminalSize: CGSize {
        let screen = resolvedScreen.frame
        let width = screen.width * CGFloat(widthPercent) / 100.0
        let height = screen.height * CGFloat(heightPercent) / 100.0
        return CGSize(width: max(width, 300), height: max(height, 150))
    }

    // MARK: - Init

    init() {
        let panel = TerminalPanel(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 400),
            styleMask: [],
            backing: .buffered,
            defer: true
        )
        self.panel = panel
        self.tabManager = TabManager()
        self.coversMenuBar = UserDefaults.standard.object(forKey: Self.coversMenuBarKey) as? Bool ?? true

        self.displayID = savedDisplayID
        self.widthPercent = savedWidthPercent
        self.heightPercent = savedHeightPercent

        tabManager.isPanelVisible = { [weak self] in self?.state == .visible }

        setupContentView()
        setupObservers()
        setupKeyMonitor()
        setupClickMonitor()
        setupMiddleClickMonitor()
        setupScrollMonitor()

        // Panel is always visible at top of screen — SwiftUI content animates inside
        repositionPanel()
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
    }

    deinit {
        if let obs = resignObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let obs = appSwitchObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
        if let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let monitor = clickMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let monitor = middleClickMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let monitor = scrollMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    private func setupContentView() {
        let rootView = PanelContentView(
            tabManager: tabManager,
            windowController: self
        )
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.autoresizingMask = [.width, .height]
        hostingView.wantsLayer = true // show/hide animations run on this layer
        panel.contentView = hostingView
    }

    // MARK: - Panel positioning (fixed frame, no animation)

    func repositionPanel() {
        let screen = resolvedScreen.frame
        panel.setFrame(NSRect(
            x: screen.origin.x,
            y: screen.origin.y,
            width: screen.width,
            height: screen.height
        ), display: true)
        panelWidth = screen.width
    }

    /// Apply the "Show icon in Dock" setting. Switching activation policy
    /// deactivates the app, which would otherwise trip the auto-hide observers and
    /// collapse the panel — suppress that, and keep the panel up if it was visible.
    func applyDockIconPolicy() {
        let show = UserDefaults.standard.bool(forKey: DockIconPolicy.key)
        let wasVisible = (state == .visible)
        isChangingActivationPolicy = true
        NSApp.setActivationPolicy(show ? .regular : .accessory)
        if wasVisible {
            showTimestamp = Date()
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.isChangingActivationPolicy = false
        }
    }

    /// Hide because focus left the panel (resign / app switch / outside click).
    /// Flags the hide so a Dock-icon click that caused it isn't immediately
    /// re-opened by applicationShouldHandleReopen; the flag clears next run-loop.
    func performDefocusHide() {
        defocusHidePending = true
        // Clear only after the Dock reopen has had its chance to consume the flag.
        // (Diagnostics showed reopen fires on a *later* run-loop than this hide, so
        // clearing on the next tick was too early.) Generation-guarded so a newer
        // defocus-hide isn't cleared by an older timer. Only matters for the
        // click-away-elsewhere case where no reopen follows.
        defocusHideGeneration += 1
        let gen = defocusHideGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self, self.defocusHideGeneration == gen else { return }
            self.defocusHidePending = false
        }
        hide()
    }

    /// True (and clears the flag) if the panel was just hidden by a defocus this
    /// event cycle — a Dock click that caused it should not re-open the panel.
    func consumeDefocusHide() -> Bool {
        defer { defocusHidePending = false }
        return defocusHidePending
    }

    // MARK: - Observers

    private func setupObservers() {
        resignObserver = NotificationCenter.default.addObserver(
            forName: .panelDidResignKey,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                guard !self.isChangingActivationPolicy else { return }
                guard Date().timeIntervalSince(self.showTimestamp) > 0.3 else { return }
                if self.state == .visible && !self.isPinned {
                    self.performDefocusHide()
                }
            }
        }

        appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self else { return }
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            Task { @MainActor in
                guard !self.isChangingActivationPolicy else { return }
                guard Date().timeIntervalSince(self.showTimestamp) > 0.3 else { return }
                if app.bundleIdentifier != Bundle.main.bundleIdentifier,
                   self.state == .visible {
                    if self.isPinned {
                        // Pinned: stay visible but release keyboard focus
                        self.panel.resignKey()
                    } else {
                        self.performDefocusHide()
                    }
                }
            }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.repositionPanel()
            }
        }
    }

    // MARK: - Key Monitor (layout-independent, Chrome-style)

    private static let kVK_Tab: UInt16 = 48
    private static let kVK_T: UInt16 = 17
    private static let kVK_W: UInt16 = 13
    private static let kVK_Comma: UInt16 = 43
    private static let kVK_P: UInt16 = 35
    private static let kVK_LeftBracket: UInt16 = 33
    private static let kVK_RightBracket: UInt16 = 30
    private static let kVK_D: UInt16 = 2
    private static let kVK_F: UInt16 = 3
    private static let kVK_G: UInt16 = 5
    private static let kVK_O: UInt16 = 31
    private static let kVK_Return: UInt16 = 36
    private static let kVK_1: UInt16 = 18
    private static let kVK_2: UInt16 = 19
    private static let kVK_3: UInt16 = 20
    private static let kVK_4: UInt16 = 21
    private static let kVK_5: UInt16 = 23
    private static let kVK_6: UInt16 = 22
    private static let kVK_7: UInt16 = 26
    private static let kVK_8: UInt16 = 28
    private static let kVK_9: UInt16 = 25

    private static let digitKeyCodes: [UInt16: Int] = [
        kVK_1: 1, kVK_2: 2, kVK_3: 3, kVK_4: 4, kVK_5: 5,
        kVK_6: 6, kVK_7: 7, kVK_8: 8, kVK_9: 9,
    ]

    private func setupKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isKeyWindow else { return event }
            let cmd = event.modifierFlags.contains(.command)
            let shift = event.modifierFlags.contains(.shift)
            let ctrl = event.modifierFlags.contains(.control)
            let key = event.keyCode

            // Ctrl+Tab / Ctrl+Shift+Tab → next/prev tab
            if ctrl && key == Self.kVK_Tab {
                if shift {
                    self.tabManager.selectPreviousTab()
                } else {
                    self.tabManager.selectNextTab()
                }
                return nil
            }

            guard cmd else { return event }

            // Configurable next/prev tab shortcuts (via KeyboardShortcuts recorder)
            if self.eventMatchesShortcut(event, for: .nextTab) {
                self.tabManager.selectNextTab()
                return nil
            }
            if self.eventMatchesShortcut(event, for: .previousTab) {
                self.tabManager.selectPreviousTab()
                return nil
            }

            // ⌘1-8 → select tab N, ⌘9 → last tab (Chrome behavior)
            if !shift, let digit = Self.digitKeyCodes[key] {
                if digit == 9 {
                    self.tabManager.selectTab(at: self.tabManager.tabs.count - 1)
                } else {
                    self.tabManager.selectTab(at: digit - 1)
                }
                return nil
            }

            switch key {
            case Self.kVK_T where shift:
                // ⌘⇧T → reopen last closed tab
                self.tabManager.reopenClosedTab()
                return nil
            case Self.kVK_T where !shift:
                self.tabManager.addTab()
                return nil
            case Self.kVK_W where !shift:
                // ⌘W → close focused pane (if split) or close tab
                if let tab = self.tabManager.activeTab, tab.kind == .terminal,
                   let pm = tab.paneManager, pm.rootPane.leafCount > 1 {
                    self.tabManager.closeActivePane()
                } else if let tab = self.tabManager.activeTab {
                    self.tabManager.closeTab(id: tab.id)
                }
                return nil
            case Self.kVK_D where !shift:
                // ⌘D → split horizontal (side by side)
                self.tabManager.splitActivePane(axis: .horizontal)
                return nil
            case Self.kVK_D where shift:
                // ⌘⇧D → split vertical (top/bottom)
                self.tabManager.splitActivePane(axis: .vertical)
                return nil
            case Self.kVK_P where shift:
                // ⌘⇧P → toggle pin
                self.isPinned.toggle()
                return nil
            case Self.kVK_Comma where !shift:
                self.openSettings()
                return nil
            case Self.kVK_LeftBracket where !shift:
                // ⌘[ → previous pane
                self.tabManager.moveFocusInActiveTab(.previous)
                return nil
            case Self.kVK_RightBracket where !shift:
                // ⌘] → next pane
                self.tabManager.moveFocusInActiveTab(.next)
                return nil
            case Self.kVK_F where shift:
                // ⌘⇧F → new tab in the front Finder window's folder
                self.finderIntegration?.openTabInFrontFinderWindow()
                return nil
            case Self.kVK_F where !shift:
                // ⌘F → show find bar
                self.tabManager.activeTab?.instance?.backend.showFindBar()
                return nil
            case Self.kVK_G where !shift:
                // ⌘G → find next
                self.tabManager.activeTab?.instance?.backend.findNext()
                return nil
            case Self.kVK_G where shift:
                // ⌘⇧G → find previous
                self.tabManager.activeTab?.instance?.backend.findPrevious()
                return nil
            case Self.kVK_Return where !shift:
                // ⌘↩ → toggle full screen size
                self.toggleMaximize()
                return nil
            case Self.kVK_O where shift:
                // ⌘⇧O → favorite folders
                self.tabManager.showFavorites.toggle()
                return nil
            default:
                break
            }

            return event
        }
    }

    private func eventMatchesShortcut(_ event: NSEvent, for name: KeyboardShortcuts.Name) -> Bool {
        guard let shortcut = KeyboardShortcuts.getShortcut(for: name) else { return false }
        let keyMatch = event.keyCode == UInt16(shortcut.carbonKeyCode)
        let modMatch = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting(.numericPad)
            .subtracting(.function)
            == shortcut.modifiers.intersection(.deviceIndependentFlagsMask)
        return keyMatch && modMatch
    }

    // MARK: - Mouse Monitors

    private func setupClickMonitor() {
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                if self.state == .visible && !self.isPinned {
                    self.performDefocusHide()
                }
            }
        }
    }

    /// Middle click on tab → close that tab (Chrome behavior)
    private func setupMiddleClickMonitor() {
        middleClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown) { [weak self] event in
            guard let self, self.panel.isKeyWindow, event.buttonNumber == 2 else { return event }

            if let hoveredIndex = self.tabManager.hoveredTabIndex,
               hoveredIndex < self.tabManager.tabs.count {
                let tab = self.tabManager.tabs[hoveredIndex]
                self.tabManager.closeTab(id: tab.id)
            }
            return nil
        }
    }

    /// Scroll wheel on tab bar area → switch tabs (Chrome behavior)
    private func setupScrollMonitor() {
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, self.panel.isKeyWindow, self.state == .visible else { return event }

            // Only handle scroll when mouse is in the tab bar area (bottom of the terminal)
            let mouse = NSEvent.mouseLocation
            let screen = self.resolvedScreen
            let menuBarHeight = self.menuBarHeight
            let termWidth = self.terminalSize.width
            let termX = screen.frame.midX - termWidth / 2
            let terminalTop = screen.frame.maxY - menuBarHeight
            let tabBarBottom = terminalTop - self.terminalSize.height
            let tabBarTop = tabBarBottom + self.tabBarHeight

            let inTabBar = mouse.y >= tabBarBottom && mouse.y <= tabBarTop
                    && mouse.x >= termX && mouse.x <= termX + termWidth
            guard inTabBar else {
                return event
            }

            // Debounce: reset accumulator after 500ms gap
            let now = Date()
            if now.timeIntervalSince(self.lastScrollTime) > 0.5 {
                self.scrollAccumulator = 0
            }
            self.lastScrollTime = now

            // Use deltaY (vertical scroll) for tab switching
            self.scrollAccumulator += event.scrollingDeltaY

            let threshold: CGFloat = 15
            if self.scrollAccumulator > threshold {
                self.tabManager.selectPreviousTab()
                self.scrollAccumulator = 0
            } else if self.scrollAccumulator < -threshold {
                self.tabManager.selectNextTab()
                self.scrollAccumulator = 0
            }

            return nil // consume scroll event in tab bar
        }
    }

    // MARK: - Toggle

    func toggle() {
        if showPending {
            // Toggled again before the reveal ran (rapid hotkey presses): cancel it.
            showPending = false
            panel.ignoresMouseEvents = true
            if let prev = previousApp, !prev.isTerminated { prev.activate() }
        } else if state == .hidden {
            show()
        } else if state == .visible {
            hide()
        }
    }

    func show() {
        guard state == .hidden, !showPending else { return }
        showTimestamp = Date()
        previousApp = NSWorkspace.shared.frontmostApplication

        repositionPanel()

        // Fix width before animation so only height slides
        cachedWidth = terminalSize.width

        panel.ignoresMouseEvents = false
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        // Defer animation by one run loop tick so the SwiftUI hosting view
        // picks up the new panel frame. Without this, switching monitors
        // shows content sized/centered for the previous screen.
        // Unit tests reveal synchronously (they can't yield the main queue).
        showPending = true
        let reveal = { [self] in
            guard showPending else { return } // cancelled by toggle()
            showPending = false
            // Lay the content out at full size at once; Core Animation does the motion.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                state = .visible
                isContentShown = true
            }
            animatePanel(showing: true)

            tabManager.focusTerminalInActiveTab()
            tabManager.markActiveTabSeen()
        }
        if GhosttyApp.isTestEnvironment {
            reveal()
        } else {
            DispatchQueue.main.async(execute: reveal)
        }

        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    func hide() {
        guard state == .visible else { return }

        state = .hidden
        panel.ignoresMouseEvents = true
        // Content stays on screen until the hide animation finishes.
        animatePanel(showing: false)

        // After animation settles (or immediately) — activate previous app
        let delay = PanelAnimation.current == .none ? 0.05 : 0.3
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.state == .hidden else { return }
            if let prev = self.previousApp, !prev.isTerminated {
                prev.activate()
            }
        }
    }

    // MARK: - Show / hide animation

    private func animatePanel(showing: Bool) {
        animationGeneration += 1
        let generation = animationGeneration
        let finish = { [weak self] in
            guard let self, self.animationGeneration == generation else { return }
            if let layer = self.panel.contentView?.layer { PanelAnimator.reset(layer) }
            if !showing {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { self.isContentShown = false }
            }
        }

        let style = PanelAnimation.current
        guard !GhosttyApp.isTestEnvironment, style != .none,
              let view = panel.contentView, let layer = view.layer else {
            finish()
            return
        }
        let screen = resolvedScreen
        let topInset = max(screen.frame.maxY - screen.visibleFrame.maxY, screen.safeAreaInsets.top)
        // Covering: the menu bar strip is part of the terminal, so the
        // animations start at the very top of the screen.
        let geometry = PanelAnimationGeometry(
            bounds: view.bounds,
            topInset: coversMenuBar ? 0 : topInset,
            terminalHeight: terminalSize.height + (coversMenuBar ? topInset : 0)
        )
        PanelAnimator.run(style, showing: showing, on: layer, geometry: geometry) {
            DispatchQueue.main.async(execute: finish)
        }
    }

    // MARK: - Resize (percent-based, no animation to avoid jitter)

    /// Toggle between the saved size and the whole screen. Temporary: the saved
    /// size isn't touched, and resizing by hand ends the maximized state.
    func toggleMaximize() {
        let animate = PanelAnimation.current != .none
        let change = { [self] in
            if let previous = sizeBeforeMaximize {
                widthPercent = previous.width
                heightPercent = previous.height
                sizeBeforeMaximize = nil
            } else {
                sizeBeforeMaximize = (widthPercent, heightPercent)
                widthPercent = 100
                heightPercent = 100
            }
            cachedWidth = terminalSize.width
        }
        if animate {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.9), change)
        } else {
            change()
        }
    }

    func updateHeightByDelta(_ pixelHeight: CGFloat) {
        sizeBeforeMaximize = nil
        let screen = resolvedScreen.frame
        let pct = Int((pixelHeight / screen.height) * 100)
        let clamped = min(max(pct, 20), 100)
        heightPercent = clamped
        savedHeightPercent = clamped
    }

    func updateWidthByDelta(_ pixelWidth: CGFloat) {
        sizeBeforeMaximize = nil
        let screen = resolvedScreen.frame
        let pct = Int((pixelWidth / screen.width) * 100)
        let clamped = min(max(pct, 30), 100)
        widthPercent = clamped
        savedWidthPercent = clamped
        cachedWidth = terminalSize.width
    }

    func setWidthPercent(_ percent: Int) {
        sizeBeforeMaximize = nil
        widthPercent = min(max(percent, 30), 100)
        savedWidthPercent = widthPercent
        cachedWidth = terminalSize.width
    }

    func setHeightPercent(_ percent: Int) {
        sizeBeforeMaximize = nil
        heightPercent = min(max(percent, 20), 100)
        savedHeightPercent = heightPercent
    }

    func setDisplayID(_ id: Int) {
        displayID = id
        savedDisplayID = id
    }

    /// Height of the macOS menu bar (or notch safe area) on the target screen; 0 when hidden.
    var menuBarHeight: CGFloat {
        let screen = resolvedScreen
        return max(screen.frame.maxY - screen.visibleFrame.maxY, screen.safeAreaInsets.top)
    }

    static let defaultTabBarHeight: CGFloat = 36

    /// Bottom tab bar height. Matches the menu-bar strip when the terminal covers the menu bar,
    /// so both bars read as the same chrome; falls back to 36 pt without a visible menu bar.
    var tabBarHeight: CGFloat {
        Self.tabBarHeight(coversMenuBar: coversMenuBar, menuBarHeight: menuBarHeight)
    }

    nonisolated static func tabBarHeight(coversMenuBar: Bool, menuBarHeight: CGFloat) -> CGFloat {
        coversMenuBar ? max(defaultTabBarHeight, menuBarHeight) : defaultTabBarHeight
    }

    var resolvedScreen: NSScreen {
        if displayID == 0 {
            let mouse = NSEvent.mouseLocation
            for screen in NSScreen.screens {
                if screen.frame.contains(mouse) {
                    return screen
                }
            }
            return NSScreen.main ?? NSScreen.screens[0]
        }
        let targetID = CGDirectDisplayID(displayID)
        for screen in NSScreen.screens {
            if let screenID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
               screenID == targetID {
                return screen
            }
        }
        return NSScreen.main ?? NSScreen.screens[0]
    }

    // MARK: - Settings / Help (as tabs)

    func openSettings() {
        tabManager.openSettings()
        if state == .hidden { show() }
    }

    func openHelp() {
        tabManager.openHelp()
        if state == .hidden { show() }
    }

    /// Open a new tab in `directory` and show the panel (Finder integration).
    func openTab(in directory: String) {
        tabManager.addTab(in: directory)
        if state == .hidden { show() }
    }

    /// Set by AppDelegate; handles ⌘⇧F.
    var finderIntegration: FinderIntegration?

    /// Bring a tab to the front (from a notification click).
    func revealTab(id: String) {
        tabManager.selectTab(id: id)
        if state == .hidden { show() }
    }
}
