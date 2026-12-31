import SwiftUI
import AppKit

struct TabBarView: View {
    @ObservedObject var tabManager: TabManager
    @ObservedObject var windowController: WindowController
    @ObservedObject private var themeStore = ThemeStore.shared
    @State private var showTabList = false
    @State private var tabsOverflow = false
    @State private var draggedTabID: String?

    var body: some View {
        HStack(spacing: 0) {
            GeometryReader { outerGeo in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        HStack(spacing: 1) {
                            ForEach(Array(tabManager.tabs.enumerated()), id: \.element.id) { index, tab in
                                TabItemView(
                                    tabID: tab.id,
                                    index: index + 1,
                                    title: tab.tabBarTitle,
                                    kind: tab.kind,
                                    isActive: index == tabManager.activeTabIndex,
                                    hasCustomTitle: tab.customTitle != nil,
                                    activity: tab.activity,
                                    isEditing: Binding(
                                        get: { tabManager.editingTabID == tab.id },
                                        set: { editing in
                                            tabManager.editingTabID = editing ? tab.id : nil
                                        }
                                    ),
                                    onSelect: {
                                        tabManager.selectTab(at: index)
                                    },
                                    onClose: { tabManager.closeTab(id: tab.id) },
                                    onRename: { name in
                                        tabManager.renameTab(id: tab.id, name: name)
                                    },
                                    onHover: { hovered in
                                        tabManager.hoveredTabIndex = hovered ? index : nil
                                    }
                                )
                                .opacity(draggedTabID == tab.id ? 0.4 : 1.0)
                                .onDrag {
                                    draggedTabID = tab.id
                                    return NSItemProvider(object: tab.id as NSString)
                                }
                                .onDrop(of: [.text], delegate: TabDropDelegate(
                                    tabManager: tabManager,
                                    targetTabID: tab.id,
                                    draggedTabID: $draggedTabID
                                ))
                            }
                        }
                        // Extra inset: the bar sits in the panel's rounded bottom-left corner
                        .padding(.leading, 12)
                        .background(GeometryReader { innerGeo in
                            Color.clear.onChange(of: tabManager.tabs.count) {
                                tabsOverflow = innerGeo.size.width > outerGeo.size.width
                            }
                            .onAppear {
                                tabsOverflow = innerGeo.size.width > outerGeo.size.width
                            }
                        })

                        // Spacer to fill remaining width
                        Color.clear
                            .frame(maxWidth: .infinity)
                    }
                    // Fill the bar's height so tabs center vertically (GeometryReader
                    // would otherwise pin its content to the top edge).
                    .frame(minWidth: outerGeo.size.width, minHeight: outerGeo.size.height, alignment: .leading)
                }
            }
            .overlay(DoubleClickCatcher { [weak tabManager] in
                guard let tabManager, tabManager.hoveredTabIndex == nil else { return }
                tabManager.addTab()
            })

            // Toolbar: identical 26×26 hit boxes and one icon size so the glyphs line up
            HStack(spacing: 2) {
                // Tab list button — visible when tabs overflow
                if tabsOverflow {
                    Button(action: { showTabList.toggle() }) {
                        ToolbarIcon(systemName: "chevron.down")
                    }
                    .buttonStyle(.plain)
                    .help("All tabs")
                    .popover(isPresented: $showTabList, arrowEdge: .top) {
                        TabListPopover(tabManager: tabManager, onDismiss: { showTabList = false })
                    }
                }

                Button(action: { tabManager.showFavorites.toggle() }) {
                    ToolbarIcon(systemName: "star", isOn: tabManager.showFavorites)
                }
                .buttonStyle(.plain)
                .help("Favorite folders (⌘⇧O)")
                .popover(isPresented: $tabManager.showFavorites, arrowEdge: .top) {
                    FavoritesPopover(tabManager: tabManager, onDismiss: { tabManager.showFavorites = false })
                        .environment(\.colorScheme, themeStore.current.isLight ? .light : .dark)
                }

                Button(action: { windowController.isPinned.toggle() }) {
                    ToolbarIcon(
                        systemName: windowController.isPinned ? "pin.fill" : "pin",
                        tint: windowController.isPinned ? .yellow.opacity(0.9) : nil,
                        isOn: windowController.isPinned
                    )
                    .rotationEffect(.degrees(windowController.isPinned ? 0 : 45))
                }
                .buttonStyle(.plain)
                .help(windowController.isPinned ? "Unpin (auto-hide on focus loss)" : "Pin (stay visible)")
                .animation(.easeInOut(duration: 0.15), value: windowController.isPinned)

                Button(action: { windowController.toggleMaximize() }) {
                    ToolbarIcon(
                        systemName: windowController.isMaximized
                            ? "arrow.down.right.and.arrow.up.left"
                            : "arrow.up.left.and.arrow.down.right",
                        isOn: windowController.isMaximized
                    )
                }
                .buttonStyle(.plain)
                .help(windowController.isMaximized ? "Restore size (⌘↩)" : "Fill the screen (⌘↩)")

                Button(action: { windowController.openSettings() }) {
                    ToolbarIcon(systemName: "gearshape")
                }
                .buttonStyle(.plain)
                .help("Settings")

                Button(action: { tabManager.addTab() }) {
                    ToolbarIcon(systemName: "plus")
                }
                .buttonStyle(.plain)
                .help("New tab (⌘T)")
            }
            .padding(.leading, 6)
            // Clear of the rounded bottom-right corner and its resize handle
            .padding(.trailing, 16)
        }
        .frame(height: windowController.tabBarHeight)
        .background(
            TerminalBackdrop(store: themeStore, tint: true,
                             shade: themeStore.current.isLight ? 0.06 : 0.22)
        )
        .overlay(alignment: .top) {
            // Hairline separating the terminal from the bar below it
            Rectangle()
                .fill(Color.primary.opacity(0.1))
                .frame(height: 0.5)
        }
        .environment(\.colorScheme, themeStore.current.isLight ? .light : .dark)
        .contentShape(Rectangle())
    }

}

/// Tab-bar toolbar glyph: fixed 26×26 box and a single icon size, so every button
/// shares the same center line regardless of the SF Symbol's own proportions.
struct ToolbarIcon: View {
    let systemName: String
    var tint: Color? = nil
    var isOn: Bool = false
    @State private var isHovered = false

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(tint ?? (isHovered ? .primary : .secondary))
            .frame(width: 26, height: 26)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.primary.opacity(isOn ? 0.1 : (isHovered ? 0.07 : 0)))
            )
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
    }
}

/// Tab label from the terminal title + working directory. Testable free function.
///
/// Ghostty's shell integration sets the title to the cwd at the prompt
/// ("~/Projects/app", "…/a/b/c") and to the command line while it runs.
/// - Prompt → folder name ("app", "~").
/// - Running → "command · folder" (command truncated), e.g. "npm run dev · app".
/// - Bare shell name (no integration yet) → folder if known, else the shell name.
func terminalTabTitle(_ raw: String, directory: String, home: String = NSHomeDirectory()) -> String {
    let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let folder = tabFolderName(directory, home: home)

    if isPathTitle(title) {
        return tabFolderName(title, home: home) ?? title
    }

    if !isCommandTitle(title) {
        return folder ?? (title.isEmpty ? "zsh" : title)
    }

    let maxLength = 28
    let command = title.count > maxLength ? String(title.prefix(maxLength - 1)) + "…" : title
    guard let folder else { return command }
    return "\(command) · \(folder)"
}

/// True when a terminal title is a prompt path ("~/src", "/tmp", "…/a/b").
func isPathTitle(_ title: String) -> Bool {
    title.hasPrefix("/") || title.hasPrefix("~") || title.hasPrefix("…")
}

/// True when a terminal title is a running command line rather than a prompt
/// path or a bare shell name.
func isCommandTitle(_ raw: String) -> Bool {
    let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let shells: Set<String> = ["zsh", "bash", "fish", "sh", "nu", "elvish", "-zsh", "-bash", "-fish", "-sh"]
    return !title.isEmpty && !isPathTitle(title) && !shells.contains(title)
}

/// Last path component for display; "~" for the home directory. Accepts plain
/// paths, "~/…" paths and file:// URLs (OSC 7). Nil when empty.
func tabFolderName(_ path: String, home: String = NSHomeDirectory()) -> String? {
    var p = path.trimmingCharacters(in: .whitespacesAndNewlines)
    if p.hasPrefix("file://"), let url = URL(string: p) { p = url.path }
    while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
    if p.isEmpty { return nil }
    if p == "~" || p == home { return "~" }
    if p == "/" { return "/" }
    return p.split(separator: "/").last.map(String.init) ?? p
}

/// Extract last path component for tab display. Testable free function.
func tabShortTitle(_ title: String) -> String {
    let components = title.split(separator: "/")
    return components.last.map(String.init) ?? title
}

/// Unseen-activity marker: green = command succeeded, red = failed,
/// yellow = the terminal asked for attention (bell / notification).
struct ActivityDot: View {
    let activity: TabActivity
    @ObservedObject private var themeStore = ThemeStore.shared

    private var color: Color {
        let theme = themeStore.current
        switch activity {
        case .succeeded: return theme.ansi(2)
        case .failed: return theme.ansi(1)
        case .attention: return theme.ansi(3)
        }
    }

    private var label: String {
        switch activity {
        case .succeeded: return "Command finished"
        case .failed: return "Command failed"
        case .attention: return "Needs attention"
        }
    }

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 6, height: 6)
            .help(label)
            .accessibilityLabel(label)
    }
}

struct TabItemView: View {
    let tabID: String
    let index: Int
    let title: String
    let kind: Tab.TabKind
    let isActive: Bool
    let hasCustomTitle: Bool
    var activity: TabActivity? = nil
    @Binding var isEditing: Bool
    let onSelect: () -> Void
    let onClose: () -> Void
    let onRename: (String?) -> Void
    let onHover: (Bool) -> Void

    @State private var isHovered = false
    @State private var editText = ""
    @FocusState private var fieldFocused: Bool

    private var icon: String? {
        switch kind {
        case .settings: return "gearshape"
        case .help: return "questionmark.circle"
        case .terminal: return nil
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            // Clickable content area (icon + text + badge)
            HStack(spacing: 4) {
                if let activity {
                    ActivityDot(activity: activity)
                }

                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 10))
                        .foregroundColor(isActive ? .primary : .secondary)
                }

                if isEditing {
                    TextField("Tab name", text: $editText, onCommit: {
                        onRename(editText.isEmpty ? nil : editText)
                        isEditing = false
                    })
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .frame(maxWidth: 120)
                    .focused($fieldFocused)
                    .onExitCommand {
                        isEditing = false
                    }
                    .onChange(of: fieldFocused) {
                        if !fieldFocused {
                            onRename(editText.isEmpty ? nil : editText)
                            isEditing = false
                        }
                    }
                    .onAppear {
                        fieldFocused = true
                    }
                } else {
                    Text(title)
                        .font(.system(size: 11))
                        .foregroundColor(isActive ? .primary : .secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 120)
                }

                if kind == .terminal && index <= 9 {
                    Text("⌘\(index)")
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundColor(.secondary.opacity(0.5))
                }
            }
            .contentShape(Rectangle())
            .overlay(MouseDownOverlay(
                action: { onSelect() },
                doubleAction: kind == .terminal ? {
                    editText = hasCustomTitle ? title : ""
                    isEditing = true
                } : nil
            ))

            // Close button — separate from tap gesture area
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(.secondary)
                    .frame(width: 14, height: 14)
                    .background(
                        Circle()
                            .fill(Color.primary.opacity(isHovered ? 0.1 : 0))
                    )
            }
            .buttonStyle(.plain)
            .opacity(isHovered || isActive ? 1 : 0.3)
            .allowsHitTesting(isHovered || isActive)
        }
        .padding(.horizontal, 10)
        .frame(height: 26)  // same height as the toolbar buttons → shared center line
        .contentShape(Rectangle())
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isActive ? Color.primary.opacity(0.1) : (isHovered ? Color.primary.opacity(0.05) : Color.clear))
        )
        .onHover { hovering in
            isHovered = hovering
            onHover(hovering)
        }
    }
}

// MARK: - MouseDown handler for instant tab clicks

/// Transparent NSView overlay that fires actions on mouseDown.
/// Single click calls `action`, double click calls `doubleAction`.
struct MouseDownOverlay: NSViewRepresentable {
    let action: () -> Void
    let doubleAction: (() -> Void)?

    func makeNSView(context: Context) -> MouseDownNSView {
        let v = MouseDownNSView()
        v.action = action
        v.doubleAction = doubleAction
        return v
    }

    func updateNSView(_ v: MouseDownNSView, context: Context) {
        v.action = action
        v.doubleAction = doubleAction
    }
}

final class MouseDownNSView: NSView {
    var action: (() -> Void)?
    var doubleAction: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        if event.clickCount >= 2, let doubleAction {
            doubleAction()
        } else {
            action?()
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

// MARK: - Double-click catcher (pass-through overlay using event monitor)

/// Detects double-clicks anywhere in its bounds without blocking other events.
/// Uses a local event monitor so buttons and tabs underneath still work.
struct DoubleClickCatcher: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> DoubleClickNSView {
        let v = DoubleClickNSView()
        v.onDoubleClick = action
        return v
    }

    func updateNSView(_ v: DoubleClickNSView, context: Context) {
        v.onDoubleClick = action
    }
}

final class DoubleClickNSView: NSView {
    var onDoubleClick: (() -> Void)?
    private var monitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil && monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                guard let self, event.clickCount >= 2 else { return event }
                let loc = self.convert(event.locationInWindow, from: nil)
                guard self.bounds.contains(loc) else { return event }
                // Only fire on empty space — skip if another interactive view handles this click.
                // Walk up the hit view hierarchy checking for known interactive types
                // or SwiftUI gesture recognizers (installed by .onTapGesture on tab items).
                let winLoc = event.locationInWindow
                if let hitView = self.window?.contentView?.hitTest(winLoc) {
                    var current: NSView? = hitView
                    var depth = 0
                    // Walk up ~20 levels — enough to find SwiftUI gesture recognizers
                    // on tab items without reaching high-level views (e.g. dismiss gesture)
                    while let v = current, depth < 20 {
                        if v is MouseDownNSView || v is NSButton || v is NSTextField {
                            return event
                        }
                        if v.gestureRecognizers.contains(where: { $0 is NSClickGestureRecognizer }) {
                            return event
                        }
                        current = v.superview
                        depth += 1
                    }
                }
                self.onDoubleClick?()
                return event
            }
        } else if window == nil, let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    deinit {
        if let m = monitor { NSEvent.removeMonitor(m) }
    }
}

// MARK: - Tab list popover

struct TabListPopover: View {
    @ObservedObject var tabManager: TabManager
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(tabManager.tabs.enumerated()), id: \.element.id) { index, tab in
                HStack(spacing: 8) {
                    if tab.kind != .terminal {
                        Image(systemName: tab.kind == .settings ? "gearshape" : "questionmark.circle")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                    }

                    Text(tab.tabBarTitle)
                        .font(.system(size: 12))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundColor(index == tabManager.activeTabIndex ? .primary : .secondary)

                    Spacer()

                    Button(action: {
                        tabManager.closeTab(id: tab.id)
                        if tabManager.tabs.count <= 1 { onDismiss() }
                    }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(.secondary)
                            .frame(width: 16, height: 16)
                            .background(Circle().fill(Color.primary.opacity(0.05)))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(index == tabManager.activeTabIndex ? Color.primary.opacity(0.08) : Color.clear)
                )
                .onTapGesture {
                    tabManager.selectTab(at: index)
                    onDismiss()
                }
            }
        }
        .padding(6)
        .frame(minWidth: 180)
    }
}

// MARK: - Tab drag & drop

struct TabDropDelegate: DropDelegate {
    let tabManager: TabManager
    let targetTabID: String
    @Binding var draggedTabID: String?

    func performDrop(info: DropInfo) -> Bool {
        draggedTabID = nil
        return true
    }

    func dropEntered(info: DropInfo) {
        guard let draggedID = draggedTabID, draggedID != targetTabID else { return }
        guard let from = tabManager.tabs.firstIndex(where: { $0.id == draggedID }),
              let to = tabManager.tabs.firstIndex(where: { $0.id == targetTabID }) else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            tabManager.moveTab(from: from, to: to)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func validateDrop(info: DropInfo) -> Bool {
        draggedTabID != nil
    }
}
