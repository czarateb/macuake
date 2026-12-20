import SwiftUI
import AppKit

/// Background behind the terminal surfaces and the tab bar.
///
/// - Opaque (opacity 1.0): the theme's solid background color.
/// - Translucent: optional behind-window blur, plus `tint` of the theme color at the
///   current opacity. The terminal area passes `tint: false` because Ghostty already
///   paints its own background at `background-opacity` — tinting twice would make it
///   look more opaque than the slider says.
struct TerminalBackdrop: View {
    @ObservedObject var store: ThemeStore
    var tint: Bool
    /// Extra darkening on top (used to set the tab bar apart from the terminal).
    var shade: Double = 0

    var body: some View {
        let theme = store.current
        ZStack {
            if store.isTranslucent {
                if store.blur {
                    VisualEffectBlur(isLight: theme.isLight)
                }
                if tint {
                    theme.backgroundColor.opacity(store.opacity)
                }
            } else {
                theme.backgroundColor
            }
            if shade > 0 {
                Color.black.opacity(shade * (store.isTranslucent ? store.opacity : 1))
            }
        }
    }
}

/// Styles a non-terminal tab (Settings, Help) like the terminal: the theme's
/// background at the current opacity (the blur comes from the TerminalBackdrop
/// underneath), its foreground for text, its blue as accent, and its light/dark
/// appearance. GroupBoxes lose their default fill.
struct ThemedPage: ViewModifier {
    @ObservedObject var store: ThemeStore = .shared

    func body(content: Content) -> some View {
        let theme = store.current
        content
            .foregroundStyle(theme.foregroundColor)
            .tint(theme.accentColor)
            .groupBoxStyle(UnfilledGroupBoxStyle())
            .background(theme.backgroundColor.opacity(store.isTranslucent ? store.opacity : 1))
            .environment(\.colorScheme, theme.isLight ? .light : .dark)
    }
}

extension View {
    func themedPage() -> some View { modifier(ThemedPage()) }
}

/// GroupBox without the system's tinted background: a headline title over the content.
struct UnfilledGroupBoxStyle: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            configuration.label
                .font(.headline)
            configuration.content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Behind-window blur (NSVisualEffectView). Always `.active`, since the panel is a
/// non-activating window and would otherwise render the inactive (flat) material.
struct VisualEffectBlur: NSViewRepresentable {
    var isLight: Bool

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .active
        configure(view)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        configure(view)
    }

    private func configure(_ view: NSVisualEffectView) {
        view.material = isLight ? .popover : .hudWindow
        view.appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)
    }
}
