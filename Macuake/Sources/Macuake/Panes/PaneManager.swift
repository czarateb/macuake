import Foundation
import SwiftUI
import os.log

final class PaneManager: ObservableObject {
    @Published var rootPane: PaneNode
    @Published var focusedPaneID: String {
        // The tab shows the focused pane's title/cwd: refresh it when focus moves.
        didSet {
            guard focusedPaneID != oldValue, let instance = instances[focusedPaneID] else { return }
            onFocusedTitleChange?(instance.currentTitle)
            if !instance.currentDirectory.isEmpty {
                onFocusedDirectoryChange?(instance.currentDirectory)
            }
        }
    }

    /// Called when the focused pane's title changes.
    var onFocusedTitleChange: ((String) -> Void)?
    /// Called when the focused pane's directory changes.
    var onFocusedDirectoryChange: ((String) -> Void)?
    /// Called for activity in any pane (focused or not): command finished, bell, notification.
    var onActivity: ((TerminalActivity) -> Void)?
    /// Called when the last pane is closed.
    var onLastPaneClosed: (() -> Void)?

    init(directory: String? = nil) {
        let instance = TerminalInstance()
        let id = generateShortID()
        self.rootPane = .leaf(id: id, backend: instance.backend)
        self.focusedPaneID = id
        setupCallbacks(for: id, instance: instance)
        instance.startShell(in: directory)
        // Keep instance alive — stored via backend reference
        instances[id] = instance
    }

    /// Tracks TerminalInstance per pane for lifecycle (title, directory, process exit)
    private var instances: [String: TerminalInstance] = [:]

    var focusedInstance: TerminalInstance? {
        instances[focusedPaneID]
    }

    func instance(for paneID: String) -> TerminalInstance? {
        instances[paneID]
    }

    var focusedBackend: TerminalBackend? {
        rootPane.backend(for: focusedPaneID)
    }

    /// Leaf IDs that are terminal sessions (every pane is a terminal).
    var terminalLeafIDs: [String] {
        rootPane.leafIDs
    }

    var currentDirectory: String {
        focusedInstance?.currentDirectory ?? ""
    }

    // MARK: - Split (native Ghostty surfaces)

    @discardableResult
    func splitPane(id: String, axis: Axis, ratio: CGFloat = 0.5, workingDirectory: String? = nil) -> Bool {
        guard let sourceBackend = rootPane.backend(for: id),
              let newBackend = sourceBackend.createSplitBackend(workingDirectory: workingDirectory) else {
            os_log(.error, "Failed to create split surface")
            return false
        }
        let newInstance = TerminalInstance(existingBackend: newBackend)

        let newPaneID = generateShortID()
        instances[newPaneID] = newInstance
        setupCallbacks(for: newPaneID, instance: newInstance)

        rootPane = splitNode(rootPane, targetID: id, axis: axis, newBackend: newBackend, newPaneID: newPaneID, ratio: ratio)
        focusedPaneID = newPaneID
        return true
    }

    @discardableResult
    func splitFocusedPane(axis: Axis, ratio: CGFloat = 0.5) -> Bool {
        splitPane(id: focusedPaneID, axis: axis, ratio: ratio)
    }

    // MARK: - Session layout

    /// Split structure and per-pane directories, for saving the session.
    var layout: PaneLayout {
        func build(_ node: PaneNode) -> PaneLayout {
            switch node {
            case .leaf(let id, _):
                let dir = FavoritesStore.normalize(instances[id]?.currentDirectory ?? "")
                return .leaf(directory: dir)
            case .split(_, let axis, let first, let second, let ratio):
                return .split(vertical: axis == .vertical, ratio: Double(ratio),
                              first: build(first), second: build(second))
            }
        }
        return build(rootPane)
    }

    /// Recreate a saved layout. Call on a fresh manager whose single pane was
    /// started in `layout.firstDirectory`.
    func restore(_ layout: PaneLayout) {
        let rootID = focusedPaneID
        func apply(_ node: PaneLayout, to paneID: String) {
            guard case let .split(vertical, ratio, first, second) = node else { return }
            let dir = second.firstDirectory
            guard splitPane(id: paneID, axis: vertical ? .vertical : .horizontal,
                            ratio: CGFloat(min(max(ratio, 0.1), 0.9)),
                            workingDirectory: dir.isEmpty ? nil : dir) else { return }
            let newPaneID = focusedPaneID
            apply(first, to: paneID)
            apply(second, to: newPaneID)
        }
        apply(layout, to: rootID)
        focusedPaneID = rootID
    }

    // MARK: - Close

    @discardableResult
    func closePane(id: String) -> Bool {
        if case .leaf(let leafID, let backend) = rootPane, leafID == id {
            backend.terminate()
            instances.removeValue(forKey: id)
            onLastPaneClosed?()
            return false
        }

        if let newRoot = removeNode(rootPane, targetID: id) {
            rootPane = newRoot
            instances.removeValue(forKey: id)
            if !rootPane.leafIDs.contains(focusedPaneID) {
                // Prefer a terminal pane; fall back to any leaf only if none remain.
                focusedPaneID = terminalLeafIDs.first ?? rootPane.leafIDs.first!
            }
            return true
        }
        return true
    }

    // MARK: - Resize

    /// Update the ratio of a specific split node.
    func updateSplitRatio(splitID: String, ratio: CGFloat) {
        rootPane = updateRatio(rootPane, splitID: splitID, ratio: ratio)
    }

    /// Resize the split containing the focused pane by a delta amount.
    /// Positive delta increases the focused pane's share.
    func resizeFocusedSplit(delta: CGFloat) {
        guard let splitID = parentSplitID(of: focusedPaneID, in: rootPane) else { return }
        if case .split(_, _, let first, _, let ratio) = findSplit(splitID, in: rootPane) ?? rootPane {
            let isInFirst = first.leafIDs.contains(focusedPaneID)
            let newRatio = isInFirst ? ratio + delta : ratio - delta
            rootPane = updateRatio(rootPane, splitID: splitID, ratio: newRatio)
        }
    }

    /// Set all split ratios to 0.5 (equalize).
    func equalizeSplits() {
        rootPane = equalizeRatios(rootPane)
    }

    /// Find a split node by ID.
    private func findSplit(_ splitID: String, in node: PaneNode) -> PaneNode? {
        switch node {
        case .leaf:
            return nil
        case .split(let id, _, let first, let second, _):
            if id == splitID { return node }
            return findSplit(splitID, in: first) ?? findSplit(splitID, in: second)
        }
    }

    // MARK: - Navigation

    enum NavigationDirection {
        case next, previous
    }

    func moveFocus(_ direction: NavigationDirection) {
        let leaves = terminalLeafIDs  // never focus a preview pane
        guard leaves.count > 1, let currentIndex = leaves.firstIndex(of: focusedPaneID) else { return }
        switch direction {
        case .next:
            focusedPaneID = leaves[(currentIndex + 1) % leaves.count]
        case .previous:
            focusedPaneID = leaves[(currentIndex - 1 + leaves.count) % leaves.count]
        }
    }

    // MARK: - Callbacks

    private func setupCallbacks(for paneID: String, instance: TerminalInstance) {
        instance.onTitleChange = { [weak self] title in
            Task { @MainActor in
                guard let self else { return }
                if self.focusedPaneID == paneID {
                    self.onFocusedTitleChange?(title)
                }
            }
        }

        instance.onDirectoryChange = { [weak self] dir in
            Task { @MainActor in
                guard let self else { return }
                if self.focusedPaneID == paneID {
                    self.onFocusedDirectoryChange?(dir)
                }
            }
        }

        instance.onCommandFinished = { [weak self, weak instance] exitCode, duration in
            Task { @MainActor in
                let command = instance?.lastCommand ?? ""
                self?.onActivity?(.commandFinished(command: command, exitCode: exitCode, duration: duration))
            }
        }

        instance.onBell = { [weak self] in
            Task { @MainActor in self?.onActivity?(.bell) }
        }

        instance.onDesktopNotification = { [weak self] title, body in
            Task { @MainActor in self?.onActivity?(.notification(title: title, body: body)) }
        }

        instance.onProcessTerminated = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.closePane(id: paneID)
            }
        }

        instance.onResizeSplit = { [weak self] delta in
            Task { @MainActor in
                guard let self else { return }
                self.resizeFocusedSplit(delta: delta)
            }
        }

        instance.onEqualizeSplits = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.equalizeSplits()
            }
        }
    }
}
