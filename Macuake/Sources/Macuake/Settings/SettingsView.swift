import SwiftUI
import ServiceManagement
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let toggleTerminal = Self("toggleTerminal", default: .init(.space, modifiers: .option))
    static let nextTab = Self("nextTab", default: .init(.rightBracket, modifiers: [.command, .shift]))
    static let previousTab = Self("previousTab", default: .init(.leftBracket, modifiers: [.command, .shift]))
}

struct SettingsView: View {
    @ObservedObject var windowController: WindowController
    @ObservedObject private var themeStore = ThemeStore.shared
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @AppStorage("confirmOnQuit") private var confirmOnQuit: Bool = false
    @AppStorage("restoreTabsOnLaunch") private var restoreTabsOnLaunch: Bool = true
    @AppStorage(PanelAnimation.defaultsKey) private var panelAnimation: String = PanelAnimation.current.rawValue
    @AppStorage("showDockIcon") private var showDockIcon: Bool = false
    @AppStorage(ActivityPolicy.notifyKey) private var notifyOnCommandFinish: Bool = true
    @AppStorage(ActivityPolicy.thresholdKey) private var notifyThreshold: Double = ActivityPolicy.defaultThreshold
    @AppStorage("shellPath") private var shellPath: String = ""
    @AppStorage(PromptTheme.defaultsKey) private var promptTheme: String = PromptTheme.shell.rawValue
    @AppStorage(ZshAutocomplete.defaultsKey) private var smartAutocomplete: Bool = true
    @State private var customShellPath: String = ""
    @State private var isCustomShell: Bool = false
    @State private var shellTestResult: ShellTestResult?
    @FocusState private var shellFieldFocused: Bool

    private enum ShellTestResult {
        case ok, notFound, notExecutable
    }

    private static let knownShells = [
        "/bin/zsh",
        "/bin/bash",
        "/bin/sh",
        "/usr/local/bin/fish",
        "/opt/homebrew/bin/fish",
        "/usr/local/bin/zsh",
        "/opt/homebrew/bin/zsh",
        "/usr/local/bin/bash",
        "/opt/homebrew/bin/bash",
    ]

    private var availableShells: [String] {
        Self.knownShells.filter { FileManager.default.isExecutableFile(atPath: $0) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header

                themeSection

                Divider().opacity(0.5)

                // Four columns on a wide panel, 2×2 when narrower, stacked as a last resort.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 32) {
                        generalSection.settingsColumn()
                        windowSection.settingsColumn()
                        shellSection.settingsColumn()
                        keyboardSection.settingsColumn()
                    }
                    Grid(alignment: .topLeading, horizontalSpacing: 32, verticalSpacing: 22) {
                        GridRow {
                            generalSection.settingsColumn()
                            windowSection.settingsColumn()
                        }
                        GridRow {
                            shellSection.settingsColumn()
                            keyboardSection.settingsColumn()
                        }
                    }
                    VStack(alignment: .leading, spacing: 22) {
                        generalSection
                        windowSection
                        shellSection
                        keyboardSection
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .themedPage()
    }

    // MARK: - Sections

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Settings")
                .font(.title2.bold())
            Spacer()
            Text("macuake v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") (build \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Button(action: {
                NSApplication.shared.terminate(nil)
            }) {
                Label("Quit", systemImage: "power")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(themeStore.current.ansi(1))
            .padding(.leading, 12)
        }
    }

    private var themeSection: some View {
        SettingsSection("Theme", systemImage: "paintpalette") {
            ThemePickerView(store: themeStore)

            HStack(spacing: 24) {
                HStack {
                    Text("Opacity")
                    DeferredSlider(
                        value: themeStore.opacity,
                        range: ThemeStore.opacityRange,
                        step: 0.05,
                        labelWidth: 40,
                        sliderMaxWidth: 320,
                        label: { "\(Int(($0 * 100).rounded()))%" },
                        commit: { themeStore.setOpacity($0) }
                    )
                }

                Toggle("Blur background when translucent", isOn: Binding(
                    get: { themeStore.blur },
                    set: { themeStore.setBlur($0) }
                ))
                .disabled(!themeStore.isTranslucent)

                Spacer(minLength: 0)
            }
            .padding(.top, 4)

            HStack(spacing: 10) {
                Text("Typing effect")
                Picker("Typing effect", selection: Binding(
                    get: { themeStore.typingEffect },
                    set: { themeStore.setTypingEffect($0) }
                )) {
                    ForEach(TypingEffect.allCases) { effect in
                        Text(effect.name).tag(effect)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()

                Text(themeStore.typingEffect.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
        }
    }

    private var generalSection: some View {
        SettingsSection("General", systemImage: "gearshape") {
            Toggle("Launch at login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) {
                    do {
                        if launchAtLogin {
                            try SMAppService.mainApp.register()
                        } else {
                            try SMAppService.mainApp.unregister()
                        }
                    } catch {
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
                }
            Toggle("Restore tabs on launch", isOn: $restoreTabsOnLaunch)
            Toggle("Confirm before quitting", isOn: $confirmOnQuit)
            Toggle("Notify when long commands finish", isOn: $notifyOnCommandFinish)
                .help("Only for commands in a hidden panel or a background tab")
                .onChange(of: notifyOnCommandFinish) {
                    if notifyOnCommandFinish { ActivityNotifier.shared.requestAuthorization() }
                }
            Picker("Longer than", selection: $notifyThreshold) {
                Text("5 seconds").tag(5.0)
                Text("10 seconds").tag(10.0)
                Text("30 seconds").tag(30.0)
                Text("1 minute").tag(60.0)
            }
            .pickerStyle(.menu)
            .fixedSize()
            .disabled(!notifyOnCommandFinish)
            Toggle("Show icon in Dock", isOn: $showDockIcon)
                .onChange(of: showDockIcon) {
                    windowController.applyDockIconPolicy()
                }
        }
    }

    private var windowSection: some View {
        SettingsSection("Window", systemImage: "macwindow") {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    Text("Width")
                        .gridColumnAlignment(.trailing)
                    DeferredSlider(
                        value: Double(windowController.widthPercent),
                        range: 30...100,
                        step: 5,
                        label: { "\(Int($0))%" },
                        commit: { windowController.setWidthPercent(Int($0)) }
                    )
                }
                GridRow {
                    Text("Height")
                    DeferredSlider(
                        value: Double(windowController.heightPercent),
                        range: 20...100,
                        step: 5,
                        label: { "\(Int($0))%" },
                        commit: { windowController.setHeightPercent(Int($0)) }
                    )
                }
                GridRow {
                    Text("Animation")
                    Picker("Animation", selection: $panelAnimation) {
                        ForEach(PanelAnimation.allCases) { style in
                            Text(style.name).tag(style.rawValue)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .gridCellColumns(2)
                    .help("How the terminal appears and disappears")
                }
                GridRow {
                    Text("Menu bar")
                    Toggle("Cover the menu bar", isOn: $windowController.coversMenuBar)
                        .gridCellColumns(2)
                        .help("The terminal background covers the menu bar, so the panel comes out of the top edge of the screen")
                }
                GridRow {
                    Text("Status")
                    HStack {
                        NotchItemsMenu(side: .left)
                        NotchItemsMenu(side: .right)
                    }
                    .gridCellColumns(2)
                    .disabled(!windowController.coversMenuBar)
                    .help("Information shown in the menu bar strip, left and right of the notch")
                }
                GridRow {
                    Text("Screen")
                    Picker("Screen", selection: Binding(
                        get: { windowController.displayID },
                        set: { windowController.setDisplayID($0) }
                    )) {
                        Text("Auto (follow cursor)").tag(0 as Int)
                        ForEach(NSScreen.screens, id: \.self) { screen in
                            Text(screen.localizedName)
                                .tag(screenID(for: screen))
                        }
                    }
                    .labelsHidden()
                    .gridCellColumns(2)
                }
            }
        }
    }

    private var shellSection: some View {
        SettingsSection("Shell", systemImage: "terminal") {
            Picker("Shell", selection: Binding(
                get: {
                    if isCustomShell { return "__custom__" }
                    let current = shellPath.isEmpty ? "auto" : shellPath
                    if current == "auto" { return "auto" }
                    if availableShells.contains(current) { return current }
                    return "__custom__"
                },
                set: { newValue in
                    if newValue == "__custom__" {
                        isCustomShell = true
                        customShellPath = shellPath
                    } else if newValue == "auto" {
                        isCustomShell = false
                        shellPath = ""
                    } else {
                        isCustomShell = false
                        shellPath = newValue
                    }
                }
            )) {
                Text("Auto ($SHELL)").tag("auto")
                ForEach(availableShells, id: \.self) { path in
                    Text(path).tag(path)
                }
                Divider()
                Text("Custom...").tag("__custom__")
            }
            .labelsHidden()

            if isCustomShell {
                HStack {
                    TextField("Path to shell or command", text: Binding(
                        get: { customShellPath },
                        set: { customShellPath = $0; shellTestResult = nil }
                    ))
                        .textFieldStyle(.roundedBorder)
                        .focused($shellFieldFocused)
                        .onSubmit { testAndApplyShell() }
                        .onChange(of: shellFieldFocused) {
                            if !shellFieldFocused && !customShellPath.isEmpty {
                                testAndApplyShell()
                            }
                        }
                    Button("Test") { testAndApplyShell() }
                        .buttonStyle(.bordered)
                }

                if let result = shellTestResult {
                    HStack(spacing: 4) {
                        switch result {
                        case .ok:
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(themeStore.current.ansi(2))
                            Text("Valid executable — applied.")
                        case .notFound:
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(themeStore.current.ansi(1))
                            Text("File not found.")
                        case .notExecutable:
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(themeStore.current.ansi(1))
                            Text("Not executable.")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            promptPicker

            Text("Changes apply to new tabs only.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .onAppear {
            let current = shellPath
            if !current.isEmpty && current != "auto" && !availableShells.contains(current) {
                isCustomShell = true
                customShellPath = current
            }
        }
    }

    /// Prompt theme for zsh, with a sample rendered in the current color theme.
    private var promptPicker: some View {
        let selected = PromptTheme(rawValue: promptTheme) ?? .shell
        let isZsh = (TerminalInstance.configuredShell as NSString).lastPathComponent == "zsh"
        return VStack(alignment: .leading, spacing: 6) {
            Picker("Prompt", selection: $promptTheme) {
                ForEach(PromptTheme.allCases) { theme in
                    Text(theme.name).tag(theme.rawValue)
                        .disabled(!theme.isAvailable)
                }
            }
            .pickerStyle(.menu)
            .disabled(!isZsh)
            .help("Prompt style for new zsh tabs. Your ~/.zshrc still loads first and is never modified.")

            if !selected.preview.isEmpty, isZsh {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(selected.preview.enumerated()), id: \.offset) { _, line in
                        promptLine(line)
                    }
                }
                .font(.system(size: 12, design: .monospaced))
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(themeStore.current.backgroundColor,
                            in: RoundedRectangle(cornerRadius: 6))
            }

            Text(isZsh ? selected.summary : "Prompt themes and autocomplete are available for zsh.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle("Smart autocomplete", isOn: $smartAutocomplete)
                .disabled(!isZsh)
                .padding(.top, 4)
                .help("Gray suggestions from your history, ranked by folder and by the command you ran before. "
                      + "→ accepts, ⌥→ accepts a word. Also an arrow-key Tab menu and ↑/↓ prefix search.")
            Text("→ accepts the gray suggestion, ⌥→ one word")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func promptLine(_ pieces: [PromptTheme.Piece]) -> some View {
        let theme = themeStore.current
        return HStack(spacing: 0) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                Text(piece.text)
                    .foregroundStyle(piece.fg.map { theme.ansi($0) } ?? theme.foregroundColor)
                    .background(piece.bg.map { theme.ansi($0) } ?? .clear)
            }
            Text("▏").foregroundStyle(theme.foregroundColor.opacity(0.8))
        }
    }

    private var keyboardSection: some View {
        SettingsSection("Keyboard", systemImage: "keyboard") {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("Toggle terminal")
                        .gridColumnAlignment(.trailing)
                    KeyboardShortcuts.Recorder(for: .toggleTerminal)
                }
                GridRow {
                    Text("Next tab")
                    KeyboardShortcuts.Recorder(for: .nextTab)
                }
                GridRow {
                    Text("Previous tab")
                    KeyboardShortcuts.Recorder(for: .previousTab)
                }
            }
            Text("Ctrl+Tab and ⌘1-9 are always available.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func testAndApplyShell() {
        let path = customShellPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { shellTestResult = .notFound; return }
        let fm = FileManager.default
        if !fm.fileExists(atPath: path) {
            shellTestResult = .notFound
        } else if !fm.isExecutableFile(atPath: path) {
            shellTestResult = .notExecutable
        } else {
            shellTestResult = .ok
            shellPath = path
        }
    }

    private func screenID(for screen: NSScreen) -> Int {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue ?? 0
    }
}

// MARK: - Layout helpers

/// A settings group: accent-colored icon + title above its controls, no box or fill.
private struct SettingsSection<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder let content: Content
    @ObservedObject private var themeStore = ThemeStore.shared

    init(_ title: String, systemImage: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(themeStore.current.accentColor)
            VStack(alignment: .leading, spacing: 8) {
                content
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension View {
    /// Column inside the multi-column layout: share the width evenly, with a floor
    /// so ViewThatFits falls back to fewer columns before controls get cramped.
    func settingsColumn() -> some View {
        frame(minWidth: 230, maxWidth: .infinity, alignment: .topLeading)
    }
}

/// Slider that only applies its value when released. While dragging, just the
/// label follows the thumb — resizing the panel (or reloading Ghostty) on every
/// tick makes the control jump around under the pointer.
/// Renders as two views (slider + label) so it also fills two `GridRow` cells.
struct DeferredSlider: View {
    let value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    var labelWidth: CGFloat = 36
    var sliderMaxWidth: CGFloat? = nil
    let label: (Double) -> String
    let commit: (Double) -> Void

    @State private var draft: Double?
    @State private var isDragging = false

    var body: some View {
        Group {
            Slider(
                value: Binding(
                    get: { draft ?? value },
                    set: { newValue in
                        draft = newValue
                        // Keyboard / accessibility changes have no "release": apply now.
                        if !isDragging { apply() }
                    }
                ),
                in: range,
                step: step,
                onEditingChanged: { editing in
                    isDragging = editing
                    if !editing { apply() }
                }
            )
            .frame(maxWidth: sliderMaxWidth)
            Text(label(draft ?? value))
                .monospacedDigit()
                .frame(width: labelWidth, alignment: .trailing)
        }
    }

    private func apply() {
        guard let draft else { return }
        if draft != value { commit(draft) }
        self.draft = nil
    }
}

/// Menu of checkable status items for one side of the notch. An item lives on one
/// side only: picking it here removes it from the other side.
struct NotchItemsMenu: View {
    let side: NotchSide
    @AppStorage(NotchSide.left.defaultsKey) private var leftRaw: String = NotchSide.encode(NotchSide.left.defaultItems)
    @AppStorage(NotchSide.right.defaultsKey) private var rightRaw: String = NotchSide.encode(NotchSide.right.defaultItems)

    private var mine: [NotchItem] { NotchSide.items(from: side == .left ? leftRaw : rightRaw, side: side) }

    var body: some View {
        Menu {
            ForEach(NotchItem.Category.allCases, id: \.self) { category in
                Section(category.rawValue) {
                    ForEach(NotchItem.allCases.filter { $0.category == category }) { toggle($0) }
                }
            }
            Divider()
            Button("Reset to default") { set(side.defaultItems, for: side) }
        } label: {
            Text("\(side == .left ? "Left" : "Right") of notch (\(mine.count))")
        }
        .fixedSize()
    }

    private func toggle(_ item: NotchItem) -> some View {
        Toggle(item.name, isOn: Binding(
            get: { mine.contains(item) },
            set: { on in
                var items = mine
                if on {
                    items.append(item)
                    let other: NotchSide = side == .left ? .right : .left
                    let otherItems = NotchSide.items(from: other == .left ? leftRaw : rightRaw, side: other)
                    set(otherItems.filter { $0 != item }, for: other)
                } else {
                    items.removeAll { $0 == item }
                }
                set(items, for: side)
            }
        ))
    }

    private func set(_ items: [NotchItem], for side: NotchSide) {
        let raw = NotchSide.encode(NotchItem.allCases.filter(items.contains))
        if side == .left { leftRaw = raw } else { rightRaw = raw }
    }
}
