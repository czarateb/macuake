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
    @AppStorage("disableAnimation") private var disableAnimation: Bool = false
    @AppStorage("showDockIcon") private var showDockIcon: Bool = false
    @AppStorage("shellPath") private var shellPath: String = ""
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
            VStack(alignment: .leading, spacing: 16) {
                Text("Settings")
                    .font(.title2.bold())

                GroupBox("General") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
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
                            Spacer()
                        }
                        HStack {
                            Toggle("Confirm before quitting", isOn: $confirmOnQuit)
                            Spacer()
                        }
                        HStack {
                            Toggle("Restore tabs on launch", isOn: $restoreTabsOnLaunch)
                            Spacer()
                        }
                        HStack {
                            Toggle("Disable animation", isOn: $disableAnimation)
                            Spacer()
                        }
                        HStack {
                            Toggle("Show icon in Dock", isOn: $showDockIcon)
                                .onChange(of: showDockIcon) {
                                    windowController.applyDockIconPolicy()
                                }
                            Spacer()
                        }
                    }
                    .padding(8)
                }

                GroupBox("Shell") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Picker("Shell path:", selection: Binding(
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
                            Spacer()
                        }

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

                        Text("Changes apply to new tabs only.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(8)
                }
                .onAppear {
                    let current = shellPath
                    if !current.isEmpty && current != "auto" && !availableShells.contains(current) {
                        isCustomShell = true
                        customShellPath = current
                    }
                }

                GroupBox("Theme") {
                    VStack(alignment: .leading, spacing: 12) {
                        ThemePickerView(store: themeStore)

                        HStack {
                            Text("Opacity:")
                                .frame(width: 60, alignment: .leading)
                            Slider(
                                value: Binding(
                                    get: { themeStore.opacity },
                                    // Live chrome update while dragging; Ghostty reloads on release
                                    set: { themeStore.setOpacity($0, commit: false) }
                                ),
                                in: ThemeStore.opacityRange,
                                step: 0.05,
                                onEditingChanged: { editing in
                                    if !editing { themeStore.setOpacity(themeStore.opacity) }
                                }
                            )
                            Text("\(Int((themeStore.opacity * 100).rounded()))%")
                                .monospacedDigit()
                                .frame(width: 40, alignment: .trailing)
                        }

                        Toggle("Blur background when translucent", isOn: Binding(
                            get: { themeStore.blur },
                            set: { themeStore.setBlur($0) }
                        ))
                        .disabled(!themeStore.isTranslucent)
                    }
                    .padding(8)
                }

                GroupBox("Keyboard") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            KeyboardShortcuts.Recorder("Toggle Terminal:", name: .toggleTerminal)
                            Spacer()
                        }
                        HStack {
                            KeyboardShortcuts.Recorder("Next Tab:", name: .nextTab)
                            Spacer()
                        }
                        HStack {
                            KeyboardShortcuts.Recorder("Previous Tab:", name: .previousTab)
                            Spacer()
                        }
                        Text("Ctrl+Tab and ⌘1-9 are always available.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(8)
                }

                GroupBox("Size") {
                    VStack(spacing: 8) {
                        HStack {
                            Text("Width:")
                                .frame(width: 50, alignment: .leading)
                            Slider(
                                value: Binding(
                                    get: { Double(windowController.widthPercent) },
                                    set: { windowController.setWidthPercent(Int($0)) }
                                ),
                                in: 30...100,
                                step: 5
                            )
                            Text("\(windowController.widthPercent)%")
                                .monospacedDigit()
                                .frame(width: 36)
                        }

                        HStack {
                            Text("Height:")
                                .frame(width: 50, alignment: .leading)
                            Slider(
                                value: Binding(
                                    get: { Double(windowController.heightPercent) },
                                    set: { windowController.setHeightPercent(Int($0)) }
                                ),
                                in: 20...100,
                                step: 5
                            )
                            Text("\(windowController.heightPercent)%")
                                .monospacedDigit()
                                .frame(width: 36)
                        }
                    }
                    .padding(8)
                }

                GroupBox("Display") {
                    HStack {
                        Picker("Screen:", selection: Binding(
                            get: { windowController.displayID },
                            set: { windowController.setDisplayID($0) }
                        )) {
                            Text("Auto (follow cursor)").tag(0 as Int)
                            ForEach(NSScreen.screens, id: \.self) { screen in
                                Text(screen.localizedName)
                                    .tag(screenID(for: screen))
                            }
                        }
                        Spacer()
                    }
                    .padding(8)
                }
                Divider()
                    .padding(.top, 8)

                Button(action: {
                    NSApplication.shared.terminate(nil)
                }) {
                    Label("Quit macuake", systemImage: "power")
                }
                .buttonStyle(.plain)
                .foregroundStyle(themeStore.current.ansi(1))

                Divider()
                    .padding(.top, 8)

                Text("macuake v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") (build \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                DisclosureGroup("Acknowledgements") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("GhosttyKit")
                            .font(.caption.bold())
                        Text("Copyright (c) 2024 Mitchell Hashimoto, Ghostty contributors")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Text("MIT License — Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files, to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, subject to the above copyright notice and this permission notice being included in all copies or substantial portions of the Software.")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)

                        Divider()

                        Text("KeyboardShortcuts")
                            .font(.caption.bold())
                        Text("Copyright (c) Sindre Sorhus")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Text("MIT License")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .padding(8)
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }
            .padding(24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .themedPage()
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
