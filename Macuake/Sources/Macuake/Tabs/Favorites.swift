import SwiftUI

/// Favorite directories: open a new tab in one of them from the tab bar (☆ / ⌘⇧O).
@MainActor
final class FavoritesStore: ObservableObject {
    static let shared = FavoritesStore()
    static let key = "favoriteDirectories"

    @Published private(set) var directories: [String]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.directories = defaults.stringArray(forKey: Self.key) ?? []
    }

    /// Plain path for a directory reported by the shell (it may be a file:// URL).
    nonisolated static func normalize(_ path: String) -> String {
        var p = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if p.hasPrefix("file://"), let url = URL(string: p) { p = url.path }
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }

    func contains(_ path: String) -> Bool {
        directories.contains(Self.normalize(path))
    }

    func add(_ path: String) {
        let p = Self.normalize(path)
        guard !p.isEmpty, !directories.contains(p) else { return }
        directories.append(p)
        save()
    }

    func remove(_ path: String) {
        directories.removeAll { $0 == Self.normalize(path) }
        save()
    }

    private func save() {
        defaults.set(directories, forKey: Self.key)
    }
}

/// Popover listing favorite directories. Digits 1–9 open the matching one.
struct FavoritesPopover: View {
    @ObservedObject var tabManager: TabManager
    @ObservedObject var store = FavoritesStore.shared
    let onDismiss: () -> Void

    private var currentDirectory: String {
        FavoritesStore.normalize(tabManager.activeTab?.paneManager?.currentDirectory ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Favorite folders")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.bottom, 4)

            if store.directories.isEmpty {
                Text("No favorites yet. Add the folder of the current tab below.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 240, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
            }

            ForEach(Array(store.directories.enumerated()), id: \.element) { index, dir in
                FavoriteRow(
                    number: index < 9 ? index + 1 : nil,
                    path: dir,
                    onOpen: { open(dir) },
                    onRemove: { store.remove(dir) }
                )
            }

            Divider().padding(.vertical, 4)

            Button {
                store.add(currentDirectory)
            } label: {
                Label(
                    store.contains(currentDirectory) ? "Current folder is a favorite" : "Add current folder",
                    systemImage: store.contains(currentDirectory) ? "star.fill" : "star"
                )
                .font(.system(size: 12))
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(currentDirectory.isEmpty || store.contains(currentDirectory))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
        }
        .padding(.vertical, 8)
        .frame(minWidth: 260)
        .background(digitShortcuts)
    }

    /// Invisible buttons so 1…9 open a favorite while the popover has focus.
    private var digitShortcuts: some View {
        ForEach(Array(store.directories.prefix(9).enumerated()), id: \.element) { index, dir in
            Button("") { open(dir) }
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [])
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    private func open(_ dir: String) {
        onDismiss()
        tabManager.addTab(in: dir)
    }
}

private struct FavoriteRow: View {
    let number: Int?
    let path: String
    let onOpen: () -> Void
    let onRemove: () -> Void
    @State private var isHovered = false

    private var displayPath: String {
        let home = NSHomeDirectory()
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(number.map(String.init) ?? " ")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(.tertiary)
                .frame(width: 10)

            VStack(alignment: .leading, spacing: 1) {
                Text(tabFolderName(path) ?? path)
                    .font(.system(size: 12))
                Text(displayPath)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            if isHovered {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Color.primary.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .help("Remove from favorites")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.primary.opacity(isHovered ? 0.08 : 0))
                .padding(.horizontal, 4)
        )
        .onHover { isHovered = $0 }
        .onTapGesture(perform: onOpen)
        .help("Open a new tab in \(displayPath)")
    }
}
